//! A drag begun by touch, carried by a pointer.
//!
//! Hyprland repicks the surface under the finger while a drag is on, but leaves the drag's
//! focus where it began (`mouseMoveUnified` skips `setPointerFocus` for a given position), so
//! no other window or shell surface ever hears it. Pointer motion does move that focus, and
//! the finger lifting still drops. So once a drag is known to be on, a virtual pointer
//! follows the finger.
//!
//! Nothing tells the helper that a drag is on. It asks: when the finger leaves the window it
//! went down on (or the shell's Drag Assist is open), the pointer goes once to a strip on the
//! output's left edge where the shell has a drop area. Only a drag is heard there, the shell
//! says so, and the pointer goes to the finger. A plain scroll is never followed: it would
//! move hover and keyboard focus along with it.

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::time::{Duration, Instant};

use serde_json::Value;
use wayland_client::globals::{registry_queue_init, GlobalListContents};
use wayland_client::protocol::{wl_output, wl_registry};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle};
use wayland_protocols_wlr::virtual_pointer::v1::client::{
    zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1, zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1,
};

/// Where the shell's strip is (MirrorTouchAssist.qml, `leftMagneticEdge`): 14 px wide,
/// centred on the left edge.
const STRIP: (f64, f64) = (0.002, 0.5);
/// How far a finger goes before its movement can be a drag.
const TRAVEL: f64 = 0.015;
/// The output's sides, where a window that fills it is never left.
/// As wide as the overlay's sides are while a drag is on.
const EDGE: f64 = 0.07;
/// The app may start its drag after the finger is already out.
const RETRY: Duration = Duration::from_millis(250);
const PROBES: u8 = 4;

/// x, y, w, h in 0–1 of the output.
pub(super) type Rect = (f64, f64, f64, f64);

#[derive(Debug, PartialEq, Clone, Copy)]
pub(super) enum Act {
    None,
    To(f64, f64),
    /// The finger that carried the drag is up.
    Done,
}

struct Touch {
    id: i64,
    start: (f64, f64),
    at: (f64, f64),
    /// The window it went down on, looked up once; `Some(None)` is a shell surface.
    window: Option<Option<Rect>>,
    probes: u8,
    probed: Option<Instant>,
    following: bool,
}

/// When to ask and when to follow, without the devices.
#[derive(Default)]
pub(super) struct Follow {
    watch: bool,
    eager: bool,
    touch: Option<Touch>,
    /// The touch that could have been a drag ended, or became something else, and fingers
    /// are still down.
    spent: bool,
}

impl Follow {
    pub(super) fn set(&mut self, watch: bool, eager: bool, now: Instant) -> Act {
        let opened = eager && !self.eager;
        self.watch = watch;
        self.eager = eager;
        if !watch {
            self.touch = None;
            return Act::None;
        }
        // A finger resting on a drag sends no frame to ask with.
        match self.touch.as_mut() {
            Some(t) if opened && !t.following && moved(t) => probe(t, now),
            _ => Act::None,
        }
    }

    /// The shell heard a drag on the strip.
    pub(super) fn confirm(&mut self) -> Act {
        match self.touch.as_mut() {
            Some(t) if t.probes > 0 && !t.following => {
                t.following = true;
                Act::To(t.at.0, t.at.1)
            }
            _ => Act::None,
        }
    }

    pub(super) fn frame(&mut self, fingers: &[(i64, f64, f64)], now: Instant, window: impl FnOnce() -> Option<Rect>) -> Act {
        if fingers.is_empty() {
            self.spent = false;
            return match self.touch.take() {
                Some(t) if t.following => Act::Done,
                _ => Act::None,
            };
        }
        if !self.watch || self.spent {
            return Act::None;
        }
        let Some(t) = self.touch.as_mut() else {
            if let [(id, x, y)] = *fingers {
                self.touch = Some(Touch { id, start: (x, y), at: (x, y), window: None, probes: 0, probed: None, following: false });
            } else {
                self.spent = true;
            }
            return Act::None;
        };
        let Some(&(_, x, y)) = fingers.iter().find(|f| f.0 == t.id) else {
            let done = t.following;
            self.touch = None;
            self.spent = true;
            return if done { Act::Done } else { Act::None };
        };
        t.at = (x, y);
        if t.following {
            return Act::To(x, y);
        }
        if fingers.len() > 1 {
            // A scroll or a pinch.
            self.touch = None;
            self.spent = true;
            return Act::None;
        }
        if !moved(t) || t.probes >= PROBES || t.probed.is_some_and(|p| now.duration_since(p) < RETRY) {
            return Act::None;
        }
        if !self.eager {
            let start = t.start;
            let window = *t.window.get_or_insert_with(|| window().filter(|r| inside(*r, start)));
            let at_side = !(EDGE..=1.0 - EDGE).contains(&x);
            if !at_side && window.is_some_and(|r| inside(r, (x, y))) {
                return Act::None;
            }
        }
        probe(t, now)
    }
}

fn moved(t: &Touch) -> bool {
    (t.at.0 - t.start.0).abs().max((t.at.1 - t.start.1).abs()) > TRAVEL
}

