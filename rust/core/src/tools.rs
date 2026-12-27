//! What the engine does beside the chat itself: looking after new things, small pictures, edits, scans, PDFs,
//! sums with the day's rates, and the parts only a computer has.
use crate::engine::{blocking, phone, Engine};
use crate::files::How;
use crate::image_tools::{self, Look, Point, Step, Type};
use crate::pdf_tools::{self, Stamp, Words};
use crate::sums::{self, Rates};
use crate::thing::{ext_of, mime_of, DropFile, FileRef, Rule, Thing};
use crate::{backup, facts, held, jobs, keep, rules, web, CoreError, Result};
use serde_json::{json, Map, Value};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::time::Duration;

const SMALL: u32 = 720;

/// What a file is by its first bytes, if it is a picture.
fn picture_type(p: &Path) -> Option<&'static str> {
    let mut b = [0u8; 12];
    std::io::Read::read_exact(&mut std::fs::File::open(p).ok()?, &mut b).ok()?;
    Some(match &b {
        [0xff, 0xd8, 0xff, ..] => "image/jpeg",
        [0x89, b'P', b'N', b'G', ..] => "image/png",
        [b'G', b'I', b'F', b'8', ..] => "image/gif",
        [b'R', b'I', b'F', b'F', _, _, _, _, b'W', b'E', b'B', b'P'] => "image/webp",
        _ => return None,
    })
}

impl Engine {
    // ---- after something changed ----

    pub(crate) fn look_after(&self, ids: &[String]) {
        held(&self.fresh).extend(ids.iter().filter(|i| crate::log::is_thing(i)).cloned());
        self.after.notify_one();
    }

    pub(crate) async fn looking_after(self) {
        let me = self.clone();
        let _ = tokio::task::spawn_blocking(move || {
            if let Err(e) = me.mend_files(None) {
                log::warn!("core: mending: {}", e.code());
            }
        })
        .await;
        loop {
            self.after.notified().await;
            if self.is_stopping() {
                return;
            }
            tokio::time::sleep(Duration::from_millis(60)).await;
            let ids: Vec<String> = held(&self.fresh).drain().collect();
            if ids.is_empty() {
                continue;
            }
            let me = self.clone();
            let _ = tokio::task::spawn_blocking(move || {
                let mut clips = false;
                for id in &ids {
                    clips |= me.log.thing(id).ok().flatten().is_some_and(|t| t.kind == "clip");
                }
                let say = |what: &str, r: Result<()>| {
                    if let Err(e) = r {
                        log::warn!("core: {what}: {}", e.code());
                    }
                };
                if clips {
                    say("clipboard", me.clip_follow());
                    say("keyboard", me.keyboard_file());
                }
                say("rules", me.arrived(&ids).and_then(|_| me.rules_waiting()));
                me.jobs.changed();
            })
            .await;
            tokio::time::sleep(Duration::from_millis(40)).await;
        }
    }

    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    pub(crate) fn start_computer(&self) -> Result<()> {
        let me = self.clone();
        std::thread::Builder::new()
            .name("folders".into())
            .spawn(move || me.watching())?;
        let me = self.clone();
        tokio::spawn(async move {
            let _ = crate::local::serve(me).await;
        });
        #[cfg(feature = "desk")]
        {
            use crate::clip::system;
            system::clean(&self.dir);
            if !crate::node::offline() {
                if let Err(e) = system::watch(self) {
                    log::warn!("clip: {}", e.code());
                    *held(&self.clips.problem) = Some("no_clipboard".into());
                }
                let _ = system::listen(self);
            }
            let me = self.clone();
            std::thread::Builder::new()
                .name("sitting".into())
                .spawn(move || me.sitting())?;
        }
        Ok(())
    }

