//! This computer's own clipboard, shortcuts over other apps, the app in front, and how long nobody touched it.
use super::{is_secret, Board, Copied};
use crate::engine::Engine;
use crate::{held, link, CoreError, Result};
use clipboard_rs::common::RustImage;
use clipboard_rs::{
    Clipboard, ClipboardContent, ClipboardContext, ClipboardHandler, ClipboardWatcher,
    ClipboardWatcherContext,
};
use enigo::{Direction, Enigo, Key, Keyboard, Settings};
use global_hotkey::hotkey::HotKey;
use global_hotkey::{GlobalHotKeyEvent, HotKeyState};
use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::path::Path;
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

fn cb(e: Box<dyn std::error::Error + Send + Sync>) -> CoreError {
    log::debug!("clip: {e}");
    CoreError::NotSupported("clipboard")
}

pub struct Own {
    ctx: Mutex<ClipboardContext>,
}

impl Own {
    pub fn new() -> Result<Own> {
        Ok(Own {
            ctx: Mutex::new(ClipboardContext::new().map_err(cb)?),
        })
    }

    /// What stands there now. A picture is written to `scratch`.
    pub fn read(&self, scratch: &Path) -> Result<Copied> {
        let c = held(&self.ctx);
        let formats = c.available_formats().map_err(cb)?;
        let mut out = Copied {
            secret: formats.iter().any(|f| is_secret(f)),
            ..Default::default()
        };
        // Windows says "not in the history" with a number, KDE's password apps with a word.
        let says = |name: &str, bad: &dyn Fn(&[u8]) -> bool| {
            formats.iter().any(|f| f == name) && c.get_buffer(name).is_ok_and(|b| bad(&b))
        };
        out.secret |= says("CanIncludeInClipboardHistory", &|b| b.iter().all(|x| *x == 0));
        out.secret |= says("x-kde-passwordManagerHint", &|b| b.starts_with(b"secret"));
        if out.secret {
            return Ok(out);
        }
        if let Ok(f) = c.get_files() {
            out.files = f
                .into_iter()
                .map(|f| from_uri(&f))
                .filter(|f| Path::new(f).exists())
                .collect();
            if !out.files.is_empty() {
                return Ok(out);
            }
        }
        out.text = c
            .get_text()
            .unwrap_or_default()
            .trim_end_matches('\0')
            .to_string();
        if !out.text.is_empty() {
            out.html = c.get_html().unwrap_or_default();
            return Ok(out);
        }
        if let Ok(i) = c.get_image() {
            if !i.is_empty() {
                i.to_png()
                    .and_then(|p| p.save_to_path(&scratch.to_string_lossy()))
                    .map_err(cb)?;
                out.picture = Some(scratch.to_string_lossy().into());
            }
        }
        Ok(out)
    }
}

