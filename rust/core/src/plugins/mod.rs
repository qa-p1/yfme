//! Small programs that add buttons and steps for rules. A folder with `plugin.json` and one Lua file. They get a
//! thing and give one back; files, programs and the network only as far as `permissions` names them and the
//! person allowed it. `docs/plugins.md` says how to write one.
use crate::engine::Engine;
use crate::files::safe_name;
use crate::thing::{Drop, DropFile, Thing};
use crate::{held, CoreError, Result};
use mlua::{Function, HookTriggers, Lua, LuaOptions, LuaSerdeExt, StdLib, Table, Value as Lv, VmState};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const TIME: Duration = Duration::from_millis(200);
const MEMORY: usize = 64 * 1024 * 1024;
/// A file handed to a plugin.
const FILE: u64 = 40 * 1024 * 1024;

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Info {
    pub id: String,
    pub name: String,
    pub version: String,
    pub icon: String,
    pub about: String,
    /// `files` (the thing's own files), `net:<host>`, `run:<program>`, `print`, `secret:<name>`.
    pub permissions: Vec<String>,
    pub main: String,
}

/// A button on Hold, or a step for rules.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Button {
    pub id: String,
    pub label: String,
    /// Kinds of things it is for. Empty: all.
    pub kinds: Vec<String>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Plugin {
    pub info: Info,
    pub on: bool,
    /// Permissions the person did not allow yet. Until then it does nothing.
    pub asks: Vec<String>,
    pub buttons: Vec<Button>,
    pub steps: Vec<Button>,
    pub problem: Option<String>,
}

pub struct Plugins {
    dir: PathBuf,
    /// Keys the person typed in, from the system's safe. Only in memory here.
    secrets: Mutex<BTreeMap<(String, String), String>>,
}