    /// Notices when somebody sits down at this computer: the first key after five quiet minutes.
    #[cfg(all(feature = "desk", not(any(target_os = "android", target_os = "ios"))))]
    fn sitting(self) {
        let mut away = true;
        loop {
            std::thread::sleep(Duration::from_secs(3));
            if self.is_stopping() {
                return;
            }
            let Some(idle) = crate::clip::system::idle() else {
                return;
            };
            if idle > 5 * 60_000 {
                away = true;
            } else if idle < 4_000 {
                self.using();
                if std::mem::take(&mut away) {
                    self.event(json!({ "t": "sat_down" }));
                }
            }
        }
    }

    /// A sound that was dropped says nothing of its length. The first who reads it writes that down for all.
    fn lasts(&self, t: &Thing, ms: u64) -> Result<()> {
        let mut files = t.files();
        let Some(f) = files.iter_mut().find(|f| f.role == "main") else {
            return Ok(());
        };
        if !matches!(t.kind.as_str(), "sound" | "voice") || f.ms.is_some() || ms == 0 || t.yes("sealed") {
            return Ok(());
        }
        f.ms = Some(ms);
        if self.log.get(&t.id, "files")? == t.f.get("files").cloned() {
            self.log.set(&t.id, "files", serde_json::to_value(files)?)?;
            self.told(&t.id);
        }
        Ok(())
    }

    /// Whether the picker may paste into the app below.
    fn may_paste(&self, _ask: bool) -> bool {
        #[cfg(all(feature = "desk", not(any(target_os = "android", target_os = "ios"))))]
        return !crate::node::offline() && crate::clip::system::may_paste(_ask);
        #[cfg(not(all(feature = "desk", not(any(target_os = "android", target_os = "ios")))))]
        false
    }

    pub(crate) fn set_shortcuts(&self) -> Result<Value> {
        #[cfg(all(feature = "desk", not(any(target_os = "android", target_os = "ios"))))]
        {
            if !crate::clip::system::has_shortcuts() || crate::node::offline() {
                return Ok(json!({ "works": false, "bad": {} }));
            }
            let keys = serde_json::from_value(self.settings.get(&self.log, "shortcuts")).unwrap_or_default();
            Ok(json!({ "works": true, "bad": crate::clip::system::shortcuts(keys)? }))
        }
        #[cfg(not(all(feature = "desk", not(any(target_os = "android", target_os = "ios")))))]
        Ok(json!({ "works": false, "bad": {} }))
    }

