use super::{Keyboard, CTRL, SHIFT, SUPER, ALT, KeyCode};
use std::io::Read;
use std::os::fd::AsRawFd;
use std::sync::{mpsc, Arc, atomic::{AtomicBool, Ordering}};
use std::time::{Duration, Instant};
use wl_clipboard_rs::{copy, paste};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

enum Edit {
    Text(String),
    Key(String, Vec<String>),
}

pub(super) struct Worker {
    active: Arc<AtomicBool>,
    tx: mpsc::Sender<Edit>,
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.active.store(false, Ordering::Release);
    }
}

impl Worker {
    pub(super) fn start() -> Result<Self> {
        let active = Arc::new(AtomicBool::new(true));
        let live = active.clone();
        let (tx, rx) = mpsc::channel();
        let mut keyboard = Keyboard::new()?;
        // A clipboard owner can take time to reply. Keep the touchscreen thread free.
        std::thread::Builder::new().name("ii-typing".into()).spawn(move || {
            while let Ok(edit) = rx.recv() {
                if !live.load(Ordering::Acquire) { break; }
                let result = match edit {
                    Edit::Key(name, mods) => named(&name, &mods)
                        .map_or(Ok(()), |(code, mask)| keyboard.press(code, mask)),
                    Edit::Text(text) => type_text(&mut keyboard, &live, &text),
                };
                if result.is_err() {
                    eprintln!("ii_link: could not deliver keyboard input");
                }
            }
        })?;
        Ok(Self { active, tx })
    }

    pub(super) fn text(&self, text: String) {
        let _ = self.tx.send(Edit::Text(text));
    }

    pub(super) fn key(&self, name: String, mods: Vec<String>) {
        let _ = self.tx.send(Edit::Key(name, mods));
    }
}

fn source(bytes: Vec<u8>, mime_type: copy::MimeType) -> copy::MimeSource {
    copy::MimeSource { source: copy::Source::Bytes(bytes.into_boxed_slice()), mime_type }
}

fn formats() -> Result<std::collections::HashSet<String>> {
    match paste::get_mime_types(paste::ClipboardType::Regular, paste::Seat::Unspecified) {
        Ok(types) => Ok(types),
        Err(paste::Error::ClipboardEmpty) => Ok(Default::default()),
        Err(e) => Err(e.into()),
    }
}

fn insert(k: &mut Keyboard, live: &AtomicBool, text: &str) -> Result<()> {
    let start = Instant::now();
    let types = formats()?;
    let mut saved = Vec::new();
    // Never copy a password manager's secret into a new, longer-lived owner.
    if types.contains("x-kde-passwordManagerHint") {
        return Err("protected clipboard".into());
    }
    let mut budget: usize = 16 * 1024 * 1024;
    for mime in ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "text/html", "image/png", "text/uri-list", "x-special/gnome-copied-files"] {
        if !types.contains(mime) { continue; }
        let plain = matches!(mime, "text/plain;charset=utf-8" | "text/plain" | "UTF8_STRING");
        if plain && !saved.is_empty() { continue; }
        let (mut pipe, _) = paste::get_contents(paste::ClipboardType::Regular, paste::Seat::Unspecified, paste::MimeType::Specific(mime))?;
        let mut bytes = Vec::new();
        let mut buf = [0u8; 16384];
        let mut fd = libc::pollfd { fd: pipe.as_raw_fd(), events: libc::POLLIN, revents: 0 };
        loop {
            if start.elapsed() > Duration::from_millis(500) || unsafe { libc::poll(&mut fd, 1, 250) } <= 0 {
                return Err("clipboard read timed out".into());
            }
            let n = pipe.read(&mut buf)?;
            if n == 0 { break; }
            budget = budget.checked_sub(n).ok_or("clipboard too large")?;
            bytes.extend_from_slice(&buf[..n]);
        }
        saved.push(source(bytes, if plain { copy::MimeType::Text } else { copy::MimeType::Specific(mime.into()) }));
    }
    if !types.is_empty() && saved.is_empty() { return Err("unsupported clipboard".into()); }
    if !live.load(Ordering::Acquire) || start.elapsed() > Duration::from_millis(500) || types != formats()? {
        return Ok(());
    }
    let marker = format!("application/x-ii-dictation-{}", rand_id()?);
    let mut opts = copy::Options::new();
    opts.sensitive(true);
    opts.copy_multi(vec![source(text.as_bytes().to_vec(), copy::MimeType::Text),
                         source(Vec::new(), copy::MimeType::Specific(marker.clone()))])?;
    std::thread::sleep(Duration::from_millis(20));
    let mut result = Ok(());
    if live.load(Ordering::Acquire) && formats()?.contains(&marker) {
        result = k.press(KeyCode::KEY_V.0.into(), CTRL);
        std::thread::sleep(Duration::from_millis(120));
    }
    // A newer copy belongs to the user.
    if formats()?.contains(&marker) {
        if saved.is_empty() {
            copy::clear(copy::ClipboardType::Regular, copy::Seat::All)?;
        } else {
            copy::Options::new().copy_multi(saved)?;
        }
    }
    result
}