fn good_id(s: &str) -> bool {
    (2..=40).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn good_permission(p: &str) -> bool {
    match p.split_once(':') {
        None => matches!(p, "files" | "print"),
        Some(("net", h)) => {
            h.contains('.')
                && h.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-'))
        }
        Some(("run", x)) => !x.is_empty() && !x.contains(['/', '\\']) && !x.starts_with('-'),
        Some(("secret", x)) => !x.is_empty() && x.len() < 60,
        _ => false,
    }
}

fn read_info(dir: &Path) -> Result<Info> {
    let b = std::fs::read(dir.join("plugin.json")).map_err(|_| CoreError::NotSupported("plugin"))?;
    let i: Info = serde_json::from_slice(&b).map_err(|_| CoreError::NotSupported("plugin"))?;
    let main_ok = !i.main.is_empty() && crate::folder::good_path(&i.main) && dir.join(&i.main).is_file();
    if !good_id(&i.id)
        || i.name.trim().is_empty()
        || !main_ok
        || !i.permissions.iter().all(|p| good_permission(p))
    {
        return Err(CoreError::NotSupported("plugin"));
    }
    Ok(i)
}

impl Plugins {
    pub fn new(dir: PathBuf) -> Plugins {
        Plugins {
            dir,
            secrets: Mutex::default(),
        }
    }

    pub fn secret(&self, plugin: &str, name: &str, value: &str) {
        held(&self.secrets).insert((plugin.into(), name.into()), value.into());
    }

    fn allowed(&self, core: &Engine, id: &str) -> (bool, BTreeSet<String>) {
        let v = core.settings.get(&core.log, "plugins");
        let p = &v[id];
        (
            p["on"].as_bool().unwrap_or(true),
            serde_json::from_value(p["allowed"].clone()).unwrap_or_default(),
        )
    }

    fn write(&self, core: &Engine, id: &str, v: Value) -> Result<()> {
        let mut all = core
            .settings
            .get(&core.log, "plugins")
            .as_object()
            .cloned()
            .unwrap_or_default();
        if v.is_null() {
            all.remove(id);
        } else {
            all.insert(id.into(), v);
        }
        core.settings.set(&core.log, "plugins", Value::Object(all))
    }

    pub fn list(&self, core: &Engine) -> Vec<Plugin> {
        let mut out = vec![];
        for e in std::fs::read_dir(&self.dir).into_iter().flatten().flatten() {
            let Ok(info) = read_info(&e.path()) else { continue };
            let (on, allowed) = self.allowed(core, &info.id);
            let asks: Vec<String> = info
                .permissions
                .iter()
                .filter(|p| !allowed.contains(*p))
                .cloned()
                .collect();
            let mut p = Plugin {
                info,
                on,
                asks,
                ..Default::default()
            };
            // What it can do is asked of its own file, which may do nothing else meanwhile.
            match self
                .load(&p.info, None, &[])
                .and_then(|(_, t, _)| Ok((buttons(&t, "buttons")?, buttons(&t, "steps")?)))
            {
                Ok((b, s)) => (p.buttons, p.steps) = (b, s),
                Err(e) => p.problem = Some(e.code().into()),
            }
            out.push(p);
        }
        out.sort_by(|a, b| a.info.name.cmp(&b.info.name));
        out
    }

    /// Takes one in from a folder or a zip. It does nothing until its permissions are allowed.
    pub fn add(&self, core: &Engine, from: &Path) -> Result<Info> {
        let tmp = core.files.scratch();
        let got = (|| {
            std::fs::create_dir_all(&tmp)?;
            if from.is_dir() {
                copy(from, &tmp, 0)?;
            } else {
                let bad = |_| CoreError::NotSupported("plugin");
                let mut z = zip::ZipArchive::new(std::fs::File::open(from)?).map_err(bad)?;
                if z.len() > 200 {
                    return Err(CoreError::NotSupported("plugin"));
                }
                for i in 0..z.len() {
                    let f = z.by_index(i).map_err(bad)?;
                    let name = f.name().map_err(bad)?.replace('\\', "/");
                    if f.is_dir() || !crate::folder::good_path(&name) {
                        continue;
                    }
                    let to = tmp.join(name.split('/').map(safe_name).collect::<PathBuf>());
                    if let Some(d) = to.parent() {
                        std::fs::create_dir_all(d)?;
                    }
                    std::io::copy(
                        &mut std::io::Read::take(f, 5_000_000),
                        &mut std::fs::File::create(to)?,
                    )?;
                }
            }
            // The zip may hold one folder with the plugin in it.
            let top = if tmp.join("plugin.json").is_file() {
                tmp.clone()
            } else {
                std::fs::read_dir(&tmp)?
                    .flatten()
                    .map(|e| e.path())
                    .find(|p| p.join("plugin.json").is_file())
                    .ok_or(CoreError::NotSupported("plugin"))?
            };
            let info = read_info(&top)?;
            std::fs::create_dir_all(&self.dir)?;
            let to = self.dir.join(&info.id);
            if mark_of(&top)? != mark_of(&to).unwrap_or_default() {
                // Other code under the name of one that is there: what was allowed, was allowed to the old one.
                let (on, _) = self.allowed(core, &info.id);
                self.write(core, &info.id, json!({ "on": on, "allowed": [] }))?;
                held(&self.secrets).retain(|k, _| k.0 != info.id);
            }
            // The one before goes only when the new one lies beside it, whole.
            let new = self.dir.join(format!(".{}", info.id));
            let _ = std::fs::remove_dir_all(&new);
            copy(&top, &new, 0)?;
            let _ = std::fs::remove_dir_all(&to);
            std::fs::rename(&new, &to)?;
            Ok(info)
        })();
        let _ = std::fs::remove_dir_all(&tmp);
        got
    }

    /// The person allows what it asks for, as it was shown to them.
    pub fn allow(&self, core: &Engine, id: &str, permissions: &[String]) -> Result<()> {
        let info = self.info(id)?;
        let ok: Vec<&String> = info
            .permissions
            .iter()
            .filter(|p| permissions.contains(p))
            .collect();
        self.write(core, id, json!({ "on": true, "allowed": ok }))
    }

    pub fn switch(&self, core: &Engine, id: &str, on: bool) -> Result<()> {
        let (_, allowed) = self.allowed(core, id);
        self.write(core, id, json!({ "on": on, "allowed": allowed }))
    }

    pub fn remove(&self, core: &Engine, id: &str) -> Result<()> {
        if good_id(id) {
            let _ = std::fs::remove_dir_all(self.dir.join(id));
        }
        held(&self.secrets).retain(|k, _| k.0 != id);
        self.write(core, id, Value::Null)
    }

    fn info(&self, id: &str) -> Result<Info> {
        if !good_id(id) {
            return Err(CoreError::Missing);
        }
        read_info(&self.dir.join(id)).map_err(|_| CoreError::Missing)
    }

    /// Runs its file in a room of its own: no files, no programs, no loading of other code.
    fn load(
        &self,
        info: &Info,
        core: Option<&Engine>,
        allowed: &[String],
    ) -> Result<(Lua, Table, Arc<Mutex<Clock>>)> {
        let bad = |e: mlua::Error| -> CoreError {
            log::warn!("plugins: {}", short(&e));
            CoreError::NotSupported("plugin")
        };
        let lua = Lua::new_with(
            StdLib::STRING | StdLib::TABLE | StdLib::MATH | StdLib::UTF8 | StdLib::COROUTINE,
            LuaOptions::default(),
        )
        .map_err(bad)?;
        lua.set_memory_limit(MEMORY).map_err(bad)?;
        let clock = Arc::new(Mutex::new(Clock {
            left: TIME,
            since: Some(Instant::now()),
        }));
        let c = clock.clone();
        lua.set_global_hook(HookTriggers::new().every_nth_instruction(10_000), move |_, _| {
            if held(&c).over() {
                return Err(mlua::Error::RuntimeError("too slow".into()));
            }
            Ok(VmState::Continue)
        })
        .map_err(bad)?;
        for name in ["load", "loadfile", "dofile", "require", "collectgarbage"] {
            lua.globals().set(name, Lv::Nil).map_err(bad)?;
        }
        if let Some(core) = core {
            self.tools(&lua, core, info, allowed, &clock).map_err(bad)?;
        }
        let code = std::fs::read_to_string(self.dir.join(&info.id).join(&info.main))?;
        let t: Table = lua
            .load(&code)
            .set_name("plugin")
            // Never compiled code, which Lua does not check.
            .set_mode(mlua::chunk::ChunkMode::Text)
            .eval()
            .map_err(bad)?;
        Ok((lua, t, clock))
    }

    /// What a plugin may call. Each asks for its permission itself.
    fn tools(
        &self,
        lua: &Lua,
        core: &Engine,
        info: &Info,
        allowed: &[String],
        clock: &Arc<Mutex<Clock>>,
    ) -> mlua::Result<()> {
        let y = lua.create_table()?;
        let may = {
            let a: BTreeSet<String> = allowed.iter().cloned().collect();
            move |p: &str| {
                if a.contains(p) {
                    Ok(())
                } else {
                    Err(mlua::Error::RuntimeError(format!("not allowed: {p}")))
                }
            }
        };
        let out = |e: CoreError| mlua::Error::RuntimeError(e.code().into());
        y.set(
            "json",
            lua.create_function(|_, v: Lv| serde_json::to_string(&v).map_err(mlua::Error::external))?,
        )?;
        y.set(
            "parse",
            lua.create_function(|lua, s: String| {
                lua.to_value(&serde_json::from_str::<Value>(&s).map_err(mlua::Error::external)?)
            })?,
        )?;
        let (m, c, k) = (may.clone(), core.clone(), clock.clone());
        y.set(
            "file",
            lua.create_function(move |lua, (thing, n): (String, Option<usize>)| {
                m("files")?;
                held(&k).wait(|| {
                    let t = c
                        .log
                        .thing(&thing)
                        .map_err(out)?
                        .filter(|t| !t.yes("sealed"))
                        .ok_or_else(|| out(CoreError::Missing))?;
                    let f = t
                        .files()
                        .into_iter()
                        .filter(|f| f.role == "main" && !f.tree)
                        .nth(n.unwrap_or(1).max(1) - 1)
                        .ok_or_else(|| out(CoreError::Missing))?;
                    if f.size > FILE {
                        return Err(out(CoreError::Refused("too large")));
                    }
                    lua.create_string(c.read(&f).map_err(out)?)
                })
            })?,
        )?;
        let (m, k) = (may.clone(), clock.clone());
        y.set(
            "fetch",
            lua.create_function(move |lua, o: Table| {
                let url: String = o.get("url")?;
                let host = reqwest::Url::parse(&url)
                    .ok()
                    .filter(|u| u.scheme() == "https")
                    .and_then(|u| u.host_str().map(str::to_string))
                    .unwrap_or_default();
                m(&format!("net:{host}"))?;
                let method: Option<String> = o.get("method")?;
                let headers: Option<BTreeMap<String, String>> = o.get("headers")?;
                let body: Option<mlua::LuaString> = o.get("body")?;
                let body = body.map(|b| b.as_bytes().to_vec());
                let (status, text) = held(&k).wait(|| {
                    fetch(
                        &url,
                        &method.unwrap_or_else(|| "GET".into()),
                        headers.unwrap_or_default(),
                        body,
                    )
                    .map_err(out)
                })?;
                let t = lua.create_table()?;
                t.set("status", status)?;
                t.set("body", lua.create_string(text)?)?;
                Ok(t)
            })?,
        )?;
        let (m, k) = (may.clone(), clock.clone());
        y.set(
            "run",
            lua.create_function(
                move |_, (program, args, input): (String, Option<Vec<String>>, Option<mlua::LuaString>)| {
                    m(&format!("run:{program}"))?;
                    let input = input.map(|b| b.as_bytes().to_vec());
                    held(&k).wait(|| program_run(&program, &args.unwrap_or_default(), input).map_err(out))
                },
            )?,
        )?;
        let (m, c, k) = (may.clone(), core.clone(), clock.clone());
        y.set(
            "print",
            lua.create_function(move |_, thing: String| {
                m("print")?;
                held(&k).wait(|| c.print_thing(&thing).map_err(out))
            })?,
        )?;
        let (m, id) = (may, info.id.clone());
        let secrets = held(&self.secrets).clone();
        y.set(
            "secret",
            lua.create_function(move |_, name: String| {
                m(&format!("secret:{name}"))?;
                Ok(secrets.get(&(id.clone(), name)).cloned())
            })?,
        )?;
        lua.globals().set("yfme", y)
    }

    fn call(&self, core: &Engine, id: &str, list: &str, what: &str, t: &Thing) -> Result<Value> {
        let info = self.info(id)?;
        let (on, allowed) = self.allowed(core, id);
        if !on || info.permissions.iter().any(|p| !allowed.contains(p)) {
            return Err(CoreError::Refused("permission"));
        }
        for p in info.permissions.iter().filter_map(|p| p.strip_prefix("secret:")) {
            if !held(&self.secrets).contains_key(&(id.to_string(), p.to_string())) {
                return Err(CoreError::Refused("secret"));
            }
        }
        let (lua, table, clock) = self.load(&info, Some(core), &info.permissions)?;
        let mut why: &'static str = "plugin";
        let run = || -> mlua::Result<Value> {
            for b in table.get::<Table>(list)?.sequence_values::<Table>() {
                let b = b?;
                if b.get::<String>("id")? == what {
                    let f: Function = b.get("run")?;
                    *held(&clock) = Clock {
                        left: TIME,
                        since: Some(Instant::now()),
                    };
                    let given = lua.to_value(&for_plugin(t))?;
                    let got: Lv = f.call(given)?;
                    return lua.from_value(got);
                }
            }
            Err(mlua::Error::RuntimeError("no such button".into()))
        };
        let out = run();
        if held(&clock).over() {
            why = "too slow";
        }
        out.map_err(|e| {
            log::warn!("plugins: {id}: {}", short(&e));
            CoreError::NotSupported(why)
        })
    }

    /// A button on Hold. What comes back becomes a new thing.
    pub fn button(&self, core: &Engine, id: &str, what: &str, thing: &str) -> Result<Value> {
        let t = core
            .log
            .thing(thing)?
            .filter(|t| !t.yes("sealed"))
            .ok_or(CoreError::Missing)?;
        let v = self.call(core, id, "buttons", what, &t)?;
        self.back(core, id, &t, v, false)
    }

    /// A step of a rule.
    pub fn step(&self, core: &Engine, id: &str, what: &str, t: &Thing) -> Result<()> {
        let v = self.call(core, id, "steps", what, t)?;
        self.back(core, id, t, v, true).map(|_| ())
    }

    fn back(&self, core: &Engine, id: &str, t: &Thing, v: Value, by_rule: bool) -> Result<Value> {
        let s = |k: &str| v[k].as_str().filter(|s| !s.is_empty()).map(str::to_string);
        if s("text").is_none() && s("body").is_none() {
            return Ok(json!({ "say": s("say") }));
        }
        let mut more = Map::new();
        more.insert("of".into(), json!(t.id));
        if by_rule {
            more.insert("rule".into(), json!(id));
        }
        let mut d = Drop {
            text: s("text"),
            title: s("title"),
            kind: s("kind").unwrap_or_default(),
            more,
            ..Default::default()
        };
        if let Some(b) = s("body") {
            let tmp = core.files.scratch();
            std::fs::write(&tmp, b)?;
            d.kind = String::new();
            d.files = vec![DropFile {
                path: Some(tmp.to_string_lossy().into()),
                name: Some(safe_name(&s("name").unwrap_or_else(|| "file.txt".into()))),
                take: true,
                ..Default::default()
            }];
        }
        let c = core.clone();
        let id = crate::api::runtime()?.block_on(async move { c.drop(d).await })?;
        Ok(json!({ "thing": id, "say": s("say") }))
    }
}

/// How long the plugin's own code ran. Waiting for the network or a program does not count.
struct Clock {
    left: Duration,
    since: Option<Instant>,
}

impl Clock {
    fn over(&self) -> bool {
        self.since.is_some_and(|s| s.elapsed() > self.left)
    }
    fn wait<T>(&mut self, f: impl FnOnce() -> T) -> T {
        if let Some(s) = self.since.take() {
            self.left = self.left.saturating_sub(s.elapsed());
        }
        let out = f();
        self.since = Some(Instant::now());
        out
    }
}

fn short(e: &mlua::Error) -> String {
    e.to_string()
        .lines()
        .next()
        .unwrap_or("")
        .chars()
        .take(160)
        .collect()
}

fn buttons(t: &Table, list: &str) -> Result<Vec<Button>> {
    let bad = |_| CoreError::NotSupported("plugin");
    let Some(l) = t.get::<Option<Table>>(list).map_err(bad)? else {
        return Ok(vec![]);
    };
    let mut out = vec![];
    for b in l.sequence_values::<Table>() {
        let b = b.map_err(bad)?;
        let label: String = b.get::<String>("label").map_err(bad)?.chars().take(40).collect();
        out.push(Button {
            id: b.get("id").map_err(bad)?,
            label,
            kinds: b
                .get::<Option<Vec<String>>>("kinds")
                .map_err(bad)?
                .unwrap_or_default(),
        });
    }
    out.truncate(10);
    Ok(out)
}

/// What a plugin sees of a thing: its words, never where copies are or who else has it.
fn for_plugin(t: &Thing) -> Value {
    let tags: Vec<&str> = t.f.keys().filter_map(|k| k.strip_prefix("tag/")).collect();
    let files: Vec<Value> = t
        .files()
        .iter()
        .filter(|f| f.role == "main")
        .map(|f| json!({ "name": f.name, "size": f.size }))
        .collect();
    let note = crate::versions::note_text(&t.f);
    json!({
        "id": t.id, "kind": t.kind, "at": t.at, "name": t.name(), "title": t.text("title"), "note": t.text("note"),
        "text": if note.is_empty() { t.text("text").to_string() } else { note }, "url": t.f.get("link").and_then(|l| l["url"].as_str()).unwrap_or(""),
        "words": t.text("read"), "tags": tags, "files": files,
    })
}

fn fetch(
    url: &str,
    method: &str,
    headers: BTreeMap<String, String>,
    body: Option<Vec<u8>>,
) -> Result<(u16, Vec<u8>)> {
    if crate::node::offline() {
        return Err(CoreError::Link("offline".into()));
    }
    let method = reqwest::Method::from_bytes(method.as_bytes()).map_err(|_| CoreError::Refused("method"))?;
    let url = url.to_string();
    // A redirect to another host would go round the permission, so there are none.
    let c = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(crate::link)?;
    crate::api::runtime()?.block_on(async move {
        let mut r = c.request(method, url);
        for (k, v) in headers {
            r = r.header(k, v);
        }
        if let Some(b) = body {
            r = r.body(b);
        }
        let mut r = r.send().await.map_err(crate::link)?;
        let (s, mut out) = (r.status().as_u16(), vec![]);
        while let Some(b) = r.chunk().await.map_err(crate::link)? {
            out.extend_from_slice(&b);
            if out.len() > 10_000_000 {
                return Err(CoreError::Refused("too large"));
            }
        }
        Ok((s, out))
    })
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn program_run(program: &str, args: &[String], input: Option<Vec<u8>>) -> Result<String> {
    use std::io::Write;
    use std::process::{Command, Stdio};
    let mut c = Command::new(program)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| CoreError::Missing)?;
    let stdin = c.stdin.take();
    if let (Some(mut i), Some(b)) = (stdin, input) {
        std::thread::spawn(move || {
            let _ = i.write_all(&b);
        });
    }
    let out = c.wait_with_output()?;
    if !out.status.success() {
        return Err(CoreError::NotSupported("program"));
    }
    Ok(String::from_utf8_lossy(&out.stdout[..out.stdout.len().min(1_000_000)]).into_owned())
}

#[cfg(any(target_os = "android", target_os = "ios"))]
fn program_run(_: &str, _: &[String], _: Option<Vec<u8>>) -> Result<String> {
    Err(CoreError::NotSupported("program"))
}

/// A fingerprint of everything in a plugin's folder.
fn mark_of(dir: &Path) -> Result<String> {
    fn add(dir: &Path, at: &str, deep: u32, h: &mut blake3::Hasher) -> Result<()> {
        if deep > 4 {
            return Ok(());
        }
        let mut all: Vec<_> = std::fs::read_dir(dir)?.flatten().collect();
        all.sort_by_key(|e| e.file_name());
        for e in all {
            let name = format!("{at}/{}", e.file_name().to_string_lossy());
            let t = e.file_type()?;
            if t.is_dir() {
                add(&e.path(), &name, deep + 1, h)?;
            } else if t.is_file() && e.metadata()?.len() <= 5_000_000 {
                h.update(name.as_bytes());
                h.update(blake3::hash(&std::fs::read(e.path())?).as_bytes());
            }
        }
        Ok(())
    }
    let mut h = blake3::Hasher::new();
    add(dir, "", 0, &mut h)?;
    Ok(h.finalize().to_hex().to_string())
}

fn copy(from: &Path, to: &Path, deep: u32) -> Result<()> {
    if deep > 4 {
        return Err(CoreError::NotSupported("plugin"));
    }
    std::fs::create_dir_all(to)?;
    for e in std::fs::read_dir(from)?.flatten() {
        let t = e.file_type()?;
        let p = to.join(e.file_name());
        if t.is_dir() {
            copy(&e.path(), &p, deep + 1)?;
        } else if t.is_file() && e.metadata()?.len() <= 5_000_000 {
            std::fs::copy(e.path(), p)?;
        }
    }
    Ok(())
}