    /// Asked by another device. What is not here yet is fetched first.
    pub(crate) async fn print_when_here(&self, id: &str, from: Value) {
        let mut out = Err(CoreError::Missing);
        for _ in 0..600 {
            let (me, i) = (self.clone(), id.to_string());
            out = blocking(move || me.print_thing(&i)).await;
            if !matches!(out, Err(CoreError::Missing)) {
                break;
            }
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
        self.event(
            json!({ "t": "do_print", "thing": id, "from": from, "problem": out.err().map(|e| e.code()) }),
        );
    }

    // ---- sums ----

    pub(crate) fn rates(&self) -> Option<Rates> {
        serde_json::from_value(self.settings.get(&self.log, "rates"))
            .ok()
            .filter(|r: &Rates| !r.per_euro.is_empty())
    }

    /// Asks the European Central Bank once a day, and only because the person wrote a sum with two currencies.
    pub(crate) fn want_rates(&self, then: Option<String>) {
        let fresh = |me: &Engine| {
            me.log
                .local("rates_at")
                .ok()
                .flatten()
                .and_then(|v| v.as_u64())
                .is_some_and(|t| me.log.now().saturating_sub(t) < 12 * 3_600_000)
        };
        if (fresh(self) && self.rates().is_some()) || self.asking_rates.swap(true, Ordering::SeqCst) {
            return;
        }
        let me = self.clone();
        let Ok(rt) = crate::api::runtime() else { return };
        rt.spawn(async move {
            let got = web::rates().await;
            me.asking_rates.store(false, Ordering::SeqCst);
            match got {
                Ok(r) => {
                    let _ = blocking(move || {
                        me.settings.set(&me.log, "rates", serde_json::to_value(&r)?)?;
                        me.log.set_local("rates_at", &json!(me.log.now()))?;
                        if let Some(id) = then {
                            if let Some(a) = me
                                .log
                                .thing(&id)?
                                .and_then(|t| sums::sum(t.text("text"), Some(&r)))
                            {
                                me.put(&id, vec![("answer".into(), serde_json::to_value(a)?)])?;
                            }
                        }
                        me.event(json!({ "t": "rates" }));
                        Ok(())
                    })
                    .await;
                }
                Err(e) => log::warn!("rates: {}", e.code()),
            }
        });
    }

    // ---- small pictures ----

    /// Makes the small picture of each photo, and asks the app for those that only the system can make.
    pub(crate) fn small_pictures(&self, id: &str) -> Result<()> {
        let Some(t) = self.log.thing(id)?.filter(|t| !t.yes("sealed")) else {
            return Ok(());
        };
        let mut files = t.files();
        let mut new = vec![];
        let mut wanted = false;
        let mut sized = false;
        // The pages of a PDF are counted here, so that every device can say them.
        for f in files
            .iter_mut()
            .filter(|f| f.count.is_none() && f.size < 300_000_000)
        {
            if f.tree || ext_of(&f.name) != "pdf" {
                continue;
            }
            if let Some(k) = self.files.known(&f.root)?.filter(|k| k.whole) {
                f.count = pdf_tools::count(&k.path).ok().map(u64::from);
                sized |= f.count.is_some();
            }
        }
        for f in files.iter_mut().filter(|f| f.role == "main" && !f.tree) {
            let ext = ext_of(&f.name);
            let theirs = matches!(
                ext.as_str(),
                "mp4" | "m4v" | "mov" | "webm" | "mkv" | "avi" | "3gp" | "pdf" | "heic" | "heif" | "avif"
            );
            let picture = f.mime.starts_with("image/") && !theirs && ext != "svg";
            if (!picture && !theirs) || t.files().iter().any(|x| x.role == "thumb" && x.name == f.name) {
                continue;
            }
            let Some(k) = self.files.known(&f.root)?.filter(|k| k.whole) else {
                continue;
            };
            if theirs {
                wanted = true;
                continue;
            }
            let Ok(i) = image_tools::load(&k.path) else {
                wanted = true;
                continue;
            };
            (f.w, f.h, sized) = (Some(i.width()), Some(i.height()), true);
            // A picture that is small already is its own.
            if f.size < 200_000 && i.width().max(i.height()) <= SMALL {
                continue;
            }
            let (b, w, h) = image_tools::thumb(&i, SMALL)?;
            let got = self
                .files
                .keep_bytes(&b, &format!("small/{}.jpg", &f.root[..12]))?;
            new.push(FileRef {
                role: "thumb".into(),
                name: f.name.clone(),
                root: got.root,
                size: got.size,
                mime: "image/jpeg".into(),
                w: Some(w),
                h: Some(h),
                ..Default::default()
            });
        }
        if !new.is_empty() || sized {
            files.extend(new);
            // Somebody may have changed or hidden it meanwhile.
            if self.log.get(id, "files")? == t.f.get("files").cloned() {
                self.log.set(id, "files", serde_json::to_value(files)?)?;
                keep::count(&self.files, id)?;
                self.told(id);
            }
        }
        if wanted {
            self.event(json!({ "t": "thumb_wanted", "thing": id }));
        }
        Ok(())
    }

    /// Adds what the app made: small pictures of videos and PDFs, and how long and large they are.
    /// Gives the files as they stand in the chat now.
    pub(crate) fn attach(&self, id: &str, add: Vec<DropFile>) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let mut files = t.files();
        let mut new = vec![];
        for a in add {
            let path = PathBuf::from(a.path.ok_or(CoreError::Refused("no path"))?);
            let role = a.role.unwrap_or_else(|| "thumb".into());
            let own = |p: &Path| p.file_name().map(|n| n.to_string_lossy().to_string());
            let name = a.name.or_else(|| own(&path)).unwrap_or_default();
            // A small picture has the name of what it shows, `Final cut.mov`, and is a picture all the same.
            let mime = match picture_type(&path) {
                Some(m) => m,
                None if role == "thumb" => "image/jpeg",
                None => mime_of(&name),
            };
            let size = mime
                .starts_with("image/")
                .then(|| image_tools::size(&path))
                .flatten();
            let at = if role == "thumb" {
                let ext = mime.trim_start_matches("image/").replace("jpeg", "jpg");
                format!("small/{}.{ext}", &crate::log::new_id()[..12])
            } else {
                crate::files::safe_name(&name)
            };
            let got = self.files.keep(
                &path,
                &at,
                if a.take || role == "thumb" {
                    How::Take
                } else {
                    How::Copy
                },
            )?;
            files.retain(|f| !(f.role == role && f.name == name));
            let f = FileRef {
                role,
                name,
                root: got.root,
                size: got.size,
                mime: mime.into(),
                w: size.map(|s| s.0),
                h: size.map(|s| s.1),
                ..Default::default()
            };
            new.push(f.clone());
            files.push(f);
        }
        self.put(id, vec![("files".into(), serde_json::to_value(files)?)])?;
        Ok(json!({ "files": new }))
    }