fn rand_id() -> Result<String> {
    use ring::rand::{SecureRandom, SystemRandom};
    let mut bytes = [0; 12];
    SystemRandom::new().fill(&mut bytes).map_err(|_| "rng")?;
    Ok(hex::encode(bytes))
}

// The two levels of the same US map sent to Wayland. XWayland clients that use
// the seat's map still see the usual hardware positions, including BackSpace.
fn physical(c: char) -> Option<(u32, u32)> {
    const ROWS: &[(u32, &str, &str)] = &[
        (2, "1234567890-=", "!@#$%^&*()_+"),
        (16, "qwertyuiop[]", "QWERTYUIOP{}"),
        (30, "asdfghjkl;'\u{60}", "ASDFGHJKL:\"~"),
        (43, "\\zxcvbnm,./", "|ZXCVBNM<>?"),
    ];
    match c {
        ' ' => return Some((57, 0)),
        '\n' => return Some((28, 0)),
        '\t' => return Some((15, 0)),
        _ => {}
    }
    for &(first, lower, upper) in ROWS {
        if let Some(i) = lower.find(c) { return Some((first + i as u32, 0)); }
        if let Some(i) = upper.find(c) { return Some((first + i as u32, SHIFT)); }
    }
    None
}

fn named(name: &str, mods: &[String]) -> Option<(u32, u32)> {
    let mask = mods.iter().fold(0, |mask, m| mask | match m.as_str() {
        "shift" => SHIFT, "ctrl" => CTRL, "alt" => ALT, "super" => SUPER, _ => 0,
    });
    let code = match name {
        "Escape" => 1, "BackSpace" => 14, "Tab" => 15, "Return" => 28, "space" => 57,
        "F1" => 59, "F2" => 60, "F3" => 61, "F4" => 62, "F5" => 63, "F6" => 64,
        "F7" => 65, "F8" => 66, "F9" => 67, "F10" => 68, "F11" => 87, "F12" => 88,
        "Home" => 102, "Up" => 103, "Page_Up" => 104, "Left" => 105, "Right" => 106,
        "End" => 107, "Down" => 108, "Page_Down" => 109, "Insert" => 110, "Delete" => 111,
        "XF86AudioMute" => 113, "XF86AudioLowerVolume" => 114, "XF86AudioRaiseVolume" => 115,
        "Menu" => 127, "Super_L" => 125, "XF86AudioNext" => 163, "XF86AudioPlay" => 164,
        "XF86AudioPrev" => 165,
        _ if name.len() == 1 => {
            let (code, shift) = physical(name.chars().next()?.to_ascii_lowercase())?;
            return Some((code, mask | shift));
        }
        _ => return None,
    };
    Some((code, mask))
}

fn type_text(k: &mut Keyboard, live: &AtomicBool, text: &str) -> Result<()> {
    // A leading NUL identifies a dictation fragment. Never treat its contents as keys.
    if let Some(body) = text.strip_prefix('\0') {
        if !body.is_empty() && !body.chars().any(char::is_control) {
            return insert(k, live, body);
        }
        return Ok(());
    }
    if !text.is_ascii() && !text.chars().any(char::is_control) {
        return insert(k, live, text);
    }
    for c in text.chars() {
        if !live.load(Ordering::Acquire) { break; }
        if let Some((code, mask)) = physical(c) {
            k.press(code, mask)?;
        } else if !c.is_control() {
            insert(k, live, &c.to_string())?;
        }
    }
    Ok(())
}

#[test]
fn physical_keys_do_not_depend_on_input_order() {
    assert_eq!(physical('t'), Some((20, 0)));
    assert_eq!(physical('A'), Some((30, SHIFT)));
    assert_eq!(physical('v'), Some((47, 0)));
    assert_eq!(physical('!'), Some((2, SHIFT)));
    assert_eq!(physical('é'), None);
    assert_eq!(named("BackSpace", &[]), Some((14, 0)));
    assert_eq!(named("Delete", &[]), Some((111, 0)));
    assert_eq!(named("V", &["ctrl".into()]), Some((47, CTRL)));
    assert_eq!(named("Return", &[]), Some((28, 0)));
    let codes: std::collections::HashSet<_> = (' '..='~').map(|c| physical(c).unwrap()).collect();
    assert_eq!(codes.len(), 95);
}