fn from_uri(s: &str) -> String {
    let Some(p) = s.strip_prefix("file://") else {
        return s.to_string();
    };
    let b = p.as_bytes();
    let (mut out, mut i) = (vec![], 0);
    while i < b.len() {
        match (
            b[i],
            p.get(i + 1..i + 3).and_then(|h| u8::from_str_radix(h, 16).ok()),
        ) {
            (b'%', Some(x)) => {
                out.push(x);
                i += 3;
            }
            (x, _) => {
                out.push(x);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

impl Board for Own {
    fn write(&self, c: &Copied) -> Result<()> {
        let ctx = held(&self.ctx);
        if !c.files.is_empty() {
            return ctx.set_files(c.files.clone()).map_err(cb);
        }
        if let Some(p) = &c.picture {
            let i = clipboard_rs::RustImageData::from_path(p).map_err(cb)?;
            return ctx.set_image(i).map_err(cb);
        }
        let mut all = vec![ClipboardContent::Text(c.text.clone())];
        if !c.html.is_empty() {
            all.push(ClipboardContent::Html(c.html.clone()));
        }
        ctx.set(all).map_err(cb)
    }
}

struct Heard(Sender<()>);

impl ClipboardHandler for Heard {
    fn on_clipboard_change(&mut self) {
        let _ = self.0.send(());
    }
}

/// Watches until yfme stops.
pub fn watch(core: &Engine) -> Result<()> {
    let own = Arc::new(Own::new()?);
    *held(&core.clips.board) = Some(own.clone());
    let (tx, rx) = channel();
    std::thread::Builder::new().name("clipboard".into()).spawn(
        move || match ClipboardWatcherContext::new() {
            Ok(mut w) => {
                w.add_handler(Heard(tx)).start_watch();
            }
            Err(e) => log::warn!("clip: no watching here: {e}"),
        },
    )?;
    let core = core.clone();
    std::thread::Builder::new()
        .name("copies".into())
        .spawn(move || loop {
            match rx.recv_timeout(Duration::from_secs(5)) {
                Ok(()) => {
                    // Programs write several forms one after the other. Read once they are done.
                    std::thread::sleep(Duration::from_millis(60));
                    while rx.try_recv().is_ok() {}
                    let app = front_app();
                    let took = own
                        .read(&core.files.scratch())
                        .and_then(|c| core.copied(Copied { app, ..c }));
                    if let Err(e) = took {
                        log::warn!("clip: {}", e.code());
                    }
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => {
                    *held(&core.clips.problem) = Some("wayland".into());
                    core.refresh();
                    return;
                }
            }
            if core.is_stopping() {
                return;
            }
        })?;
    Ok(())
}

/// Reads the clipboard now: for systems that do not let it be watched, when the shortcut is pressed.
pub fn take_now(core: &Engine) -> Result<()> {
    let c = Own::new()?.read(&core.files.scratch())?;
    core.copied(Copied {
        app: String::new(),
        ..c
    })?;
    Ok(())
}

// ---- the app in front ----

/// The window that had the keys before yfme's own came up.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Front(pub u64);

static BEFORE: Mutex<Option<Front>> = Mutex::new(None);

pub fn remember_front() {
    *held(&BEFORE) = here::front();
}

pub fn front_app() -> String {
    here::front().map(here::name).unwrap_or_default()
}

/// Milliseconds since the last key or pointer. `None` where the system does not say it.
pub fn idle() -> Option<u64> {
    here::idle()
}

/// Whether yfme may press the paste keys in other apps. A Mac asks its person first: `ask` shows that question, with the way to
/// the page of its settings, and puts yfme on the list there.
pub fn may_paste(ask: bool) -> bool {
    here::may_type() || (ask && here::ask_to_type())
}

/// Gives the keys back to the app from before and pastes there.
pub fn paste_in_front() -> Result<()> {
    if !here::may_type() {
        return Err(std::io::Error::from(std::io::ErrorKind::PermissionDenied).into());
    }
    if let Some(f) = *held(&BEFORE) {
        here::raise(f);
        let t = Instant::now();
        while here::front() != Some(f) && t.elapsed() < Duration::from_millis(600) {
            std::thread::sleep(Duration::from_millis(15));
        }
        std::thread::sleep(Duration::from_millis(40));
    }
    press_paste()
}

fn press_paste() -> Result<()> {
    let bad = |e: enigo::InputError| CoreError::Link(e.to_string());
    let mut e = Enigo::new(&Settings::default()).map_err(|e| CoreError::Link(e.to_string()))?;
    let with = if cfg!(target_os = "macos") {
        Key::Meta
    } else {
        Key::Control
    };
    e.key(with, Direction::Press).map_err(bad)?;
    let done = here::press_v(&mut e).map_err(bad);
    e.key(with, Direction::Release).map_err(bad)?;
    done
}

// ---- shortcuts ----

type Keys = HashMap<String, String>;

enum Ask {
    Set(Keys, Sender<Map<String, Value>>),
    Order(bool),
}

/// The way to the thread that holds the keys. A device that was removed from its chat starts anew in the same process,
/// and then there is a new one.
static ASK: Mutex<Option<Sender<Ask>>> = Mutex::new(None);

/// Sets the shortcuts. Gives for each that did not work why: `taken`, or `unknown` keys.
pub fn shortcuts(keys: Keys) -> Result<Map<String, Value>> {
    let (tx, rx) = channel();
    held(&ASK)
        .as_ref()
        .ok_or(CoreError::NotSupported("shortcuts"))?
        .send(Ask::Set(keys, tx))
        .map_err(link)?;
    rx.recv_timeout(Duration::from_secs(5)).map_err(link)
}

/// While several copies wait to be pasted in order, yfme listens for the paste keys themselves.
pub fn order_mode(on: bool) {
    if let Some(a) = held(&ASK).as_ref() {
        let _ = a.send(Ask::Order(on));
    }
}

/// Whether shortcuts over other apps work here. On Wayland the desktop has to start `yfme open picker` itself.
pub fn has_shortcuts() -> bool {
    !(cfg!(target_os = "linux") && std::env::var_os("WAYLAND_DISPLAY").is_some())
}

pub fn listen(core: &Engine) -> Result<()> {
    if !has_shortcuts() {
        return Ok(());
    }
    let (tx, rx) = channel::<Ask>();
    *held(&ASK) = Some(tx);
    let core = core.clone();
    std::thread::Builder::new()
        .name("shortcuts".into())
        .spawn(move || here::on_key_thread(move |m, pump| run_shortcuts(&core, m, &rx, pump)))?;
    Ok(())
}

fn run_shortcuts(core: &Engine, m: &here::Manager, rx: &Receiver<Ask>, pump: &dyn Fn(Duration)) {
    let paste: Option<HotKey> = if cfg!(target_os = "macos") {
        "Command+KeyV"
    } else {
        "Control+KeyV"
    }
    .parse()
    .ok();
    let mut now: HashMap<u32, (String, HotKey)> = HashMap::new();
    let mut order: Option<Instant> = None;
    loop {
        pump(Duration::from_millis(if order.is_some() { 20 } else { 120 }));
        while let Ok(a) = rx.try_recv() {
            match a {
                Ask::Set(keys, tell) => {
                    for (_, k) in now.values() {
                        let _ = m.unregister(*k);
                    }
                    now.clear();
                    let mut bad = Map::new();
                    for (name, k) in keys.into_iter().filter(|(_, k)| !k.is_empty()) {
                        match parse(&k) {
                            Some(h) => match m.register(h) {
                                Ok(()) => {
                                    now.insert(h.id(), (name, h));
                                }
                                Err(_) => {
                                    bad.insert(name, json!("taken"));
                                }
                            },
                            None => {
                                bad.insert(name, json!("unknown"));
                            }
                        }
                    }
                    let _ = tell.send(bad);
                }
                Ask::Order(on) => {
                    let Some(p) = paste else { continue };
                    if on && order.is_none() && m.register(p).is_ok() {
                        order = Some(Instant::now());
                    } else if on {
                        order = order.map(|_| Instant::now());
                    } else if order.take().is_some() {
                        let _ = m.unregister(p);
                    }
                }
            }
        }
        while let Ok(e) = GlobalHotKeyEvent::receiver().try_recv() {
            if e.state != HotKeyState::Pressed {
                continue;
            }
            if let (Some(p), true) = (paste, order.is_some() && paste.is_some_and(|p| p.id() == e.id)) {
                // Let go of the keys for a moment, or this would only call itself.
                let _ = m.unregister(p);
                pump(Duration::from_millis(5));
                let _ = press_paste();
                pump(Duration::from_millis(180));
                let left = core.clip_next().unwrap_or(0);
                order = (left > 0 && m.register(p).is_ok()).then(Instant::now);
                continue;
            }
            if let Some((name, _)) = now.get(&e.id) {
                remember_front();
                if name == "picker" && held(&core.clips.problem).is_some() {
                    let _ = take_now(core);
                }
                core.event(json!({ "t": "open_window", "window": name }));
            }
        }
        if let Some(p) = paste.filter(|_| order.is_some_and(|t| t.elapsed() > Duration::from_secs(120))) {
            // Nobody pastes any more: the keys are theirs again.
            let _ = m.unregister(p);
            order = None;
            let _ = core.clip_order(vec![]);
        }
        if core.is_stopping() {
            return;
        }
    }
}

/// `Ctrl+Shift+V` as a person writes it.
pub fn parse(s: &str) -> Option<HotKey> {
    let mut out = vec![];
    for p in s.split('+').map(str::trim) {
        let l = p.to_lowercase();
        out.push(match l.as_str() {
            "ctrl" | "control" => "Control".to_string(),
            "cmd" | "command" | "win" | "super" | "meta" => "Super".into(),
            "alt" | "option" => "Alt".into(),
            "shift" => "Shift".into(),
            _ if l.len() == 1 && l.as_bytes()[0].is_ascii_alphabetic() => format!("Key{}", l.to_uppercase()),
            _ if l.len() == 1 && l.as_bytes()[0].is_ascii_digit() => format!("Digit{l}"),
            _ => p.to_string(),
        });
    }
    out.join("+").parse().ok()
}

/// The folder where pasted files with their real names lie. Emptied at each start.
pub fn clean(dir: &Path) {
    let _ = std::fs::remove_dir_all(dir.join("paste"));
}

#[cfg(windows)]
mod here {
    use super::Front;
    use enigo::{Direction, Enigo, InputResult, Key, Keyboard};
    pub use global_hotkey::GlobalHotKeyManager as Manager;
    use std::ffi::c_void;
    use std::time::Duration;

    #[repr(C)]
    struct LastInput {
        size: u32,
        time: u32,
    }
    #[repr(C)]
    struct Msg {
        hwnd: *mut c_void,
        message: u32,
        w: usize,
        l: isize,
        time: u32,
        x: i32,
        y: i32,
        more: u32,
    }

    #[link(name = "user32")]
    extern "system" {
        fn GetForegroundWindow() -> *mut c_void;
        fn SetForegroundWindow(w: *mut c_void) -> i32;
        fn GetWindowThreadProcessId(w: *mut c_void, pid: *mut u32) -> u32;
        fn AttachThreadInput(a: u32, b: u32, on: i32) -> i32;
        fn GetLastInputInfo(i: *mut LastInput) -> i32;
        fn PeekMessageW(m: *mut Msg, w: *mut c_void, from: u32, to: u32, remove: u32) -> i32;
        fn TranslateMessage(m: *const Msg) -> i32;
        fn DispatchMessageW(m: *const Msg) -> isize;
        fn MsgWaitForMultipleObjectsEx(n: u32, h: *const *mut c_void, ms: u32, wake: u32, flags: u32) -> u32;
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn GetTickCount() -> u32;
        fn GetCurrentThreadId() -> u32;
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> *mut c_void;
        fn CloseHandle(h: *mut c_void) -> i32;
        fn QueryFullProcessImageNameW(h: *mut c_void, flags: u32, name: *mut u16, size: *mut u32) -> i32;
    }

    pub fn front() -> Option<Front> {
        // SAFETY: takes nothing and gives a handle or null.
        let w = unsafe { GetForegroundWindow() };
        (!w.is_null()).then_some(Front(w as usize as u64))
    }

    pub fn raise(f: Front) {
        let w = f.0 as usize as *mut c_void;
        // SAFETY: a window that is gone makes these calls fail, nothing more. The thread is let go of again.
        unsafe {
            let there = GetWindowThreadProcessId(GetForegroundWindow(), std::ptr::null_mut());
            let me = GetCurrentThreadId();
            // Only the program in front may bring another one forward.
            let joined = there != 0 && there != me && AttachThreadInput(me, there, 1) != 0;
            SetForegroundWindow(w);
            if joined {
                AttachThreadInput(me, there, 0);
            }
        }
    }

    pub fn name(f: Front) -> String {
        let mut pid = 0;
        let mut buf = [0u16; 1024];
        let mut n = buf.len() as u32;
        // SAFETY: the pointers are to local values that outlive the calls, and the handle is closed.
        unsafe {
            GetWindowThreadProcessId(f.0 as usize as *mut c_void, &mut pid);
            let h = OpenProcess(0x1000, 0, pid);
            if h.is_null() {
                return String::new();
            }
            let ok = QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut n);
            CloseHandle(h);
            if ok == 0 {
                return String::new();
            }
        }
        let p = String::from_utf16_lossy(&buf[..(n as usize).min(buf.len())]);
        p.rsplit('\\')
            .next()
            .unwrap_or("")
            .trim_end_matches(".exe")
            .to_string()
    }

    pub fn idle() -> Option<u64> {
        let mut i = LastInput { size: 8, time: 0 };
        // SAFETY: `i` has the size it says and lives through the call.
        let ok = unsafe { GetLastInputInfo(&mut i) } != 0;
        // SAFETY: takes nothing.
        ok.then(|| unsafe { GetTickCount() }.wrapping_sub(i.time) as u64)
    }

    pub fn may_type() -> bool {
        true
    }

    pub fn ask_to_type() -> bool {
        true
    }

    pub fn press_v(e: &mut Enigo) -> InputResult<()> {
        e.key(Key::Other(0x56), Direction::Click)
    }

    pub fn on_key_thread(run: impl FnOnce(&Manager, &dyn Fn(Duration))) {
        let Ok(m) = Manager::new() else { return };
        run(&m, &|wait| {
            // SAFETY: the message is a local value; the calls are made on the thread that owns the manager's window.
            unsafe {
                MsgWaitForMultipleObjectsEx(0, std::ptr::null(), wait.as_millis() as u32, 0x04ff, 0x0004);
                let mut x: Msg = std::mem::zeroed();
                while PeekMessageW(&mut x, std::ptr::null_mut(), 0, 0, 1) != 0 {
                    TranslateMessage(&x);
                    DispatchMessageW(&x);
                }
            }
        });
    }
}

#[cfg(target_os = "macos")]
mod here {
    use super::Front;
    use enigo::{Direction, Enigo, InputResult, Keyboard};
    use global_hotkey::hotkey::HotKey;
    use objc2_app_kit::{NSApplicationActivationOptions, NSRunningApplication, NSWorkspace};
    use std::ffi::c_void;
    use std::time::Duration;

    #[link(name = "ApplicationServices", kind = "framework")]
    extern "C" {
        fn AXIsProcessTrusted() -> bool;
        fn CGRequestPostEventAccess() -> bool;
        fn CGEventSourceSecondsSinceLastEventType(state: i32, kind: u32) -> f64;
    }
    extern "C" {
        static _dispatch_main_q: c_void;
        fn dispatch_sync_f(queue: *const c_void, context: *mut c_void, work: extern "C" fn(*mut c_void));
    }

    /// Runs something on the main thread and waits for it. Shortcuts are set only there.
    fn on_main<T>(f: impl FnOnce() -> T) -> Option<T> {
        struct Job<F, T>(Option<F>, Option<T>);
        extern "C" fn go<F: FnOnce() -> T, T>(p: *mut c_void) {
            // SAFETY: `p` is the job below, which waits on its own stack until this is done.
            let j = unsafe { &mut *(p as *mut Job<F, T>) };
            if let Some(f) = j.0.take() {
                j.1 = Some(f());
            }
        }
        fn send<F: FnOnce() -> T, T>(j: &mut Job<F, T>) {
            // SAFETY: the main queue lives as long as the program; the call comes back after `go` ran.
            unsafe {
                dispatch_sync_f(
                    std::ptr::addr_of!(_dispatch_main_q),
                    j as *mut Job<F, T> as *mut c_void,
                    go::<F, T>,
                )
            }
        }
        let mut j = Job(Some(f), None);
        send(&mut j);
        j.1
    }

    /// The manager lives on the main thread. This hands the calls over.
    pub struct Manager(*const global_hotkey::GlobalHotKeyManager);

    impl Manager {
        pub fn register(&self, k: HotKey) -> Result<(), ()> {
            let p = self.0 as usize;
            // SAFETY: the manager was leaked on purpose and is used on the main thread only.
            on_main(move || {
                unsafe { &*(p as *const global_hotkey::GlobalHotKeyManager) }
                    .register(k)
                    .map_err(|_| ())
            })
            .unwrap_or(Err(()))
        }
        pub fn unregister(&self, k: HotKey) -> Result<(), ()> {
            let p = self.0 as usize;
            // SAFETY: as above.
            on_main(move || {
                unsafe { &*(p as *const global_hotkey::GlobalHotKeyManager) }
                    .unregister(k)
                    .map_err(|_| ())
            })
            .unwrap_or(Err(()))
        }
    }

    pub fn front() -> Option<Front> {
        let a = NSWorkspace::sharedWorkspace().frontmostApplication()?;
        Some(Front(a.processIdentifier() as u64))
    }

    pub fn raise(f: Front) {
        if let Some(a) = NSRunningApplication::runningApplicationWithProcessIdentifier(f.0 as i32) {
            a.activateWithOptions(NSApplicationActivationOptions::ActivateAllWindows);
        }
    }

    pub fn name(f: Front) -> String {
        NSRunningApplication::runningApplicationWithProcessIdentifier(f.0 as i32)
            .and_then(|a| a.localizedName())
            .map(|n| n.to_string())
            .unwrap_or_default()
    }

    pub fn idle() -> Option<u64> {
        // SAFETY: two plain numbers go in, one comes out: any event, in this login.
        let s = unsafe { CGEventSourceSecondsSinceLastEventType(0, u32::MAX) };
        (s >= 0.0).then_some((s * 1000.0) as u64)
    }

    pub fn may_type() -> bool {
        // SAFETY: takes nothing.
        unsafe { AXIsProcessTrusted() }
    }

    pub fn ask_to_type() -> bool {
        // SAFETY: takes nothing. It is there since macOS 10.15.
        unsafe { CGRequestPostEventAccess() }
    }

    pub fn press_v(e: &mut Enigo) -> InputResult<()> {
        // The key with V on it. Asking for it by letter is only allowed on the main thread.
        e.raw(9, Direction::Click)
    }

    pub fn on_key_thread(run: impl FnOnce(&Manager, &dyn Fn(Duration))) {
        let m = on_main(|| {
            global_hotkey::GlobalHotKeyManager::new()
                .ok()
                .map(|m| Box::into_raw(Box::new(m)) as usize)
        })
        .flatten();
        if let Some(p) = m {
            run(&Manager(p as *const _), &|wait| std::thread::sleep(wait));
        }
    }
}

#[cfg(target_os = "linux")]
mod here {
    use super::Front;
    use enigo::{Direction, Enigo, InputResult, Key, Keyboard};
    pub use global_hotkey::GlobalHotKeyManager as Manager;
    use std::time::Duration;
    use x11rb::connection::Connection;
    use x11rb::protocol::screensaver::ConnectionExt as _;
    use x11rb::protocol::xproto::{AtomEnum, ClientMessageEvent, ConnectionExt as _, EventMask};
    use x11rb::rust_connection::RustConnection;

    fn x() -> Option<(RustConnection, u32)> {
        if std::env::var_os("WAYLAND_DISPLAY").is_some() {
            return None;
        }
        let (c, n) = x11rb::connect(None).ok()?;
        let root = c.setup().roots.get(n)?.root;
        Some((c, root))
    }

    fn atom(c: &RustConnection, name: &str) -> Option<u32> {
        Some(c.intern_atom(false, name.as_bytes()).ok()?.reply().ok()?.atom)
    }

    pub fn front() -> Option<Front> {
        let (c, root) = x()?;
        let a = atom(&c, "_NET_ACTIVE_WINDOW")?;
        let w = c
            .get_property(false, root, a, AtomEnum::WINDOW, 0, 1)
            .ok()?
            .reply()
            .ok()?
            .value32()?
            .next()?;
        (w != 0).then_some(Front(w as u64))
    }

    pub fn raise(f: Front) {
        let Some((c, root)) = x() else { return };
        let Some(a) = atom(&c, "_NET_ACTIVE_WINDOW") else {
            return;
        };
        // 2: asked for by the person, so the window manager does it.
        let e = ClientMessageEvent::new(32, f.0 as u32, a, [2, 0, 0, 0, 0]);
        let _ = c.send_event(
            false,
            root,
            EventMask::SUBSTRUCTURE_REDIRECT | EventMask::SUBSTRUCTURE_NOTIFY,
            e,
        );
        let _ = c.flush();
        let _ = c.get_input_focus().map(|r| r.reply());
    }

    pub fn name(f: Front) -> String {
        let get = || -> Option<String> {
            let (c, _) = x()?;
            let v = c
                .get_property(false, f.0 as u32, AtomEnum::WM_CLASS, AtomEnum::STRING, 0, 256)
                .ok()?
                .reply()
                .ok()?
                .value;
            // Two names, the second is the program's.
            v.split(|b| *b == 0)
                .rfind(|p| !p.is_empty())
                .map(|p| String::from_utf8_lossy(p).into_owned())
        };
        get().unwrap_or_default()
    }

    pub fn idle() -> Option<u64> {
        let (c, root) = x()?;
        let i = c.screensaver_query_info(root).ok()?.reply().ok()?;
        Some(i.ms_since_user_input as u64)
    }

    pub fn may_type() -> bool {
        std::env::var_os("WAYLAND_DISPLAY").is_none() && std::env::var_os("DISPLAY").is_some()
    }

    /// Nobody to ask: without X11 no program may.
    pub fn ask_to_type() -> bool {
        false
    }

    pub fn press_v(e: &mut Enigo) -> InputResult<()> {
        e.key(Key::Unicode('v'), Direction::Click)
    }

    pub fn on_key_thread(run: impl FnOnce(&Manager, &dyn Fn(Duration))) {
        let Ok(m) = Manager::new() else { return };
        run(&m, &|wait| std::thread::sleep(wait));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shortcuts_as_people_write_them() {
        assert_eq!(parse("Ctrl+Shift+V"), "Control+Shift+KeyV".parse().ok());
        assert_eq!(parse("Cmd + 1"), "Super+Digit1".parse().ok());
        assert!(parse("Ctrl+Shift+F5").is_some() && parse("Alt+Space").is_some());
        assert!(parse("Ctrl+Banana").is_none() && parse("").is_none());
    }

    #[test]
    fn file_addresses() {
        assert_eq!(from_uri("file:///home/a%20b/%C3%BC.txt"), "/home/a b/ü.txt");
        assert_eq!(from_uri("/plain/100%"), "/plain/100%");
    }
}