fn inside((x, y, w, h): Rect, (px, py): (f64, f64)) -> bool {
    px >= x && px <= x + w && py >= y && py <= y + h
}

fn probe(t: &mut Touch, now: Instant) -> Act {
    t.probes += 1;
    t.probed = Some(now);
    Act::To(STRIP.0, STRIP.1)
}

/// The focused window on `output`: touching a window focuses it, so this is the one a drag
/// came from.
pub(super) fn focused_window(output: &str) -> Option<Rect> {
    rect_on(&ask("j/activewindow")?, &ask("j/monitors")?, output)
}

fn ask(what: &str) -> Option<Value> {
    let dir = std::env::var("XDG_RUNTIME_DIR").ok()?;
    let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let mut s = UnixStream::connect(format!("{dir}/hypr/{sig}/.socket.sock")).ok()?;
    s.set_read_timeout(Some(Duration::from_millis(60))).ok()?;
    s.set_write_timeout(Some(Duration::from_millis(60))).ok()?;
    s.write_all(what.as_bytes()).ok()?;
    let mut out = Vec::new();
    s.read_to_end(&mut out).ok()?;
    serde_json::from_slice(&out).ok()
}

fn rect_on(win: &Value, monitors: &Value, output: &str) -> Option<Rect> {
    let m = monitors.as_array()?.iter().find(|m| m["name"] == output)?;
    let scale = m["scale"].as_f64().filter(|s| *s > 0.0).unwrap_or(1.0);
    let (mut w, mut h) = (m["width"].as_f64()? / scale, m["height"].as_f64()? / scale);
    if m["transform"].as_i64().unwrap_or(0) % 2 != 0 {
        std::mem::swap(&mut w, &mut h);
    }
    if w <= 0.0 || h <= 0.0 {
        return None;
    }
    let (x, y) = (win["at"][0].as_f64()? - m["x"].as_f64()?, win["at"][1].as_f64()? - m["y"].as_f64()?);
    Some((x / w, y / h, win["size"][0].as_f64()? / w, win["size"][1].as_f64()? / h))
}

// ── The pointer ──────────────────────────────────────────────────────────