    // ---- editing ----

    /// A file of a thing that can be read now: whole, and opened if it is hidden.
    fn open_file(&self, t: &Thing, n: usize) -> Result<(PathBuf, FileRef)> {
        let f = t
            .files()
            .into_iter()
            .filter(|f| f.role == "main" && !f.tree)
            .nth(n)
            .ok_or(CoreError::Missing)?;
        match jobs::unlock_path(self, &f) {
            Err(CoreError::Missing) => {
                if self.mend_files(Some(&f.root))? > 0 {
                    let t = self.thing(&t.id)?.ok_or(CoreError::Missing)?;
                    return self.open_file(&t, n);
                }
                keep::tap(&self.files, &t.id, None, false)?;
                self.mover.poke();
                Err(CoreError::Missing)
            }
            r => Ok((r?, f)),
        }
    }

    fn result(&self, bytes: &[u8], ext: &str) -> Result<PathBuf> {
        let p = self.files.scratch().with_extension(ext);
        std::fs::write(&p, bytes)?;
        Ok(p)
    }

    /// Keeps an edited file. The original is never changed: the new one is a thing of its own, or a new version.
    pub(crate) fn edit_keep(&self, id: &str, path: &str, name: &str, version: bool) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let name = crate::files::safe_name(name);
        let from = Path::new(path);
        let size = image_tools::size(from);
        let got = self.files.keep(from, &name, How::Take)?;
        let f = FileRef {
            role: "main".into(),
            mime: mime_of(&name).into(),
            name,
            root: got.root,
            size: got.size,
            w: size.map(|s| s.0),
            h: size.map(|s| s.1),
            ..Default::default()
        };
        if version {
            self.put(id, vec![("files".into(), json!([f]))])?;
            let (me, i) = (self.clone(), id.to_string());
            std::thread::spawn(move || me.small_pictures(&i));
            return Ok(json!(id));
        }
        let mut more = Map::new();
        more.insert("files".into(), json!([f]));
        more.insert("of".into(), json!(id));
        let kind = if f.mime == "image/gif" {
            "photo"
        } else {
            crate::thing::kind_of_file(&f.name)
        };
        let d = crate::thing::Drop {
            kind: kind.into(),
            hidden: t.yes("hidden"),
            more,
            ..Default::default()
        };
        let me = self.clone();
        let new = crate::api::runtime()?.block_on(async move { me.drop(d).await })?;
        Ok(json!(new))
    }

    /// Adds to a video's picture vector the ones of its frames: the middle of what it shows.
    pub(crate) fn boxes_of(&self, id: &str) -> Result<Value> {
        let t = self.thing(id)?.ok_or(CoreError::Missing)?;
        let Some(f) =
            t.f.get("boxes")
                .and_then(|v| serde_json::from_value::<FileRef>(v.clone()).ok())
        else {
            return Ok(json!({ "lines": [] }));
        };
        let b = self.read(&f)?;
        Ok(json!({ "lines": serde_json::from_slice::<Value>(&b)? }))
    }

    // ---- questions beside the chat ----

    pub(crate) fn ask_more(&self, name: &str, a: &Map<String, Value>) -> Result<Value> {
        let log = &self.log;
        let s = |k: &str| a.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        let o = |k: &str| a.get(k).and_then(Value::as_str);
        let n = |k: &str| a.get(k).and_then(Value::as_u64);
        let month_first = self
            .habits
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .0
            .month_first;
        let paths = |k: &str| -> Vec<PathBuf> {
            a.get(k)
                .and_then(Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
                .map(PathBuf::from)
                .collect()
        };
        Ok(match name {
            "sum" => {
                let text = s("text");
                if sums::needs_rates(&text) {
                    self.want_rates(None);
                }
                json!({ "answer": sums::sum(&text, self.rates().as_ref()) })
            }
            "state" => self.state(),
            // The whole id of a thing from its first letters.
            "id" => {
                let start = s("start").to_lowercase();
                let db = log.lock();
                let mut q =
                    db.prepare_cached("SELECT id FROM things WHERE id>=?1 AND id<?2 AND hidden=0 LIMIT 2")?;
                let ids: Vec<String> = q
                    .query_map([&start, &format!("{start}g")], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?;
                json!({ "id": if ids.len() == 1 { ids.first() } else { None } })
            }
            "facts" => json!({ "facts": facts::facts(&s("text"), month_first) }),
            "code" => json!({ "code": facts::code(&s("text")) }),
            "warranty" => {
                json!({ "ends": facts::warranty_ends(&s("bought"), n("months").unwrap_or(24) as u32) })
            }
            "plan" => self.plan()?,
            "reminders" => self.reminders()?,
            "old" => self.old_thing()?,
            "rules" => {
                let all: Vec<Value> = rules::all(log)?
                    .into_iter()
                    .map(|(r, more)| {
                        let mut v = serde_json::to_value(r)?;
                        for (k, x) in more {
                            v[k] = x;
                        }
                        Ok(v)
                    })
                    .collect::<Result<_>>()?;
                json!({ "rules": all })
            }
            "rules_try" => self.try_rule(&serde_json::from_value::<Rule>(
                a.get("rule").cloned().unwrap_or_default(),
            )?)?,
            "watched" => self.watch_state()?,
            "may_watch" => {
                self.may_watch(Path::new(&s("path")))?;
                json!({ "ok": true })
            }
            "plugins" => json!({ "plugins": self.plugins.list(self) }),
            "backup" => self.backup_state()?,
            "copy_look" => self.copy_look(&s("folder"))?,
            "restore_look" => self.restore_look(&s("folder"), o("password"), o("words"))?,
            "check_words" => {
                let (bad, ok) = backup::check_words(&s("words"));
                json!({ "bad": bad, "ok": ok })
            }
            "bring_look" => self.bring_look(Path::new(&s("path")))?,
            // What a phone says of itself in the local network. Computers say it on their own.
            "near" => {
                let (port, words) = crate::near::saying(&self.node);
                let words: Map<String, Value> = words.into_iter().map(|(k, v)| (k, json!(v))).collect();
                json!({ "port": port, "words": words })
            }
            "hear" => self.jobs.hear_so_far(
                self,
                Path::new(&s("path")),
                n("from").unwrap_or(0),
                &jobs::speech::Expect::of(&s("lang"), &s("hint")).with(
                    a.get("phrases")
                        .and_then(Value::as_array)
                        .map(|p| p.iter().filter_map(Value::as_str).map(str::to_string).collect())
                        .unwrap_or_default(),
                ),
            )?,
            "copy" => json!(self.copy_of(&s("thing"), a.get("plain") == Some(&json!(true)))?),
            // Where the first file of a thing lies here, for a player that got nothing from the server.
            "lies" => {
                let t = self.thing(&s("thing"))?.ok_or(CoreError::Missing)?;
                json!({ "path": self.open_file(&t, 0)?.0 })
            }
            "boxes" => self.boxes_of(&s("thing"))?,
            "may_paste" => json!({ "may": self.may_paste(a.get("ask") == Some(&json!(true))) }),
            // For the app, which hands it to the system's own reader.
            "to_read" => self.jobs.to_read(self)?.unwrap_or(json!({ "thing": null })),
            "wave" => {
                let t = self.thing(&s("thing"))?.ok_or(CoreError::Missing)?;
                let (p, _) = match t.files().iter().find(|f| f.role == "sound") {
                    Some(f) => (jobs::unlock_path(self, f)?, f.clone()),
                    None => self.open_file(&t, 0)?,
                };
                let (bars, ms) = jobs::speech::wave(&p, n("bars").unwrap_or(60).clamp(8, 400) as usize)?;
                self.lasts(&t, ms)?;
                json!({ "bars": bars, "ms": ms })
            }
            "languages" => json!({ "languages": jobs::translate::languages() }),
            "translate" => self.jobs.translate(self, &s("text"), &s("from"), &s("to"))?,
            "suits" => {
                let all = self.jobs.suits(self, &s("thing"))?;
                json!({ "collection": all.first().map(|c| &c.0) })
            }
            "fits" => json!({ "things": self.jobs.fits(self, &s("collection"))? }),
            // Pictures: what the steps make of it, in a file for the page to show before it is kept.
            "edit_picture" => {
                let steps: Vec<Step> = serde_json::from_value(a.get("steps").cloned().unwrap_or(json!([])))?;
                let from = match o("path") {
                    Some(p) => PathBuf::from(p),
                    None => {
                        self.open_file(
                            &self.thing(&s("thing"))?.ok_or(CoreError::Missing)?,
                            n("file").unwrap_or(0) as usize,
                        )?
                        .0
                    }
                };
                let t: Type = match a.get("type") {
                    Some(v) if !v.is_null() => serde_json::from_value(v.clone())?,
                    _ => Type::of(&s("name")),
                };
                let i = image_tools::edit(image_tools::load(&from)?, &steps)?;
                let b = image_tools::encode(&i, t, n("quality").unwrap_or(88) as u8)?;
                json!({ "path": self.result(&b, t.ext())?, "size": b.len(), "w": i.width(), "h": i.height() })
            }
            "picture_size" => {
                let (w, h) =
                    image_tools::size(Path::new(&s("path"))).ok_or(CoreError::NotSupported("picture"))?;
                json!({ "w": w, "h": h })
            }
            // PDFs.
            "pdf" => self.pdf(a, &paths("paths"))?,
            // Scanning.
            "paper" => {
                let i = image_tools::load(Path::new(&s("path")))?;
                json!({ "corners": image_tools::find_paper(&i), "w": i.width(), "h": i.height() })
            }
            "scan_page" => {
                let i = image_tools::load(Path::new(&s("path")))?;
                let q: Option<[Point; 4]> =
                    serde_json::from_value(a.get("corners").cloned().unwrap_or(Value::Null))?;
                let look: Look = serde_json::from_value(a.get("look").cloned().unwrap_or(json!("clean")))?;
                let flat = match q {
                    Some(q) => image_tools::straighten(&i, q),
                    None => i,
                };
                let i = image_tools::clean(&flat, look);
                let b = image_tools::encode(&i, Type::Jpeg, 85)?;
                json!({ "path": self.result(&b, "jpg")?, "size": b.len(), "w": i.width(), "h": i.height() })
            }
            "scan_pdf" => {
                let mut pages = vec![];
                for p in paths("pages") {
                    let i = image_tools::load(&p)?;
                    let w: Vec<Words> = jobs::words::read(&i).unwrap_or_default();
                    pages.push((i, w));
                }
                let b = pdf_tools::from_pictures(&pages)?;
                json!({ "path": self.result(&b, "pdf")?, "size": b.len(), "pages": pages.len() })
            }
            _ => return Err(CoreError::NotSupported("question")),
        })
    }

    fn pdf(&self, a: &Map<String, Value>, paths: &[PathBuf]) -> Result<Value> {
        let s = |k: &str| a.get(k).and_then(Value::as_str).unwrap_or("");
        let mut from = paths.to_vec();
        for id in a
            .get("things")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            let t = self.thing(id)?.ok_or(CoreError::Missing)?;
            for n in 0..t.files().iter().filter(|f| f.role == "main" && !f.tree).count() {
                from.push(self.open_file(&t, n)?.0);
            }
        }
        let one = from.first().ok_or(CoreError::Missing)?;
        let is_pdf = |p: &PathBuf| {
            std::fs::File::open(p).is_ok_and(|mut f| {
                let mut b = [0; 5];
                std::io::Read::read_exact(&mut f, &mut b).is_ok() && &b == b"%PDF-"
            })
        };
        let b = match s("do") {
            "count" => return Ok(json!({ "pages": pdf_tools::count(one)? })),
            "order" => {
                let pages: Vec<u32> = serde_json::from_value(a.get("pages").cloned().unwrap_or_default())?;
                pdf_tools::order(one, &pages)?
            }
            "join" => {
                // Pictures among them become pages.
                let mut all = vec![];
                for p in &from {
                    if is_pdf(p) {
                        all.push(p.clone());
                    } else {
                        let b = pdf_tools::from_pictures(&[(image_tools::load(p)?, vec![])])?;
                        all.push(self.result(&b, "pdf")?);
                    }
                }
                pdf_tools::join(&all.iter().map(PathBuf::as_path).collect::<Vec<_>>())?
            }
            "stamp" => {
                let mut stamps = vec![];
                for x in a.get("stamps").and_then(Value::as_array).into_iter().flatten() {
                    let f = |k: &str| x[k].as_f64().unwrap_or(0.0) as f32;
                    let picture = match x["path"].as_str() {
                        Some(p) => image_tools::load(Path::new(p))?,
                        None => {
                            // Lines drawn on the page: a clear picture over all of it.
                            let (w, h) = (
                                x["width"].as_u64().unwrap_or(1240).min(4000) as u32,
                                x["height"].as_u64().unwrap_or(1754).min(4000) as u32,
                            );
                            let lines: Vec<image_tools::Line> = serde_json::from_value(x["lines"].clone())?;
                            image_tools::draw(image::DynamicImage::new_rgba8(w, h), &lines)
                        }
                    };
                    stamps.push(Stamp {
                        page: x["page"].as_u64().unwrap_or(1) as u32,
                        picture,
                        x: f("x"),
                        y: f("y"),
                        w: if f("w") > 0.0 { f("w") } else { 1.0 },
                    });
                }
                pdf_tools::stamp(one, &stamps)?
            }
            "from_pictures" => {
                let mut pages = vec![];
                for p in &from {
                    pages.push((image_tools::load(p)?, vec![]));
                }
                pdf_tools::from_pictures(&pages)?
            }
            _ => return Err(CoreError::NotSupported("question")),
        };
        let p = self.result(&b, "pdf")?;
        Ok(json!({ "size": b.len(), "pages": pdf_tools::count(&p)?, "path": p }))
    }

    /// Whether this is a phone or a tablet.
    pub fn is_phone(&self) -> bool {
        phone(self.node.kind())
    }
}