#[derive(Default)]
struct Outputs(Vec<(wl_output::WlOutput, String)>);

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Outputs {
    fn event(_: &mut Self, _: &wl_registry::WlRegistry, _: wl_registry::Event, _: &GlobalListContents, _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<wl_output::WlOutput, ()> for Outputs {
    fn event(st: &mut Self, out: &wl_output::WlOutput, ev: wl_output::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
        if let wl_output::Event::Name { name } = ev {
            st.0.push((out.clone(), name));
        }
    }
}
impl Dispatch<ZwlrVirtualPointerManagerV1, ()> for Outputs {
    fn event(_: &mut Self, _: &ZwlrVirtualPointerManagerV1, _: <ZwlrVirtualPointerManagerV1 as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}
impl Dispatch<ZwlrVirtualPointerV1, ()> for Outputs {
    fn event(_: &mut Self, _: &ZwlrVirtualPointerV1, _: <ZwlrVirtualPointerV1 as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
}

pub(super) struct Pointer {
    conn: Connection,
    _queue: EventQueue<Outputs>,
    ptr: ZwlrVirtualPointerV1,
    start: Instant,
    pub(super) output: String,
}

impl Pointer {
    pub(super) fn new(output: &str) -> Result<Pointer, Box<dyn std::error::Error>> {
        let conn = Connection::connect_to_env()?;
        let (globals, mut queue) = registry_queue_init::<Outputs>(&conn)?;
        let qh = queue.handle();
        let manager: ZwlrVirtualPointerManagerV1 = globals.bind(&qh, 2..=2, ())?;
        for g in globals.contents().clone_list() {
            // The name came in version 4.
            if g.interface == wl_output::WlOutput::interface().name && g.version >= 4 {
                globals.registry().bind::<wl_output::WlOutput, _, _>(g.name, 4, &qh, ());
            }
        }
        let mut st = Outputs::default();
        queue.roundtrip(&mut st)?;
        let out = st.0.iter().find(|(_, name)| name == output).map(|(o, _)| o.clone()).ok_or("no such output")?;
        let ptr = manager.create_virtual_pointer_with_output(None, Some(&out), &qh, ());
        queue.roundtrip(&mut st)?;
        Ok(Pointer { conn, _queue: queue, ptr, start: Instant::now(), output: output.to_string() })
    }

    pub(super) fn to(&self, x: f64, y: f64) {
        const SPAN: u32 = 65535;
        let unit = |v: f64| (v.clamp(0.0, 1.0) * SPAN as f64) as u32;
        self.ptr.motion_absolute(self.start.elapsed().as_millis() as u32, unit(x), unit(y), SPAN, SPAN);
        self.ptr.frame();
        let _ = self.conn.flush();
    }
}

impl Drop for Pointer {
    fn drop(&mut self) {
        self.ptr.destroy();
        let _ = self.conn.flush();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const WIN: Rect = (0.1, 0.1, 0.4, 0.8);
    const ASK: Act = Act::To(STRIP.0, STRIP.1);

    fn watching(eager: bool) -> Follow {
        let mut f = Follow::default();
        f.set(true, eager, Instant::now());
        f
    }

    #[test]
    fn a_scroll_inside_its_window_is_left_alone() {
        let (mut f, now) = (watching(false), Instant::now());
        for i in 0..50 {
            assert_eq!(f.frame(&[(1, 0.3, 0.2 + i as f64 * 0.01)], now, || Some(WIN)), Act::None);
        }
        // Nor is it followed on the word of a mouse drag at the strip.
        assert_eq!(f.confirm(), Act::None);
    }

    #[test]
    fn leaving_the_window_asks_and_only_a_drag_is_followed() {
        let (mut f, now) = (watching(false), Instant::now());
        f.frame(&[(1, 0.3, 0.3)], now, || Some(WIN));
        assert_eq!(f.frame(&[(1, 0.6, 0.3)], now, || Some(WIN)), ASK);
        assert_eq!(f.frame(&[(1, 0.61, 0.3)], now, || Some(WIN)), Act::None);
        assert_eq!(f.confirm(), Act::To(0.61, 0.3));
        // Back over its own window, with another finger down: still the drag.
        assert_eq!(f.frame(&[(1, 0.3, 0.3), (2, 0.9, 0.9)], now, || None), Act::To(0.3, 0.3));
        assert_eq!(f.frame(&[], now, || None), Act::Done);
        assert_eq!(f.frame(&[], now, || None), Act::None);
        assert_eq!(f.confirm(), Act::None);
    }

    #[test]
    fn it_asks_a_few_times_and_gives_up() {
        let mut f = watching(false);
        let mut now = Instant::now();
        f.frame(&[(1, 0.3, 0.3)], now, || Some(WIN));
        let mut asked = 0;
        for _ in 0..100 {
            now += Duration::from_millis(50);
            if f.frame(&[(1, 0.7, 0.3)], now, || Some(WIN)) == ASK {
                asked += 1;
            }
        }
        assert_eq!(asked, PROBES);
    }

    #[test]
    fn the_side_of_a_window_that_fills_the_output_asks() {
        let (mut f, now) = (watching(false), Instant::now());
        f.frame(&[(1, 0.5, 0.5)], now, || Some((0.0, 0.0, 1.0, 1.0)));
        assert_eq!(f.frame(&[(1, 0.9, 0.5)], now, || Some((0.0, 0.0, 1.0, 1.0))), Act::None);
        assert_eq!(f.frame(&[(1, 0.95, 0.5)], now, || None), ASK);
    }

    #[test]
    fn opening_the_assist_asks_for_a_finger_that_rests() {
        let (mut f, now) = (watching(false), Instant::now());
        f.frame(&[(1, 0.3, 0.3)], now, || Some(WIN));
        f.frame(&[(1, 0.4, 0.3)], now, || Some(WIN));
        assert_eq!(f.set(true, true, now), ASK);
        assert_eq!(f.confirm(), Act::To(0.4, 0.3));
    }

    #[test]
    fn two_fingers_and_a_session_not_watched_never_ask() {
        let now = Instant::now();
        let mut f = watching(true);
        f.frame(&[(1, 0.3, 0.3), (2, 0.4, 0.3)], now, || None);
        assert_eq!(f.frame(&[(1, 0.6, 0.3), (2, 0.7, 0.3)], now, || None), Act::None);
        // The one left behind by a scroll is not a new touch.
        assert_eq!(f.frame(&[(1, 0.9, 0.3)], now, || None), Act::None);
        let mut f = Follow::default();
        f.frame(&[(1, 0.3, 0.3)], now, || None);
        assert_eq!(f.frame(&[(1, 0.9, 0.3)], now, || None), Act::None);
    }

    /// Against the running Hyprland; moves nothing. `cargo test -- --ignored live`
    #[test]
    #[ignore]
    fn live_pointer_opens_on_the_focused_output() {
        let monitors = ask("j/monitors").expect("hyprland");
        let m = monitors.as_array().unwrap().iter().find(|m| m["focused"] == true).expect("a focused output");
        let name = m["name"].as_str().unwrap();
        assert!(Pointer::new(name).is_ok());
        assert!(Pointer::new("no-such-output").is_err());
        println!("{name}: {:?}", focused_window(name));
    }

    #[test]
    fn the_window_is_measured_in_its_output() {
        let monitors = json!([{"name": "DP-1", "x": 1000, "y": 0, "width": 1200, "height": 2000, "scale": 2.0, "transform": 1}]);
        let win = json!({"at": [1500, 60], "size": [250, 300]});
        assert_eq!(rect_on(&win, &monitors, "DP-1"), Some((0.5, 0.1, 0.25, 0.5)));
        assert_eq!(rect_on(&json!({}), &monitors, "DP-1"), None);
        assert_eq!(rect_on(&win, &monitors, "DP-2"), None);
    }
}
