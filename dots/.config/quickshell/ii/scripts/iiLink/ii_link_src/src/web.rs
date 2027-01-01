//! Web access (`/web/v1`): the HTTP/1.1 + WebSocket listener for the iOS PWA.
//!
//! Either TLS is Tailscale Serve's, in front of plain HTTP on `127.0.0.1:<port>`, or it is
//! this PC's own (webtls.rs), on the home network at `<name>.local`. Web devices live apart from phones (`webpeers.json`, `web_conns`, `web:` ids) and every inbound WS frame
//! passes [`allowed`] before reaching the shell.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::net::{Ipv4Addr, TcpListener as StdTcpListener};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

use futures_util::{SinkExt, StreamExt};
use ring::rand::{SecureRandom, SystemRandom};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;
use tokio::time::timeout;
use tokio_tungstenite::tungstenite::handshake::derive_accept_key;
use tokio_tungstenite::tungstenite::protocol::frame::coding::CloseCode;
use tokio_tungstenite::tungstenite::protocol::{CloseFrame, Role, WebSocketConfig};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::WebSocketStream;

use crate::websetup::{self, StrangerSlot, Strangers};
use crate::webtls::{self, Identity};
use crate::{emit, now_ms, random_hex, run_session, same, sha256_hex, write_private, Conn, MediaStream, SessionKind, State, PAIR_WINDOW};

const MAX_HEADER_BYTES: usize = 16 * 1024;
const MAX_BODY_BYTES: usize = 4 * 1024;
const REQ_TIMEOUT: Duration = Duration::from_secs(10);
const WRITE_TIMEOUT: Duration = Duration::from_secs(10);
pub(crate) const STATIC_WRITE_TIMEOUT: Duration = Duration::from_secs(60);
const LOCAL_PAIR_WINDOW: Duration = Duration::from_secs(900);
const PAIR_POLL_TIMEOUT: Duration = Duration::from_secs(25);
const PAIR_DELIVERY_TIMEOUT: Duration = Duration::from_secs(60);
const MAX_WEB_CONNECTIONS: usize = 32;
const MAX_PENDING_PAIR: usize = 4;
const WEB_COOKIE_MAX_AGE: u64 = 34_560_000;

const CSP: &str = "default-src 'self'; img-src 'self' blob: data:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; connect-src 'self'; worker-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'";
pub(crate) const CACHE_NO_STORE: &str = "no-store";
const CACHE_IMMUTABLE: &str = "public, max-age=31536000, immutable";

#[derive(Serialize, Deserialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct WebPeer {
    pub id: String,
    pub name: String,
    pub model: String,
    pub token_hash: String,
    pub paired_at: u64,
    pub last_seen: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum PairOutcome {
    Pending,
    Approved,
    Refused,
    Expired,
}

struct PendingRequest {
    id: String,
    name: String,
    model: String,
    code: String,
    secret_hash: String,
    outcome_tx: watch::Sender<PairOutcome>,
    outcome_rx: watch::Receiver<PairOutcome>,
}

#[derive(Clone)]
enum ResolvedState {
    Approved { peer_id: String, cookie_val: String },
    Refused,
    Expired,
}

struct ResolvedRequest {
    secret_hash: String,
    state: ResolvedState,
    at: Instant,
}

struct WebPairing {
    serial: u64,
    expires_ms: u64,
    pending: Vec<PendingRequest>,
    /// How far the device got, for the PC's screen to show the step it is on.
    step: Option<Step>,
}

/// What a device being paired has done so far.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) enum Step {
    /// The certificate guide is open on it.
    Opened,
    /// It downloaded the certificate.
    Profile,
    /// It loads the app's address, so the certificate and the network are right.
    Trusted,
}

/// Tells the shell when the device gets further; going back to an earlier page says nothing.
pub(crate) fn note_step(state: &State, step: Step) {
    let mut s = state.lock().unwrap();
    let Some(p) = s.web.pairing.as_mut() else { return };
    if p.step >= Some(step) {
        return;
    }
    p.step = Some(step);
    let name = match step {
        Step::Opened => "opened",
        Step::Profile => "profile",
        Step::Trusted => "trusted",
    };
    emit(json!({"ev": "webStep", "step": name}));
}

/// HTTPS with this PC's own certificate (webtls.rs, mdns.rs, websetup.rs).
struct Local {
    name: String,
    setup_port: u16,
    tls: Arc<Identity>,
    setup_task: Option<JoinHandle<()>>,
    /// The last window's page, until its port is free.
    setup_closing: Option<JoinHandle<()>>,
    mdns_stop: watch::Sender<bool>,
}

impl Drop for Local {
    fn drop(&mut self) {
        if let Some(task) = self.setup_task.take() {
            task.abort();
        }
        let _ = self.mdns_stop.send(true);
    }
}

#[derive(Default)]
pub struct WebState {
    /// Bound port while the listener is up.
    port: Option<u16>,
    pub(crate) dir: PathBuf,
    origins: Vec<String>,
    accept_task: Option<JoinHandle<()>>,
    /// A listener on its way out: the port is free once it ends.
    closing: Option<JoinHandle<()>>,
    /// Set while this PC serves its own HTTPS, None behind Tailscale Serve.
    local: Option<Local>,
    pub(crate) strangers: Strangers,
    pairing: Option<WebPairing>,
    pair_serial: u64,
    resolved: HashMap<String, ResolvedRequest>,
}

// ── Storage ──────────────────────────────────────────────────────────────

pub fn load(dir: &Path) -> Vec<WebPeer> {
    fs::read(dir.join("webpeers.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
}

pub fn save(dir: &Path, peers: &[WebPeer]) {
    if let Ok(data) = serde_json::to_vec_pretty(peers) {
        if let Err(e) = write_private(&dir.join("webpeers.json"), &data) {
            emit(json!({"ev": "error", "msg": format!("saving webpeers: {e}")}));
        }
    }
}

pub fn peers_event(peers: &[WebPeer]) -> Value {
    let list: Vec<Value> = peers
        .iter()
        .map(|p| json!({"id": format!("web:{}", p.id), "name": p.name, "model": p.model, "pairedAt": p.paired_at, "lastSeen": p.last_seen}))
        .collect();
    json!({"ev": "webPeers", "list": list})
}

fn close_frame(code: u16, reason: &'static str) -> Message {
    Message::Close(Some(CloseFrame { code: CloseCode::from(code), reason: reason.into() }))
}

// ── Allowlist ────────────────────────────────────────────────────────────

const ALLOWED_CMDS: &[&str] = &[
    "lock",
    "lockAod",
    "oledSaver",
    "mediaMode",
    "scratchpad",
    "workspace",
    "mode",
    "preset",
    "volume",
    "mute",
    "default",
    "eePreset",
    "eeBypass",
    "brightness",
    "night",
    "nightTemp",
    "power",
    "unlock",
    "pcMedia",
    "pcLyrics",
    "pcQueue",
    "deck",
    "focus",
    "live",
    "voice",
    "clip",
    "clipPull",
    "clipCopyPc",
    "share",
];

const ALLOWED_SUBS: &[&str] = &["perf", "display", "focus", "voice", "clipHistory"];
const ALLOWED_GETS: &[&str] = &["apps", "appIcons", "timers", "clipHistory", "clipThumbs"];
const ALLOWED_FILES: &[&str] = &["share", "clip", "wallpaper"];

/// Pure inbound filter for web devices (contract: `/web/v1/events`).
pub fn allowed(m: &Value) -> bool {
    if !m.is_object() {
        return false;
    }
    match m["t"].as_str().unwrap_or("") {
        "cmd" => m["a"].as_str().is_some_and(|a| ALLOWED_CMDS.contains(&a)),
        "ping" | "icons" | "pad" | "kbd" | "present" | "draw" | "screen" | "camera" | "mic" | "caps" => true,
        "sub" | "unsub" => m["what"].as_str().is_some_and(|w| ALLOWED_SUBS.contains(&w)),
        "get" => m["what"].as_str().is_some_and(|w| ALLOWED_GETS.contains(&w)),
        "file" => m["purpose"].as_str().is_some_and(|p| ALLOWED_FILES.contains(&p)),
        _ => false,
    }
}

// ── Shell ops ────────────────────────────────────────────────────────────

pub fn op(state: &State, op: &Value) {
    match op["a"].as_str().unwrap_or("") {
        "start" => {
            let port = op["port"].as_u64().and_then(|p| u16::try_from(p).ok()).unwrap_or(47211);
            let dir = PathBuf::from(op["dir"].as_str().unwrap_or(""));
            if op["mode"].as_str() == Some("local") {
                let setup_port = op["setupPort"].as_u64().and_then(|p| u16::try_from(p).ok()).unwrap_or(47212);
                start(state, port, dir, Start::Local { name: op["name"].as_str().unwrap_or("").to_string(), setup_port });
                return;
            }
            let origins: Vec<String> = op["origins"]
                .as_array()
                .map(|a| a.iter().filter_map(|v| v.as_str().map(str::to_owned)).collect())
                .unwrap_or_default();
            start(state, port, dir, Start::Proxied { origins });
        }
        "certReset" => cert_reset(state, op["name"].as_str().unwrap_or("")),
        "stop" => stop_listener(state),
        "pair" => start_pairing(state),
        "pairCancel" => {
            let mut s = state.lock().unwrap();
            end_pairing_locked(&mut s.web, "cancel");
        }
        "approve" => approve_request(state, op["req"].as_str().unwrap_or("")),
        "refuse" => refuse_request(state, op["req"].as_str().unwrap_or("")),
        "revoke" => revoke_peer(state, op["id"].as_str().unwrap_or("")),
        _ => {}
    }
}

enum Start {
    /// Plain HTTP on the loopback; Tailscale Serve does the HTTPS.
    Proxied { origins: Vec<String> },
    Local { name: String, setup_port: u16 },
}

fn start_error(code: &str, msg: String) {
    emit(json!({"ev": "web", "state": "error", "code": code, "msg": msg}));
}

fn up_event(web: &WebState) -> Value {
    let mut ev = json!({"ev": "web", "state": "up", "port": web.port});
    if let Some(l) = &web.local {
        ev["mode"] = json!("local");
        ev["origin"] = json!(web.origins.first());
        ev["fingerprint"] = json!(l.tls.fingerprint);
        ev["certExpires"] = json!(l.tls.expires_ms);
    }
    ev
}

fn start(state: &State, port: u16, dir: PathBuf, how: Start) {
    let same = {
        let mut s = state.lock().unwrap();
        let web = &mut s.web;
        let same = web.port.is_some_and(|bound| port != 0 && bound == port)
            && match (&how, &web.local) {
                (Start::Proxied { .. }, None) => true,
                (Start::Local { name, setup_port }, Some(l)) => l.name == *name && l.setup_port == *setup_port,
                _ => false,
            };
        if same {
            web.dir = dir.clone();
            if let Start::Proxied { origins } = &how {
                web.origins = origins.clone();
            }
            emit(up_event(web));
        }
        same
    };
    if same {
        return;
    }
    if state.lock().unwrap().web.port.is_some() {
        stop_listener(state);
    }
    let closing = state.lock().unwrap().web.closing.take().filter(|t| !t.is_finished());
    if let Some(old) = &closing {
        // It may be a start still waiting its turn, now out of date.
        old.abort();
    }
    match closing {
        None => listen(state, port, dir, how),
        // The old listener still holds the port until its task is dropped.
        Some(old) => {
            let state = state.clone();
            let task = tokio::spawn({
                let state = state.clone();
                async move {
                    let _ = old.await;
                    state.lock().unwrap().web.closing = None;
                    listen(&state, port, dir, how);
                }
            });
            // A stop or another start in the meantime takes this one's place.
            state.lock().unwrap().web.closing = Some(task);
        }
    }
}

fn bind(ip: Ipv4Addr, port: u16) -> std::io::Result<(TcpListener, u16)> {
    let l = StdTcpListener::bind((ip, port))?;
    l.set_nonblocking(true)?;
    let port = l.local_addr()?.port();
    Ok((TcpListener::from_std(l)?, port))
}

fn listen(state: &State, port: u16, dir: PathBuf, how: Start) {
    let (origins, local) = match how {
        Start::Proxied { origins } => (origins, None),
        Start::Local { name, setup_port } => {
            if !webtls::valid_name(&name) {
                return start_error("badName", format!("not a usable name: {name:?}"));
            }
            let state_dir = state.lock().unwrap().dir.clone();
            let tls = match webtls::load(&state_dir, &name) {
                Ok(t) => Arc::new(t),
                Err(webtls::Fail::Broken(e)) => return start_error("certBroken", e),
                Err(webtls::Fail::Io(e)) => return start_error("cert", e),
            };
            (vec![], Some((name, setup_port, tls)))
        }
    };
    let ip = if local.is_some() { Ipv4Addr::UNSPECIFIED } else { Ipv4Addr::LOCALHOST };
    let (listener, bound) = match bind(ip, port) {
        Ok(b) => b,
        Err(e) => return start_error("port", format!("bind {ip}:{port}: {e}")),
    };

    let mut s = state.lock().unwrap();
    s.web.port = Some(bound);
    s.web.dir = dir;
    s.web.origins = origins;
    s.web.accept_task = Some(tokio::spawn(accept_loop(listener, state.clone())));
    if let Some((name, setup_port, tls)) = local {
        s.web.origins = vec![format!("https://{}:{bound}", webtls::host(&name))];
        let (mdns_stop, stopped) = watch::channel(false);
        // The addresses in the QR code follow the network too.
        let on_change = {
            let state = state.clone();
            move || {
                let s = state.lock().unwrap();
                if let Some(l) = s.web.local.as_ref().filter(|l| l.setup_task.is_some()) {
                    emit(json!({"ev": "webSetup", "urls": websetup::urls(l.setup_port)}));
                }
            }
        };
        tokio::spawn(crate::mdns::run(name.clone(), stopped, on_change));
        s.web.local = Some(Local { name, setup_port, tls, setup_task: None, setup_closing: None, mdns_stop });
    }
    emit(up_event(&s.web));
}

/// A new authority under the same name, for a set that broke or leaked.
fn cert_reset(state: &State, name: &str) {
    let (state_dir, running) = {
        let s = state.lock().unwrap();
        let running = s.web.local.as_ref().filter(|l| l.name == name).map(|l| (s.web.port.unwrap_or(47211), s.web.dir.clone(), l.setup_port));
        (s.dir.clone(), running)
    };
    if let Err(e) = webtls::reset(&state_dir, name) {
        return start_error("cert", e);
    }
    if let Some((port, dir, setup_port)) = running {
        stop_listener(state);
        start(state, port, dir, Start::Local { name: name.to_string(), setup_port });
    }
}

/// The server's certificate for one connection, renewed when it is near its end: checked
/// here because the helper may stay up for longer than the certificate lasts.
fn current_tls(state: &State) -> Option<Arc<rustls::ServerConfig>> {
    let mut s = state.lock().unwrap();
    let dir = s.dir.clone();
    let local = s.web.local.as_mut()?;
    if local.tls.due(now_ms()) {
        if let Ok(fresh) = webtls::load(&dir, &local.name) {
            local.tls = Arc::new(fresh);
        }
    }
    Some(local.tls.config.clone())
}

fn stop_listener(state: &State) {
    let mut s = state.lock().unwrap();
    if let Some(task) = s.web.closing.take() {
        task.abort();
        s.web.closing = Some(task);
    }
    if let Some(task) = s.web.accept_task.take() {
        task.abort();
        s.web.closing = Some(task);
    }
    s.web.port = None;
    end_pairing_locked(&mut s.web, "cancel");
    s.web.local = None;
    crate::screen::stop_if(&mut s, |d| d.starts_with("web:"));
    crate::camera::stop_if(&mut s, |d| d.starts_with("web:"));
    crate::mic::stop_if(&mut s, |d| d.starts_with("web:"));
    let conns: Vec<(String, Conn)> = s.web_conns.drain().collect();
    for (dev, conn) in conns {
        let _ = s.input_tx.send(crate::input::Cmd::Stop { dev: dev.clone() });
        let _ = conn.tx.send(close_frame(1001, "stopping"));
        emit(json!({"ev": "webDisconnected", "dev": dev}));
    }
    emit(json!({"ev": "web", "state": "down"}));
}

fn prune_resolved(web: &mut WebState) {
    let now = Instant::now();
    web.resolved.retain(|_, r| match r.state {
        // Approved entries are cleaned up by their own 60 s revocation timer.
        ResolvedState::Approved { .. } => true,
        ResolvedState::Refused | ResolvedState::Expired => now.duration_since(r.at) < PAIR_DELIVERY_TIMEOUT,
    });
}

fn end_pairing_locked(web: &mut WebState, reason: &str) {
    let Some(mut pairing) = web.pairing.take() else { return };
    if let Some((l, task)) = web.local.as_mut().and_then(|l| l.setup_task.take().map(|t| (l, t))) {
        task.abort();
        l.setup_closing = Some(task);
        emit(json!({"ev": "webSetup", "urls": []}));
    }
    let now = Instant::now();
    for req in pairing.pending.drain(..) {
        let _ = req.outcome_tx.send(PairOutcome::Expired);
        web.resolved.insert(
            req.id.clone(),
            ResolvedRequest { secret_hash: req.secret_hash, state: ResolvedState::Expired, at: now },
        );
        emit(json!({"ev": "webRequestGone", "req": req.id}));
    }
    emit(json!({"ev": "webPairingEnd", "reason": reason}));
}

/// The certificate page, up with the pairing window. Without it a device that already has
/// the certificate can still pair.
fn open_setup(state: &State, web: &mut WebState, expires_ms: u64) {
    let origin = web.origins.first().cloned().unwrap_or_default();
    let Some(l) = web.local.as_mut() else { return };
    let info = websetup::Info {
        name: l.name.clone(),
        origin,
        root: l.tls.root.clone(),
        fingerprint: l.tls.fingerprint.clone(),
        expires_ms,
    };
    let (port, before, state) = (l.setup_port, l.setup_closing.take(), state.clone());
    l.setup_task = Some(tokio::spawn(async move {
        if let Some(task) = before {
            let _ = task.await;
        }
        match bind(Ipv4Addr::UNSPECIFIED, port) {
            Ok((listener, port)) => {
                emit(json!({"ev": "webSetup", "urls": websetup::urls(port)}));
                websetup::accept_loop(listener, info, state).await;
            }
            Err(e) => emit(json!({"ev": "webSetup", "urls": [], "err": format!("bind port {port}: {e}")})),
        }
    }));
}

fn start_pairing(state: &State) {
    let (serial, window) = {
        let mut s = state.lock().unwrap();
        prune_resolved(&mut s.web);
        end_pairing_locked(&mut s.web, "cancel");
        s.web.pair_serial += 1;
        let serial = s.web.pair_serial;
        // Installing a profile takes a while the first time.
        let window = if s.web.local.is_some() { LOCAL_PAIR_WINDOW } else { PAIR_WINDOW };
        let expires_ms = now_ms() + window.as_millis() as u64;
        s.web.pairing = Some(WebPairing { serial, expires_ms, pending: Vec::new(), step: None });
        emit(json!({"ev": "webPairing", "expires": expires_ms}));
        open_setup(state, &mut s.web, expires_ms);
        (serial, window)
    };

    let state = state.clone();
    tokio::spawn(async move {
        tokio::time::sleep(window).await;
        let mut s = state.lock().unwrap();
        if s.web.pairing.as_ref().is_some_and(|p| p.serial == serial) {
            end_pairing_locked(&mut s.web, "timeout");
        }
    });
}

fn approve_request(state: &State, req_id: &str) {
    let (req_key, peer_id) = {
        let mut s = state.lock().unwrap();
        let Some(pairing) = s.web.pairing.as_mut() else { return };
        let Some(pos) = pairing.pending.iter().position(|r| r.id == req_id) else { return };
        let req = pairing.pending.remove(pos);

        let peer_id = random_hex(6);
        let token = random_hex(32);
        let now = now_ms();
        s.web_peers.push(WebPeer {
            id: peer_id.clone(),
            name: req.name,
            model: req.model,
            token_hash: sha256_hex(token.as_bytes()),
            paired_at: now,
            last_seen: now,
        });
        let dir = s.dir.clone();
        let peers = s.web_peers.clone();
        save(&dir, &peers);
        // Emit webPeers before webPairingEnd so the shell never sees neither.
        emit(peers_event(&peers));

        let cookie_val = format!("{peer_id}.{token}");
        s.web.resolved.insert(
            req.id.clone(),
            ResolvedRequest {
                secret_hash: req.secret_hash,
                state: ResolvedState::Approved { peer_id: peer_id.clone(), cookie_val },
                at: Instant::now(),
            },
        );
        let _ = req.outcome_tx.send(PairOutcome::Approved);
        end_pairing_locked(&mut s.web, "paired");
        (req.id, peer_id)
    };

    // Revoke the new peer if the browser never uses its session cookie within the window.
    let state = state.clone();
    tokio::spawn(async move {
        tokio::time::sleep(PAIR_DELIVERY_TIMEOUT).await;
        let mut s = state.lock().unwrap();
        if s.web.resolved.remove(&req_key).is_some() {
            let before = s.web_peers.len();
            s.web_peers.retain(|p| p.id != peer_id);
            if s.web_peers.len() != before {
                let dir = s.dir.clone();
                let peers = s.web_peers.clone();
                save(&dir, &peers);
                emit(peers_event(&peers));
            }
        }
    });
}

fn refuse_request(state: &State, req_id: &str) {
    let mut s = state.lock().unwrap();
    let Some(pairing) = s.web.pairing.as_mut() else { return };
    let Some(pos) = pairing.pending.iter().position(|r| r.id == req_id) else { return };
    let req = pairing.pending.remove(pos);
    s.web.resolved.insert(
        req.id.clone(),
        ResolvedRequest { secret_hash: req.secret_hash, state: ResolvedState::Refused, at: Instant::now() },
    );
    let _ = req.outcome_tx.send(PairOutcome::Refused);
    emit(json!({"ev": "webRequestGone", "req": req.id}));
}

fn revoke_peer(state: &State, id: &str) {
    let raw = id.strip_prefix("web:").unwrap_or(id);
    let dev = format!("web:{raw}");
    let mut s = state.lock().unwrap();
    let before = s.web_peers.len();
    s.web_peers.retain(|p| p.id != raw);
    s.web.resolved.retain(|_, r| !matches!(&r.state, ResolvedState::Approved { peer_id, .. } if peer_id.as_str() == raw));
    if s.web_peers.len() != before {
        let dir = s.dir.clone();
        let peers = s.web_peers.clone();
        save(&dir, &peers);
    }
    crate::screen::stop_if(&mut s, |d| d == dev);
    crate::camera::stop_if(&mut s, |d| d == dev);
    crate::mic::stop_if(&mut s, |d| d == dev);
    if let Some(conn) = s.web_conns.remove(&dev) {
        let _ = s.input_tx.send(crate::input::Cmd::Stop { dev: dev.clone() });
        let _ = conn.tx.send(close_frame(4003, "revoked"));
        emit(json!({"ev": "webDisconnected", "dev": dev}));
    }
    if s.web_peers.len() != before {
        emit(peers_event(&s.web_peers));
    }
}

// ── Accept loop & HTTP/1.1 ───────────────────────────────────────────────

async fn accept_loop(listener: TcpListener, state: State) {
    loop {
        let Ok((stream, addr)) = listener.accept().await else {
            // Out of descriptors, mostly: trying again at once would only spin.
            tokio::time::sleep(Duration::from_millis(100)).await;
            continue;
        };
        let _ = stream.set_nodelay(true);
        if let Some(config) = current_tls(&state) {
            let Some(slot) = StrangerSlot::take(&state, addr.ip()) else { continue };
            let state = state.clone();
            tokio::spawn(async move {
                if let Some(stream) = websetup::tls(stream, config).await {
                    handle_conn(stream, state, Some(slot)).await;
                }
            });
            continue;
        }
        {
            let mut s = state.lock().unwrap();
            if s.web_open_sockets >= MAX_WEB_CONNECTIONS {
                continue;
            }
            s.web_open_sockets += 1;
        }
        let state = state.clone();
        tokio::spawn(async move {
            handle_conn(MediaStream::Plain(stream), state.clone(), None).await;
            state.lock().unwrap().web_open_sockets -= 1;
        });
    }
}

pub(crate) struct HttpRequest {
    pub(crate) method: String,
    pub(crate) target: String,
    headers: Vec<(String, String)>,
    body: Vec<u8>,
}

impl HttpRequest {
    pub(crate) fn header(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(k, _)| k == name).map(|(_, v)| v.as_str())
    }

    fn cookie(&self, name: &str) -> Option<String> {
        for (k, v) in &self.headers {
            if k == "cookie" {
                if let Some(val) = parse_cookie(v, name) {
                    return Some(val);
                }
            }
        }
        None
    }

    fn connection_has_upgrade(&self) -> bool {
        self.headers.iter().filter(|(k, _)| k == "connection").any(|(_, v)| {
            v.split(',').any(|tok| tok.trim().eq_ignore_ascii_case("upgrade"))
        })
    }
}

pub(crate) enum ReadErr {
    Closed,
    BadRequest,
    HeadersTooLarge,
    BodyTooLarge,
    Timeout,
}

pub(crate) async fn read_request(stream: &mut MediaStream) -> Result<(HttpRequest, Vec<u8>), ReadErr> {
    match timeout(REQ_TIMEOUT, read_request_inner(stream)).await {
        Ok(res) => res,
        Err(_) => Err(ReadErr::Timeout),
    }
}

async fn read_request_inner(stream: &mut MediaStream) -> Result<(HttpRequest, Vec<u8>), ReadErr> {
    let mut buf = Vec::with_capacity(2048);
    let mut tmp = [0u8; 2048];
    let header_end = loop {
        if let Some(pos) = find_header_end(&buf) {
            break pos;
        }
        if buf.len() >= MAX_HEADER_BYTES {
            return Err(ReadErr::HeadersTooLarge);
        }
        let n = stream.read(&mut tmp).await.map_err(|_| ReadErr::Closed)?;
        if n == 0 {
            return Err(ReadErr::Closed);
        }
        buf.extend_from_slice(&tmp[..n]);
        if let Some(pos) = find_header_end(&buf) {
            if pos + 4 > MAX_HEADER_BYTES {
                return Err(ReadErr::HeadersTooLarge);
            }
            break pos;
        }
        if buf.len() > MAX_HEADER_BYTES {
            return Err(ReadErr::HeadersTooLarge);
        }
    };

    let head = std::str::from_utf8(&buf[..header_end]).map_err(|_| ReadErr::BadRequest)?;
    let mut lines = head.split("\r\n");
    let req_line = lines.next().ok_or(ReadErr::BadRequest)?;
    let mut parts = req_line.split(' ');
    let method = parts.next().filter(|s| !s.is_empty()).ok_or(ReadErr::BadRequest)?.to_string();
    let target = parts.next().filter(|s| !s.is_empty()).ok_or(ReadErr::BadRequest)?.to_string();
    let version = parts.next().ok_or(ReadErr::BadRequest)?;
    if parts.next().is_some() || !version.starts_with("HTTP/1.") {
        return Err(ReadErr::BadRequest);
    }

    let mut headers = Vec::new();
    let mut content_length: Option<usize> = None;
    for line in lines {
        let (k, v) = line.split_once(':').ok_or(ReadErr::BadRequest)?;
        let name = k.trim().to_ascii_lowercase();
        if name.is_empty() || name.bytes().any(|b| b <= b' ' || b > 126) {
            return Err(ReadErr::BadRequest);
        }
        let val = v.trim_matches(|c| c == ' ' || c == '\t').to_string();
        if name == "transfer-encoding" {
            return Err(ReadErr::BadRequest);
        }
        if name == "content-length" {
            if content_length.is_some() {
                return Err(ReadErr::BadRequest);
            }
            let len: usize = val.parse().map_err(|_| ReadErr::BadRequest)?;
            if len > MAX_BODY_BYTES {
                return Err(ReadErr::BodyTooLarge);
            }
            content_length = Some(len);
        }
        headers.push((name, val));
    }

    let mut rest = buf[header_end + 4..].to_vec();
    let need = content_length.unwrap_or(0);
    while rest.len() < need {
        let to_read = (need - rest.len()).min(tmp.len());
        let n = stream.read(&mut tmp[..to_read]).await.map_err(|_| ReadErr::Closed)?;
        if n == 0 {
            return Err(ReadErr::Closed);
        }
        rest.extend_from_slice(&tmp[..n]);
    }
    let leftover = if need > 0 { rest.split_off(need) } else { std::mem::take(&mut rest) };
    let body = if need > 0 { rest } else { Vec::new() };

    Ok((HttpRequest { method, target, headers, body }, leftover))
}

fn find_header_end(buf: &[u8]) -> Option<usize> {
    buf.windows(4).position(|w| w == b"\r\n\r\n")
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn write_response(
    stream: &mut MediaStream,
    status: u16,
    reason: &str,
    content_type: Option<&str>,
    cache_control: &str,
    csp: &str,
    extra_headers: &[(&str, String)],
    body: &[u8],
    send_body: bool,
    write_timeout: Duration,
) {
    let mut head = format!(
        "HTTP/1.1 {status} {reason}\r\nConnection: close\r\nCache-Control: {cache_control}\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: {csp}\r\n"
    );
    if let Some(ct) = content_type {
        head.push_str(&format!("Content-Type: {ct}\r\n"));
    }
    for (k, v) in extra_headers {
        head.push_str(&format!("{k}: {v}\r\n"));
    }
    if status != 204 {
        head.push_str(&format!("Content-Length: {}\r\n", body.len()));
    }
    head.push_str("\r\n");
    let _ = timeout(write_timeout, async {
        if stream.write_all(head.as_bytes()).await.is_err() {
            return;
        }
        if send_body && !body.is_empty() && stream.write_all(body).await.is_err() {
            return;
        }
        let _ = stream.flush().await;
        // Every response closes: TLS says so, or a browser may take it for a cut one.
        let _ = stream.shutdown().await;
    })
    .await;
}

async fn write_json(stream: &mut MediaStream, status: u16, reason: &str, extra: &[(&str, String)], v: Value) {
    let body = v.to_string();
    write_response(
        stream,
        status,
        reason,
        Some("application/json; charset=utf-8"),
        CACHE_NO_STORE,
        CSP,
        extra,
        body.as_bytes(),
        true,
        WRITE_TIMEOUT,
    )
    .await;
}

async fn write_empty(stream: &mut MediaStream, status: u16, reason: &str, extra: &[(&str, String)]) {
    write_response(stream, status, reason, None, CACHE_NO_STORE, CSP, extra, &[], false, WRITE_TIMEOUT).await;
}

// ── Host, Origin & Cookies ───────────────────────────────────────────────

/// Parses `http(s)://host[:port]` into `(scheme, lower_host, non_default_port)`.
fn parse_origin(raw: &str) -> Option<(String, String, Option<u16>)> {
    let raw = raw.trim().trim_end_matches('/');
    let (scheme, rest) = raw.split_once("://")?;
    let scheme = scheme.to_ascii_lowercase();
    if scheme != "http" && scheme != "https" {
        return None;
    }
    if rest.is_empty() || rest.bytes().any(|b| matches!(b, b'/' | b'?' | b'#' | b'@' | b' ' | b'\t' | b'\r' | b'\n')) {
        return None;
    }
    let (host, port) = parse_authority(rest)?;
    let port = normalize_port(&scheme, port);
    Some((scheme, host, port))
}

pub(crate) fn parse_authority(raw: &str) -> Option<(String, Option<u16>)> {
    let raw = raw.trim();
    if raw.is_empty() || raw.bytes().any(|b| matches!(b, b'/' | b'?' | b'#' | b'@' | b' ' | b'\t' | b'\r' | b'\n')) {
        return None;
    }
    if raw.starts_with('[') {
        let end = raw.find(']')?;
        let host = raw[..=end].to_ascii_lowercase();
        let after = &raw[end + 1..];
        if after.is_empty() {
            return Some((host, None));
        }
        let port_str = after.strip_prefix(':')?;
        let port: u16 = port_str.parse().ok()?;
        return Some((host, Some(port)));
    }
    if let Some((h, p)) = raw.rsplit_once(':') {
        if h.is_empty() || h.contains(':') {
            return None;
        }
        let port: u16 = p.parse().ok()?;
        Some((h.to_ascii_lowercase(), Some(port)))
    } else {
        Some((raw.to_ascii_lowercase(), None))
    }
}

fn normalize_port(scheme: &str, port: Option<u16>) -> Option<u16> {
    match (scheme, port) {
        ("https", Some(443)) | ("http", Some(80)) => None,
        _ => port,
    }
}

fn host_allowed(host_hdr: &str, origins: &[String]) -> bool {
    let Some((req_host, req_port)) = parse_authority(host_hdr) else { return false };
    origins.iter().filter_map(|o| parse_origin(o)).any(|(scheme, orig_host, orig_port)| {
        req_host == orig_host && normalize_port(&scheme, req_port) == orig_port
    })
}

fn origin_allowed(origin_hdr: &str, origins: &[String]) -> bool {
    let Some(req) = parse_origin(origin_hdr) else { return false };
    origins.iter().filter_map(|o| parse_origin(o)).any(|allowed| allowed == req)
}

fn parse_cookie(header: &str, name: &str) -> Option<String> {
    for part in header.split(';') {
        let Some((k, v)) = part.trim().split_once('=') else { continue };
        if k.trim() == name {
            return Some(v.trim().to_string());
        }
    }
    None
}

fn parse_token_cookie(val: &str) -> Option<(&str, &str)> {
    let (id, secret) = val.split_once('.')?;
    if id.is_empty() || id.len() > 32 || !id.bytes().all(|b| b.is_ascii_alphanumeric()) {
        return None;
    }
    if secret.len() != 64 || !secret.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    Some((id, secret))
}

fn cookie_pair_set(val: &str) -> (&'static str, String) {
    ("Set-Cookie", format!("__Host-ii-pair={val}; Secure; HttpOnly; SameSite=Strict; Path=/"))
}

fn cookie_pair_expire_soon(val: &str) -> (&'static str, String) {
    ("Set-Cookie", format!("__Host-ii-pair={val}; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age=120"))
}

fn cookie_pair_clear() -> (&'static str, String) {
    ("Set-Cookie", "__Host-ii-pair=; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age=0".to_string())
}

fn cookie_web_set(val: &str) -> (&'static str, String) {
    ("Set-Cookie", format!("__Host-ii-web={val}; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age={WEB_COOKIE_MAX_AGE}"))
}

fn cookie_web_clear() -> (&'static str, String) {
    ("Set-Cookie", "__Host-ii-web=; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age=0".to_string())
}

struct AuthedPeer {
    id: String,
    name: String,
    model: String,
    token_hash: String,
}

fn authenticate_cookie(state: &State, req: &HttpRequest) -> Option<AuthedPeer> {
    let raw = req.cookie("__Host-ii-web")?;
    let (id, secret) = parse_token_cookie(&raw)?;
    let hash = sha256_hex(secret.as_bytes());
    let mut s = state.lock().unwrap();
    let peer = s.web_peers.iter().find(|p| p.id == id)?;
    if !same(&peer.token_hash, &hash) {
        return None;
    }
    let authed = AuthedPeer {
        id: peer.id.clone(),
        name: peer.name.clone(),
        model: peer.model.clone(),
        token_hash: peer.token_hash.clone(),
    };
    // Session cookie is live: drop cached approval so repeated polls stop issuing it.
    s.web.resolved.retain(|_, r| !matches!(&r.state, ResolvedState::Approved { peer_id, .. } if peer_id.as_str() == authed.id.as_str()));
    Some(authed)
}

// ── Uniform 6-digit pairing code ─────────────────────────────────────────

fn random_code(used: &HashSet<String>) -> String {
    let rng = SystemRandom::new();
    // Largest multiple of 1_000_000 <= u32::MAX so the modulo has no bias.
    const LIMIT: u32 = (u32::MAX / 1_000_000) * 1_000_000;
    loop {
        let mut buf = [0u8; 4];
        rng.fill(&mut buf).expect("system RNG");
        let n = u32::from_be_bytes(buf);
        if n >= LIMIT {
            continue;
        }
        let v = n % 1_000_000;
        let code = format!("{:03} {:03}", v / 1000, v % 1000);
        if !used.contains(&code) {
            return code;
        }
    }
}

// ── Request routing ──────────────────────────────────────────────────────

async fn handle_conn(mut stream: MediaStream, state: State, slot: Option<StrangerSlot>) {
    let (req, leftover) = match read_request(&mut stream).await {
        Ok(r) => r,
        Err(ReadErr::HeadersTooLarge) => {
            write_empty(&mut stream, 431, "Request Header Fields Too Large", &[]).await;
            return;
        }
        Err(ReadErr::BodyTooLarge) => {
            write_empty(&mut stream, 413, "Payload Too Large", &[]).await;
            return;
        }
        Err(ReadErr::BadRequest) => {
            write_empty(&mut stream, 400, "Bad Request", &[]).await;
            return;
        }
        Err(ReadErr::Timeout) => {
            write_empty(&mut stream, 408, "Request Timeout", &[]).await;
            return;
        }
        Err(ReadErr::Closed) => return,
    };

    let (origins, web_dir) = {
        let s = state.lock().unwrap();
        (s.web.origins.clone(), s.web.dir.clone())
    };

    let host = req.header("host").unwrap_or("");
    if !host_allowed(host, &origins) {
        write_empty(&mut stream, 421, "Misdirected Request", &[]).await;
        return;
    }

    let path = req.target.split('?').next().unwrap_or(&req.target);

    let is_ws_route = matches!(path, "/web/v1/events" | "/web/v1/screen" | "/web/v1/camera" | "/web/v1/mic");
    if req.method == "POST" || is_ws_route {
        let origin = req.header("origin").unwrap_or("");
        if !origin_allowed(origin, &origins) {
            write_empty(&mut stream, 403, "Forbidden", &[]).await;
            return;
        }
    }

    match (req.method.as_str(), path) {
        ("POST", "/web/v1/pair") => handle_pair_post(&mut stream, &req, &state).await,
        ("GET", "/web/v1/pair") => handle_pair_poll(&mut stream, &req, &state).await,
        ("GET", "/web/v1/session") => handle_session(&mut stream, &req, &state).await,
        ("POST", "/web/v1/logout") => handle_logout(&mut stream, &req, &state).await,
        ("GET", "/web/v1/events") => handle_events_ws(stream, &req, leftover, state, slot).await,
        ("GET", "/web/v1/screen") => handle_media_ws(stream, &req, leftover, state, slot, MediaKind::Screen).await,
        ("GET", "/web/v1/camera") => handle_media_ws(stream, &req, leftover, state, slot, MediaKind::Camera).await,
        ("GET", "/web/v1/mic") => handle_media_ws(stream, &req, leftover, state, slot, MediaKind::Mic).await,
        (_, p) if p.starts_with("/web/v1/") => {
            write_empty(&mut stream, 404, "Not Found", &[]).await;
        }
        ("GET", "/icons/icon-512.png") if req.target.contains("?t=") => {
            // The guide's own test (setup.js): it only gets here over a connection it trusts.
            note_step(&state, Step::Trusted);
            handle_static(&mut stream, &web_dir, path, true).await
        }
        ("GET" | "HEAD", _) => handle_static(&mut stream, &web_dir, path, req.method == "GET").await,
        _ => write_empty(&mut stream, 405, "Method Not Allowed", &[]).await,
    }
}

async fn handle_pair_post(stream: &mut MediaStream, req: &HttpRequest, state: &State) {
    let body: Value = match serde_json::from_slice::<Value>(&req.body) {
        Ok(v) if v.is_object() => v,
        _ => {
            write_json(stream, 400, "Bad Request", &[], json!({"err": "bad_body"})).await;
            return;
        }
    };
    let name: String = body["name"].as_str().unwrap_or("Web").chars().take(64).collect();
    let name = if name.is_empty() { "Web".to_string() } else { name };
    let model: String = body["model"].as_str().unwrap_or("").chars().take(64).collect();
    let prev_cookie = req.cookie("__Host-ii-pair");

    let result = {
        let mut s = state.lock().unwrap();
        prune_resolved(&mut s.web);
        match s.web.pairing.as_mut() {
            None => Err((409, "Conflict", "not_pairing")),
            Some(pairing) => {
                let out = result_from_pairing(pairing, prev_cookie.as_deref(), name, model);
                if let Ok((ref replaced, ref new_req_ev, ..)) = out {
                    if let Some(old_id) = replaced {
                        emit(json!({"ev": "webRequestGone", "req": old_id}));
                    }
                    emit(new_req_ev.clone());
                }
                out.map(|(_, _, code, expires, cookie_val)| (code, expires, cookie_val))
            }
        }
    };

    match result {
        Ok((code, expires, cookie_val)) => {
            let extra = [cookie_pair_set(&cookie_val)];
            write_json(stream, 200, "OK", &extra, json!({"code": code, "expires": expires})).await;
        }
        Err((status, reason, err)) => {
            write_json(stream, status, reason, &[], json!({"err": err})).await;
        }
    }
}

#[allow(clippy::type_complexity)]
fn result_from_pairing(
    pairing: &mut WebPairing,
    prev_cookie: Option<&str>,
    name: String,
    model: String,
) -> Result<(Option<String>, Value, String, u64, String), (u16, &'static str, &'static str)> {
    let mut replaced_id = None;
    if let Some((old_id, old_secret)) = prev_cookie.and_then(parse_token_cookie) {
        let old_hash = sha256_hex(old_secret.as_bytes());
        if let Some(pos) = pairing.pending.iter().position(|r| r.id == old_id && same(&r.secret_hash, &old_hash)) {
            let old = pairing.pending.remove(pos);
            let _ = old.outcome_tx.send(PairOutcome::Expired);
            replaced_id = Some(old.id);
        }
    }
    if pairing.pending.len() >= MAX_PENDING_PAIR {
        return Err((429, "Too Many Requests", "busy"));
    }
    let used: HashSet<String> = pairing.pending.iter().map(|r| r.code.clone()).collect();
    let code = random_code(&used);
    let req_id = random_hex(6);
    let secret = random_hex(32);
    let secret_hash = sha256_hex(secret.as_bytes());
    let (outcome_tx, outcome_rx) = watch::channel(PairOutcome::Pending);
    let ev = json!({"ev": "webRequest", "req": req_id, "name": name, "model": model, "code": code});
    pairing.pending.push(PendingRequest { id: req_id.clone(), name, model, code: code.clone(), secret_hash, outcome_tx, outcome_rx });
    let cookie_val = format!("{req_id}.{secret}");
    Ok((replaced_id, ev, code, pairing.expires_ms, cookie_val))
}

enum PollLookup {
    Resolved(ResolvedState),
    Pending(watch::Receiver<PairOutcome>),
    Expired,
}

async fn handle_pair_poll(stream: &mut MediaStream, req: &HttpRequest, state: &State) {
    let Some(raw) = req.cookie("__Host-ii-pair") else {
        write_json(stream, 200, "OK", &[cookie_pair_clear()], json!({"state": "expired"})).await;
        return;
    };
    let Some((req_id, secret)) = parse_token_cookie(&raw) else {
        write_json(stream, 200, "OK", &[cookie_pair_clear()], json!({"state": "expired"})).await;
        return;
    };
    let req_id = req_id.to_string();
    let hash = sha256_hex(secret.as_bytes());

    let lookup = {
        let mut s = state.lock().unwrap();
        prune_resolved(&mut s.web);
        if let Some(res) = lookup_resolved(&mut s.web, &req_id, &hash) {
            PollLookup::Resolved(res)
        } else if let Some(pending) = s
            .web
            .pairing
            .as_ref()
            .and_then(|p| p.pending.iter().find(|r| r.id == req_id && same(&r.secret_hash, &hash)))
        {
            PollLookup::Pending(pending.outcome_rx.clone())
        } else {
            PollLookup::Expired
        }
    };

    let mut rx = match lookup {
        PollLookup::Resolved(res) => {
            write_pair_outcome(stream, res, &raw).await;
            return;
        }
        PollLookup::Expired => {
            write_json(stream, 200, "OK", &[cookie_pair_clear()], json!({"state": "expired"})).await;
            return;
        }
        PollLookup::Pending(rx) => rx,
    };

    // Reduce the non-Send watch::Ref to a bool before the next await.
    let timed_out = {
        timeout(PAIR_POLL_TIMEOUT, rx.wait_for(|o| !matches!(o, PairOutcome::Pending)))
            .await
            .is_err()
    };
    if timed_out {
        write_json(stream, 200, "OK", &[], json!({"state": "pending"})).await;
        return;
    }

    let outcome = {
        let mut s = state.lock().unwrap();
        lookup_resolved(&mut s.web, &req_id, &hash).unwrap_or(ResolvedState::Expired)
    };
    write_pair_outcome(stream, outcome, &raw).await;
}

fn lookup_resolved(web: &mut WebState, req_id: &str, secret_hash: &str) -> Option<ResolvedState> {
    let matched = web.resolved.get(req_id).filter(|r| same(&r.secret_hash, secret_hash))?;
    match &matched.state {
        // Keep Approved entries until the session cookie is first used or the 60 s window ends.
        ResolvedState::Approved { .. } => Some(matched.state.clone()),
        ResolvedState::Refused | ResolvedState::Expired => web.resolved.remove(req_id).map(|r| r.state),
    }
}

async fn write_pair_outcome(stream: &mut MediaStream, outcome: ResolvedState, pair_cookie: &str) {
    match outcome {
        ResolvedState::Approved { cookie_val, .. } => {
            // Short Max-Age instead of deleting so a lost response can be polled again.
            let extra = [cookie_web_set(&cookie_val), cookie_pair_expire_soon(pair_cookie)];
            write_json(stream, 200, "OK", &extra, json!({"state": "approved"})).await;
        }
        ResolvedState::Refused => {
            write_json(stream, 200, "OK", &[cookie_pair_clear()], json!({"state": "refused"})).await;
        }
        ResolvedState::Expired => {
            write_json(stream, 200, "OK", &[cookie_pair_clear()], json!({"state": "expired"})).await;
        }
    }
}

async fn handle_session(stream: &mut MediaStream, req: &HttpRequest, state: &State) {
    let Some(peer) = authenticate_cookie(state, req) else {
        // The app starts by asking this, so it is open on a device that has not paired.
        note_step(state, Step::Trusted);
        write_json(stream, 401, "Unauthorized", &[], json!({"err": "no_session"})).await;
        return;
    };
    let host = state.lock().unwrap().name.clone();
    write_json(stream, 200, "OK", &[], json!({"id": format!("web:{}", peer.id), "name": peer.name, "host": host})).await;
}

async fn handle_logout(stream: &mut MediaStream, req: &HttpRequest, state: &State) {
    if let Some(peer) = authenticate_cookie(state, req) {
        revoke_peer(state, &peer.id);
    }
    write_empty(stream, 204, "No Content", &[cookie_web_clear()]).await;
}

/// Registers a freshly upgraded web socket if the peer still exists with the same token hash.
fn register_web_conn(
    state: &State,
    peer: &AuthedPeer,
    tx: mpsc::UnboundedSender<Message>,
) -> Option<u64> {
    let dev = format!("web:{}", peer.id);
    let mut s = state.lock().unwrap();
    let p = s.web_peers.iter_mut().find(|p| p.id == peer.id && same(&p.token_hash, &peer.token_hash))?;
    p.last_seen = now_ms();
    let (dir, peers) = (s.dir.clone(), s.web_peers.clone());
    save(&dir, &peers);
    s.conn_serial += 1;
    let serial = s.conn_serial;
    if let Some(old) = s.web_conns.insert(dev.clone(), Conn { serial, tx }) {
        let _ = old.tx.send(close_frame(4001, "replaced"));
    }
    emit(json!({"ev": "webConnected", "dev": dev, "name": peer.name, "model": peer.model}));
    Some(serial)
}

enum MediaKind {
    Screen,
    Camera,
    Mic,
}

/// Shared WebSocket upgrade for `/web/v1/events` and the media routes (`/screen`, `/camera`, `/mic`).
async fn upgrade_ws(
    mut stream: MediaStream,
    req: &HttpRequest,
    leftover: Vec<u8>,
    state: &State,
) -> Option<(AuthedPeer, crate::MediaWs)> {
    let Some(peer) = authenticate_cookie(state, req) else {
        write_json(&mut stream, 401, "Unauthorized", &[], json!({"err": "no_session"})).await;
        return None;
    };
    let upgrade_ok = req.header("upgrade").is_some_and(|v| v.eq_ignore_ascii_case("websocket"));
    let version_ok = req.header("sec-websocket-version") == Some("13");
    if !upgrade_ok || !version_ok || !req.connection_has_upgrade() {
        write_empty(&mut stream, 400, "Bad Request", &[]).await;
        return None;
    }
    let Some(key) = req.header("sec-websocket-key").filter(|k| !k.is_empty()) else {
        write_empty(&mut stream, 400, "Bad Request", &[]).await;
        return None;
    };
    let accept = derive_accept_key(key.as_bytes());
    let resp = format!(
        "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n"
    );
    let wrote_101 = timeout(WRITE_TIMEOUT, async {
        stream.write_all(resp.as_bytes()).await.is_ok() && stream.flush().await.is_ok()
    })
    .await
    .unwrap_or(false);
    if !wrote_101 {
        return None;
    }

    let config = WebSocketConfig::default().max_message_size(Some(8 << 20)).max_frame_size(Some(4 << 20));
    let ws = WebSocketStream::from_partially_read(stream, leftover, Role::Server, Some(config)).await;
    Some((peer, ws))
}

async fn handle_events_ws(stream: MediaStream, req: &HttpRequest, leftover: Vec<u8>, state: State, slot: Option<StrangerSlot>) {
    let Some((peer, ws)) = upgrade_ws(stream, req, leftover, &state).await else { return };
    // A paired device from here on.
    drop(slot);
    let (mut sink, ws_stream) = ws.split();

    let (tx, rx) = mpsc::unbounded_channel::<Message>();
    let Some(serial) = register_web_conn(&state, &peer, tx.clone()) else {
        let _ = timeout(WRITE_TIMEOUT, async {
            let _ = sink.send(close_frame(4003, "revoked")).await;
            let _ = sink.close().await;
        })
        .await;
        return;
    };

    let dev = format!("web:{}", peer.id);
    run_session(sink, ws_stream, dev, serial, tx, rx, state, SessionKind::Web).await;
}

async fn handle_media_ws(stream: MediaStream, req: &HttpRequest, leftover: Vec<u8>, state: State, slot: Option<StrangerSlot>, kind: MediaKind) {
    let Some((peer, mut ws)) = upgrade_ws(stream, req, leftover, &state).await else { return };
    // A paired device from here on.
    drop(slot);
    // Re-check after writing 101 in case the peer was revoked mid-upgrade.
    let still_valid = {
        let s = state.lock().unwrap();
        s.web_peers.iter().any(|p| p.id == peer.id && same(&p.token_hash, &peer.token_hash))
    };
    if !still_valid {
        let _ = timeout(WRITE_TIMEOUT, async {
            let _ = ws.send(close_frame(4003, "revoked")).await;
            let _ = ws.close(None).await;
        })
        .await;
        return;
    }
    let dev = format!("web:{}", peer.id);
    match kind {
        MediaKind::Screen => crate::screen::serve(ws, state, Some(dev)).await,
        MediaKind::Camera => crate::camera::serve(ws, state, Some(dev)).await,
        MediaKind::Mic => crate::mic::serve(ws, state, Some(dev)).await,
    }
}

// ── Static files ─────────────────────────────────────────────────────────

pub(crate) struct StaticHit {
    pub(crate) path: PathBuf,
    immutable: bool,
}

fn percent_decode(raw: &str) -> Option<String> {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            if i + 2 >= bytes.len() {
                return None;
            }
            let hi = (bytes[i + 1] as char).to_digit(16)?;
            let lo = (bytes[i + 2] as char).to_digit(16)?;
            out.push(((hi << 4) | lo) as u8);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

pub(crate) fn resolve_static_path(dir: &Path, url_path: &str) -> Option<StaticHit> {
    let decoded = percent_decode(url_path)?;
    if !decoded.starts_with('/') || decoded.contains('\0') || decoded.contains('\\') {
        return None;
    }
    let rel = &decoded[1..];
    // Reject double-slash paths (`//etc/passwd`) as absolute-path traversal attempts.
    if rel.starts_with('/') {
        return None;
    }
    let canon_dir = fs::canonicalize(dir).ok()?;
    let mut candidate = canon_dir.clone();
    let mut last_seg = "";
    for seg in rel.split('/') {
        if seg.is_empty() || seg == "." {
            continue;
        }
        if seg == ".." {
            return None;
        }
        candidate.push(seg);
        last_seg = seg;
    }

    if rel.is_empty() || candidate == canon_dir {
        let index = fs::canonicalize(canon_dir.join("index.html")).ok()?;
        if !index.starts_with(&canon_dir) || !index.is_file() {
            return None;
        }
        return Some(StaticHit { path: index, immutable: false });
    }

    // Check symlink target before falling back so symlinks outside dir never fall back to index.html.
    if candidate.symlink_metadata().is_ok() {
        let target = if candidate.is_dir() { candidate.join("index.html") } else { candidate };
        let canon = fs::canonicalize(&target).ok()?;
        if !canon.starts_with(&canon_dir) || !canon.is_file() {
            return None;
        }
        let file_name = canon.file_name().and_then(|n| n.to_str()).unwrap_or("");
        let immutable = decoded.starts_with("/assets/") && file_name != "sw.js" && file_name != "index.html";
        return Some(StaticHit { path: canon, immutable });
    }

    // Unknown path: with an extension -> 404; without -> SPA fallback to index.html.
    if Path::new(last_seg).extension().is_some() {
        return None;
    }
    let index = fs::canonicalize(canon_dir.join("index.html")).ok()?;
    if !index.starts_with(&canon_dir) || !index.is_file() {
        return None;
    }
    Some(StaticHit { path: index, immutable: false })
}

pub(crate) fn content_type(path: &Path) -> &'static str {
    match path.extension().and_then(|e| e.to_str()).map(|e| e.to_ascii_lowercase()).as_deref() {
        Some("html") => "text/html; charset=utf-8",
        Some("js" | "mjs") => "text/javascript; charset=utf-8",
        Some("css") => "text/css; charset=utf-8",
        Some("json" | "map") => "application/json; charset=utf-8",
        Some("webmanifest") => "application/manifest+json; charset=utf-8",
        Some("svg") => "image/svg+xml",
        Some("png") => "image/png",
        Some("ico") => "image/x-icon",
        Some("woff2") => "font/woff2",
        Some("ttf") => "font/ttf",
        Some("wasm") => "application/wasm",
        Some("txt") => "text/plain; charset=utf-8",
        Some("jpg" | "jpeg") => "image/jpeg",
        Some("webp") => "image/webp",
        _ => "application/octet-stream",
    }
}

async fn handle_static(stream: &mut MediaStream, dir: &Path, url_path: &str, send_body: bool) {
    let dir = dir.to_path_buf();
    let url_path = url_path.to_string();
    let loaded = tokio::task::spawn_blocking(move || {
        let hit = resolve_static_path(&dir, &url_path)?;
        let bytes = fs::read(&hit.path).ok()?;
        let ct = content_type(&hit.path);
        let cache = if hit.immutable { CACHE_IMMUTABLE } else { CACHE_NO_STORE };
        Some((bytes, ct, cache))
    })
    .await
    .ok()
    .flatten();

    match loaded {
        Some((bytes, ct, cache)) => {
            write_response(stream, 200, "OK", Some(ct), cache, CSP, &[], &bytes, send_body, STATIC_WRITE_TIMEOUT).await;
        }
        None => {
            write_empty(stream, 404, "Not Found", &[]).await;
        }
    }
}

// ── Tests ────────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    use tokio::net::TcpStream;
    use tokio_tungstenite::tungstenite::client::IntoClientRequest;

    static TEST_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

    struct EventGuard;
    impl Drop for EventGuard {
        fn drop(&mut self) {
            *crate::TEST_EVENTS.lock().unwrap() = None;
        }
    }

    #[test]
    fn allowlist_accepts_every_contract_message() {
        for a in ALLOWED_CMDS {
            assert!(allowed(&json!({"t": "cmd", "id": 1, "a": a})), "cmd {a} should be allowed");
        }
        for w in ALLOWED_SUBS {
            assert!(allowed(&json!({"t": "sub", "what": w, "on": true})), "sub {w}");
            assert!(allowed(&json!({"t": "unsub", "what": w})), "unsub {w}");
        }
        for w in ALLOWED_GETS {
            assert!(allowed(&json!({"t": "get", "what": w})), "get {w}");
        }
        for p in ALLOWED_FILES {
            assert!(allowed(&json!({"t": "file", "id": 1, "size": 10, "purpose": p})), "file {p}");
        }
        for t in ["ping", "icons", "pad", "kbd", "present", "draw", "screen", "camera", "mic", "caps"] {
            assert!(allowed(&json!({"t": t})), "t={t}");
        }
    }

    #[test]
    fn allowlist_refuses_disallowed_messages() {
        let refused = [
            json!({"t": "cmd", "id": 1, "a": "unlockBio"}),
            json!({"t": "cmd", "id": 1, "a": "modeAction"}),
            json!({"t": "unpair"}),
            json!({"t": "lane", "id": 1}),
            json!({"t": "media", "source": "spotify"}),
            json!({"t": "mediaGone", "source": "spotify"}),
            json!({"t": "pcPairOpen"}),
            json!({"t": "wakeFor", "id": "abc"}),
            json!({"t": "notifs", "list": []}),
            json!({"t": "call", "state": "ringing"}),
            json!({"t": "get", "what": "wallpaper"}),
            json!({"t": "get", "what": "modeActions"}),
            json!({"t": "sub", "what": "notifs"}),
            json!({"t": "file", "id": 1, "purpose": "galleryThumb"}),
            json!({"t": "quiet", "on": true}),
            json!("not an object"),
        ];
        for m in refused {
            assert!(!allowed(&m), "should be refused: {m}");
        }
    }

    #[test]
    fn host_and_origin_matching() {
        let origins = vec![
            "https://mybox.tail123.ts.net".to_string(),
            "http://127.0.0.1:47211".to_string(),
            "http://localhost".to_string(),
        ];
        assert!(host_allowed("mybox.tail123.ts.net", &origins));
        assert!(host_allowed("MYBOX.TAIL123.TS.NET:443", &origins));
        assert!(!host_allowed("mybox.tail123.ts.net:8443", &origins));
        assert!(!host_allowed("mybox.tail123.ts.net:80", &origins));
        assert!(host_allowed("127.0.0.1:47211", &origins));
        assert!(!host_allowed("127.0.0.1:47210", &origins));
        assert!(host_allowed("LOCALHOST:80", &origins));
        assert!(!host_allowed("evil.example", &origins));
        assert!(!host_allowed("", &origins));

        assert!(origin_allowed("https://mybox.tail123.ts.net", &origins));
        assert!(origin_allowed("HTTPS://MYBOX.TAIL123.TS.NET:443", &origins));
        assert!(origin_allowed("http://localhost:80", &origins));
        assert!(!origin_allowed("http://mybox.tail123.ts.net", &origins));
        assert!(!origin_allowed("https://evil.example", &origins));
        assert!(!origin_allowed("", &origins));
    }

    #[test]
    fn static_path_resolution_and_security() {
        let base = std::env::temp_dir().join(format!("ii_link_web_path_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let web_dir = base.join("web");
        let outside = base.join("secret.txt");
        fs::create_dir_all(web_dir.join("assets")).unwrap();
        fs::write(web_dir.join("index.html"), "<html></html>").unwrap();
        fs::write(web_dir.join("sw.js"), "// sw").unwrap();
        fs::write(web_dir.join("assets/app-abc123.js"), "// app").unwrap();
        fs::write(&outside, "secret").unwrap();
        symlink(&outside, web_dir.join("leak.txt")).unwrap();

        assert!(resolve_static_path(&web_dir, "/../secret.txt").is_none());
        assert!(resolve_static_path(&web_dir, "/%2e%2e/secret.txt").is_none());
        assert!(resolve_static_path(&web_dir, "//etc/passwd").is_none());
        assert!(resolve_static_path(&web_dir, "etc/passwd").is_none());
        assert!(resolve_static_path(&web_dir, "/leak.txt").is_none());
        assert!(resolve_static_path(&web_dir, "/missing.js").is_none());

        let root = resolve_static_path(&web_dir, "/").unwrap();
        assert_eq!(root.path.file_name().unwrap(), "index.html");
        assert!(!root.immutable);

        let spa = resolve_static_path(&web_dir, "/remote/audio").unwrap();
        assert_eq!(spa.path.file_name().unwrap(), "index.html");
        assert!(!spa.immutable);

        let sw = resolve_static_path(&web_dir, "/sw.js").unwrap();
        assert_eq!(sw.path.file_name().unwrap(), "sw.js");
        assert!(!sw.immutable);

        let asset = resolve_static_path(&web_dir, "/assets/app-abc123.js").unwrap();
        assert!(asset.immutable);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn cookie_parsing_and_validation() {
        assert_eq!(parse_cookie("a=1; __Host-ii-web=abc.def; b=2", "__Host-ii-web").as_deref(), Some("abc.def"));
        assert_eq!(parse_cookie("__Host-ii-pair=123.456", "__Host-ii-pair").as_deref(), Some("123.456"));
        assert_eq!(parse_cookie("other__Host-ii-web=abc.def", "__Host-ii-web"), None);

        let valid_secret = "0123456789abcdef".repeat(4);
        assert_eq!(parse_token_cookie(&format!("abc123.{valid_secret}")), Some(("abc123", valid_secret.as_str())));
        assert!(parse_token_cookie("abc123.short").is_none());
        assert!(parse_token_cookie(&format!(".{valid_secret}")).is_none());
        assert!(parse_token_cookie(&format!("bad:id.{valid_secret}")).is_none());
    }

    #[test]
    fn code_format_and_uniqueness() {
        let mut used = HashSet::new();
        for _ in 0..32 {
            let code = random_code(&used);
            assert_eq!(code.len(), 7);
            assert_eq!(code.as_bytes()[3], b' ');
            assert!(code.bytes().enumerate().all(|(i, b)| i == 3 || b.is_ascii_digit()));
            assert!(used.insert(code));
        }
    }

    fn test_state(dir: PathBuf) -> State {
        let (media_tx, _media_rx) = mpsc::unbounded_channel();
        let (input_tx, _input_rx) = std::sync::mpsc::channel();
        Arc::new(std::sync::Mutex::new(crate::Shared {
            dir,
            name: "test-pc".to_string(),
            port: 47210,
            fingerprint: "00".repeat(32),
            peers: Vec::new(),
            pairing: None,
            pair_serial: 0,
            conns: HashMap::new(),
            conn_serial: 0,
            open_sockets: 0,
            udp: None,
            media: false,
            media_tx,
            touchpad: false,
            present: false,
            input_tx,
            screen: None,
            camera: None,
            mic: None,
            pcs: Vec::new(),
            pc_conns: HashMap::new(),
            pc_pairing: None,
            pc_enabled: false,
            pc_gen: 0,
            pc_wake: crate::pclink::notifier(),
            pc_dialing: HashMap::new(),
            pc_files: HashMap::new(),
            lanes: HashMap::new(),
            sending: HashMap::new(),
            lane_phones: HashSet::new(),
            web_peers: Vec::new(),
            web_conns: HashMap::new(),
            web_open_sockets: 0,
            web: WebState::default(),
        }))
    }

    async fn raw_http(port: u16, req: &str) -> String {
        let mut s = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        s.write_all(req.as_bytes()).await.unwrap();
        let mut buf = Vec::new();
        s.read_to_end(&mut buf).await.unwrap();
        String::from_utf8(buf).unwrap()
    }

    fn extract_set_cookie_header(resp: &str, name: &str) -> Option<String> {
        let prefix = format!("{name}=");
        for line in resp.split("\r\n") {
            let Some((k, v)) = line.split_once(':') else { continue };
            if k.eq_ignore_ascii_case("set-cookie") && v.trim().starts_with(&prefix) {
                return Some(v.trim().to_string());
            }
        }
        None
    }

    fn extract_set_cookie(resp: &str, name: &str) -> Option<String> {
        let hdr = extract_set_cookie_header(resp, name)?;
        let first = hdr.split(';').next().unwrap_or("");
        first.strip_prefix(&format!("{name}=")).map(str::to_string)
    }

    async fn next_event(rx: &mut mpsc::UnboundedReceiver<Value>, ev_name: &str) -> Value {
        timeout(Duration::from_secs(5), async {
            loop {
                let ev = rx.recv().await.expect("event channel closed");
                if ev["ev"] == ev_name {
                    return ev;
                }
            }
        })
        .await
        .unwrap_or_else(|_| panic!("timed out waiting for event {ev_name}"))
    }

    #[tokio::test]
    async fn end_to_end_pair_ws_filter_and_revoke() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_e2e_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();
        fs::write(web_dir.join("index.html"), "<!doctype html><title>ii</title>").unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir.clone());
        op(&state, &json!({"op": "web", "a": "start", "port": 0, "dir": web_dir.to_string_lossy(), "origins": ["http://127.0.0.1"]}));
        let up = next_event(&mut ev_rx, "web").await;
        assert_eq!(up["state"], "up");
        let port = up["port"].as_u64().unwrap() as u16;
        assert!(port > 0);

        // Update origins in place on the same bound port.
        let origin = format!("http://127.0.0.1:{port}");
        op(&state, &json!({"op": "web", "a": "start", "port": port, "dir": web_dir.to_string_lossy(), "origins": [origin]}));
        let up2 = next_event(&mut ev_rx, "web").await;
        assert_eq!(up2["port"].as_u64().unwrap() as u16, port);

        // Open pairing window.
        op(&state, &json!({"op": "web", "a": "pair"}));
        let _ = next_event(&mut ev_rx, "webPairing").await;

        // Pair request over raw HTTP.
        let body = r#"{"name":"Test iPhone","model":"iPhone 15"}"#;
        let pair_req = format!(
            "POST /web/v1/pair HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nOrigin: {origin}\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
        let pair_resp = raw_http(port, &pair_req).await;
        assert!(pair_resp.starts_with("HTTP/1.1 200 OK\r\n"), "resp: {pair_resp}");
        let pair_cookie = extract_set_cookie(&pair_resp, "__Host-ii-pair").expect("provisional cookie");

        let req_ev = next_event(&mut ev_rx, "webRequest").await;
        let req_id = req_ev["req"].as_str().unwrap().to_string();

        // Start long poll in background, then approve via op().
        let poll_req = format!("GET /web/v1/pair HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nCookie: __Host-ii-pair={pair_cookie}\r\n\r\n");
        let poll_task = tokio::spawn(async move { raw_http(port, &poll_req).await });
        tokio::time::sleep(Duration::from_millis(50)).await;

        op(&state, &json!({"op": "web", "a": "approve", "req": req_id}));
        let peers_ev = next_event(&mut ev_rx, "webPeers").await;
        let dev_id = peers_ev["list"][0]["id"].as_str().unwrap().to_string();
        assert!(dev_id.starts_with("web:"));
        let end_ev = next_event(&mut ev_rx, "webPairingEnd").await;
        assert_eq!(end_ev["reason"], "paired");

        let poll_resp = poll_task.await.unwrap();
        assert!(poll_resp.contains("\"state\":\"approved\""), "poll_resp: {poll_resp}");
        let web_cookie = extract_set_cookie(&poll_resp, "__Host-ii-web").expect("session cookie");

        // Connect WebSocket with tokio-tungstenite client over plain TcpStream.
        let tcp = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        let mut ws_req = format!("ws://127.0.0.1:{port}/web/v1/events").into_client_request().unwrap();
        ws_req.headers_mut().insert("Origin", origin.parse().unwrap());
        ws_req.headers_mut().insert("Cookie", format!("__Host-ii-web={web_cookie}").parse().unwrap());
        let (mut ws, _resp) = tokio_tungstenite::client_async(ws_req, tcp).await.expect("ws connect");

        let conn_ev = next_event(&mut ev_rx, "webConnected").await;
        assert_eq!(conn_ev["dev"], dev_id);

        // Send a disallowed message, then an allowed one: only the allowed one is emitted.
        ws.send(Message::text(json!({"t": "cmd", "id": 1, "a": "unlockBio"}).to_string())).await.unwrap();
        ws.send(Message::text(json!({"t": "ping", "id": 2}).to_string())).await.unwrap();
        let msg_ev = next_event(&mut ev_rx, "msg").await;
        assert_eq!(msg_ev["dev"], dev_id);
        assert_eq!(msg_ev["m"]["t"], "ping");
        assert_eq!(msg_ev["m"]["id"], 2);

        // Revoke and verify close code 4003 "revoked".
        op(&state, &json!({"op": "web", "a": "revoke", "id": dev_id}));
        let close = timeout(Duration::from_secs(5), async {
            loop {
                match ws.next().await {
                    Some(Ok(Message::Close(frame))) => return frame,
                    Some(Ok(_)) => continue,
                    other => panic!("expected Close frame, got {other:?}"),
                }
            }
        })
        .await
        .expect("close timeout")
        .expect("close frame payload");
        assert_eq!(u16::from(close.code), 4003);
        assert_eq!(close.reason.as_str(), "revoked");

        let disc_ev = next_event(&mut ev_rx, "webDisconnected").await;
        assert_eq!(disc_ev["dev"], dev_id);

        op(&state, &json!({"op": "web", "a": "stop"}));
        let _ = next_event(&mut ev_rx, "web").await;

        let _ = fs::remove_dir_all(&base);
    }

    #[tokio::test]
    async fn revoked_web_session_drops_commands_when_client_ignores_close() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_revoke_ignore_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir);
        let peer_id = "abc123".to_string();
        let token = "0123456789abcdef".repeat(4);
        let dev_id = format!("web:{peer_id}");
        state.lock().unwrap().web_peers.push(WebPeer {
            id: peer_id.clone(),
            name: "iPhone".to_string(),
            model: "iPhone".to_string(),
            token_hash: sha256_hex(token.as_bytes()),
            paired_at: 1,
            last_seen: 1,
        });

        op(&state, &json!({"op": "web", "a": "start", "port": 0, "dir": web_dir.to_string_lossy(), "origins": ["http://127.0.0.1"]}));
        let up = next_event(&mut ev_rx, "web").await;
        let port = up["port"].as_u64().unwrap() as u16;
        let origin = format!("http://127.0.0.1:{port}");
        op(&state, &json!({"op": "web", "a": "start", "port": port, "dir": web_dir.to_string_lossy(), "origins": [origin]}));
        let _ = next_event(&mut ev_rx, "web").await;

        let tcp = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        let mut ws_req = format!("ws://127.0.0.1:{port}/web/v1/events").into_client_request().unwrap();
        ws_req.headers_mut().insert("Origin", origin.parse().unwrap());
        ws_req.headers_mut().insert("Cookie", format!("__Host-ii-web={peer_id}.{token}").parse().unwrap());
        let (mut ws, _resp) = tokio_tungstenite::client_async(ws_req, tcp).await.expect("ws connect");
        let _ = next_event(&mut ev_rx, "webConnected").await;

        // Confirm the session is live first.
        ws.send(Message::text(json!({"t": "ping", "id": 1}).to_string())).await.unwrap();
        let msg = next_event(&mut ev_rx, "msg").await;
        assert_eq!(msg["m"]["id"], 1);

        // Revoke, do NOT read Close, and send an allowed command right away.
        op(&state, &json!({"op": "web", "a": "revoke", "id": dev_id}));
        let _ = next_event(&mut ev_rx, "webDisconnected").await;
        let _ = ws.send(Message::text(json!({"t": "cmd", "id": 99, "a": "lock"}).to_string())).await;

        // Nothing from the revoked session may be emitted.
        let deadline = tokio::time::Instant::now() + Duration::from_millis(200);
        while let Ok(Some(ev)) = timeout(deadline.saturating_duration_since(tokio::time::Instant::now()), ev_rx.recv()).await {
            assert!(
                !(ev["ev"] == "msg" && ev["dev"] == dev_id),
                "revoked web session emitted command: {ev}"
            );
        }

        // The Close frame with 4003 must still have reached the client before drop.
        let close = timeout(Duration::from_secs(2), async {
            loop {
                match ws.next().await {
                    Some(Ok(Message::Close(frame))) => return frame,
                    Some(Ok(_)) => continue,
                    other => panic!("expected Close frame, got {other:?}"),
                }
            }
        })
        .await
        .expect("close timeout")
        .expect("close frame payload");
        assert_eq!(u16::from(close.code), 4003);

        op(&state, &json!({"op": "web", "a": "stop"}));
        let _ = next_event(&mut ev_rx, "web").await;
        let _ = fs::remove_dir_all(&base);
    }

    #[tokio::test]
    async fn register_web_conn_rejects_revoked_or_rotated_peer() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_race_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(base.clone());
        let hash1 = sha256_hex(b"secret1");
        let authed = AuthedPeer {
            id: "abc123".to_string(),
            name: "iPhone".to_string(),
            model: "iPhone".to_string(),
            token_hash: hash1.clone(),
        };
        state.lock().unwrap().web_peers.push(WebPeer {
            id: authed.id.clone(),
            name: authed.name.clone(),
            model: authed.model.clone(),
            token_hash: hash1,
            paired_at: 1,
            last_seen: 1,
        });

        // Revoked between authenticate_cookie and register_web_conn.
        revoke_peer(&state, "web:abc123");
        while ev_rx.try_recv().is_ok() {}

        let (tx, _rx) = mpsc::unbounded_channel();
        assert!(register_web_conn(&state, &authed, tx).is_none());
        assert!(state.lock().unwrap().web_conns.is_empty());
        assert!(ev_rx.try_recv().is_err(), "webConnected must not be emitted");

        // Same peer id but different token hash is also rejected.
        state.lock().unwrap().web_peers.push(WebPeer {
            id: authed.id.clone(),
            name: authed.name.clone(),
            model: authed.model.clone(),
            token_hash: sha256_hex(b"secret2"),
            paired_at: 2,
            last_seen: 2,
        });
        let (tx2, _rx2) = mpsc::unbounded_channel();
        assert!(register_web_conn(&state, &authed, tx2).is_none());
        assert!(state.lock().unwrap().web_conns.is_empty());
        assert!(ev_rx.try_recv().is_err(), "webConnected must not be emitted");

        let _ = fs::remove_dir_all(&base);
    }

    #[tokio::test]
    async fn approved_poll_retries_until_session_used_then_expires() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_retry_poll_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir);
        op(&state, &json!({"op": "web", "a": "start", "port": 0, "dir": web_dir.to_string_lossy(), "origins": ["http://127.0.0.1"]}));
        let up = next_event(&mut ev_rx, "web").await;
        let port = up["port"].as_u64().unwrap() as u16;
        let origin = format!("http://127.0.0.1:{port}");
        op(&state, &json!({"op": "web", "a": "start", "port": port, "dir": web_dir.to_string_lossy(), "origins": [origin]}));
        let _ = next_event(&mut ev_rx, "web").await;

        op(&state, &json!({"op": "web", "a": "pair"}));
        let _ = next_event(&mut ev_rx, "webPairing").await;

        let body = r#"{"name":"Flaky iPhone","model":"iPhone"}"#;
        let pair_req = format!(
            "POST /web/v1/pair HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nOrigin: {origin}\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
        let pair_resp = raw_http(port, &pair_req).await;
        let pair_cookie = extract_set_cookie(&pair_resp, "__Host-ii-pair").expect("provisional cookie");
        let req_ev = next_event(&mut ev_rx, "webRequest").await;
        let req_id = req_ev["req"].as_str().unwrap().to_string();

        op(&state, &json!({"op": "web", "a": "approve", "req": req_id}));
        let peers_ev = next_event(&mut ev_rx, "webPeers").await;
        let dev_id = peers_ev["list"][0]["id"].as_str().unwrap().to_string();
        let _ = next_event(&mut ev_rx, "webPairingEnd").await;

        let poll_req = format!("GET /web/v1/pair HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nCookie: __Host-ii-pair={pair_cookie}\r\n\r\n");

        // Poll 1: approved, returns session cookie and re-sets provisional cookie with Max-Age=120.
        let poll1 = raw_http(port, &poll_req).await;
        assert!(poll1.contains("\"state\":\"approved\""), "poll1: {poll1}");
        let web_cookie_1 = extract_set_cookie(&poll1, "__Host-ii-web").expect("session cookie 1");
        let pair_hdr_1 = extract_set_cookie_header(&poll1, "__Host-ii-pair").expect("pair cookie header 1");
        assert!(pair_hdr_1.contains("Max-Age=120"), "expected Max-Age=120: {pair_hdr_1}");

        // Poll 2 (simulating lost response): still approved, returns the exact same session cookie.
        let poll2 = raw_http(port, &poll_req).await;
        assert!(poll2.contains("\"state\":\"approved\""), "poll2: {poll2}");
        let web_cookie_2 = extract_set_cookie(&poll2, "__Host-ii-web").expect("session cookie 2");
        assert_eq!(web_cookie_2, web_cookie_1);

        // First use of the session cookie on /web/v1/session drops the cached approval.
        let sess_req = format!("GET /web/v1/session HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nCookie: __Host-ii-web={web_cookie_1}\r\n\r\n");
        let sess_resp = raw_http(port, &sess_req).await;
        assert!(sess_resp.starts_with("HTTP/1.1 200 OK\r\n"), "sess_resp: {sess_resp}");
        assert!(sess_resp.contains(&dev_id), "sess_resp: {sess_resp}");

        // Poll 3 after session use: expired and clears the provisional cookie.
        let poll3 = raw_http(port, &poll_req).await;
        assert!(poll3.contains("\"state\":\"expired\""), "poll3: {poll3}");
        let pair_hdr_3 = extract_set_cookie_header(&poll3, "__Host-ii-pair").expect("pair cookie header 3");
        assert!(pair_hdr_3.contains("Max-Age=0"), "expected Max-Age=0: {pair_hdr_3}");

        op(&state, &json!({"op": "web", "a": "stop"}));
        let _ = next_event(&mut ev_rx, "web").await;
        let _ = fs::remove_dir_all(&base);
    }

    async fn start_test_web(state: &State, web_dir: &Path, ev_rx: &mut mpsc::UnboundedReceiver<Value>) -> (u16, String) {
        op(state, &json!({"op": "web", "a": "start", "port": 0, "dir": web_dir.to_string_lossy(), "origins": ["http://127.0.0.1"]}));
        let up = next_event(ev_rx, "web").await;
        let port = up["port"].as_u64().unwrap() as u16;
        let origin = format!("http://127.0.0.1:{port}");
        op(state, &json!({"op": "web", "a": "start", "port": port, "dir": web_dir.to_string_lossy(), "origins": [origin]}));
        let _ = next_event(ev_rx, "web").await;
        (port, origin)
    }

    fn add_test_peer(state: &State, id: &str, token: &str) {
        state.lock().unwrap().web_peers.push(WebPeer {
            id: id.to_string(),
            name: format!("iPhone-{id}"),
            model: "iPhone".to_string(),
            token_hash: sha256_hex(token.as_bytes()),
            paired_at: 1,
            last_seen: 1,
        });
    }

    async fn connect_web_ws(port: u16, path: &str, origin: &str, cookie: &str) -> WebSocketStream<TcpStream> {
        let tcp = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        let mut ws_req = format!("ws://127.0.0.1:{port}{path}").into_client_request().unwrap();
        ws_req.headers_mut().insert("Origin", origin.parse().unwrap());
        ws_req.headers_mut().insert("Cookie", format!("__Host-ii-web={cookie}").parse().unwrap());
        let (ws, _resp) = tokio_tungstenite::client_async(ws_req, tcp).await.expect("ws connect");
        ws
    }

    async fn assert_ws_closed(ws: &mut WebSocketStream<TcpStream>) {
        let closed = timeout(Duration::from_secs(2), async {
            loop {
                match ws.next().await {
                    Some(Ok(Message::Close(_))) | Some(Err(_)) | None => return true,
                    Some(Ok(_)) => continue,
                }
            }
        })
        .await
        .unwrap_or(false);
        assert!(closed, "expected websocket to close");
    }

    #[tokio::test]
    async fn media_upgrades_check_host_origin_and_session() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_media_hdrs_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir);
        let (port, origin) = start_test_web(&state, &web_dir, &mut ev_rx).await;

        for path in ["/web/v1/screen", "/web/v1/camera", "/web/v1/mic"] {
            let bad_host = format!(
                "GET {path} HTTP/1.1\r\nHost: evil.example\r\nOrigin: {origin}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
            );
            let resp = raw_http(port, &bad_host).await;
            assert!(resp.starts_with("HTTP/1.1 421 "), "{path} bad host: {resp}");

            let bad_origin = format!(
                "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nOrigin: https://evil.example\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
            );
            let resp = raw_http(port, &bad_origin).await;
            assert!(resp.starts_with("HTTP/1.1 403 "), "{path} bad origin: {resp}");

            let no_cookie = format!(
                "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nOrigin: {origin}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
            );
            let resp = raw_http(port, &no_cookie).await;
            assert!(resp.starts_with("HTTP/1.1 401 "), "{path} no cookie: {resp}");
        }

        op(&state, &json!({"op": "web", "a": "stop"}));
        let _ = next_event(&mut ev_rx, "web").await;
        let _ = fs::remove_dir_all(&base);
    }

    #[tokio::test]
    async fn media_upgrades_wrong_device_refused_and_right_token_accepted() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_media_auth_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir);
        let tok_a = "a".repeat(64);
        let tok_b = "b".repeat(64);
        add_test_peer(&state, "aaa111", &tok_a);
        add_test_peer(&state, "bbb222", &tok_b);
        let cookie_a = format!("aaa111.{tok_a}");
        let cookie_b = format!("bbb222.{tok_b}");

        let (port, origin) = start_test_web(&state, &web_dir, &mut ev_rx).await;

        // Open an events socket for peer A so we can verify media sockets do not replace it.
        let mut events_ws = connect_web_ws(port, "/web/v1/events", &origin, &cookie_a).await;
        let _ = next_event(&mut ev_rx, "webConnected").await;
        let events_serial = state.lock().unwrap().web_conns.get("web:aaa111").unwrap().serial;

        let slot_token = "0123456789abcdef0123456789abcdef";

        // Screen: wrong web device refused, right device + token accepted (with UDP stripped).
        let dummy_screen = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut screen_rx = crate::screen::install_test_slot(&state, "web:aaa111", 1, slot_token, dummy_screen);
        let mut wrong = connect_web_ws(port, "/web/v1/screen", &origin, &cookie_b).await;
        wrong.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        assert_ws_closed(&mut wrong).await;
        assert!(screen_rx.try_recv().is_err());

        let mut ok = connect_web_ws(port, "/web/v1/screen", &origin, &cookie_a).await;
        ok.send(Message::text(json!({"t": "hello", "token": slot_token, "udp": true, "udpAudio": true}).to_string())).await.unwrap();
        let (_ws, wants_udp, udp_audio) = timeout(Duration::from_secs(2), screen_rx.recv()).await.unwrap().unwrap();
        assert!(!wants_udp && !udp_audio, "web screen must never enable UDP");
        drop(ok);

        // Camera: wrong web device refused, right device + token accepted.
        let dummy_cam = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut cam_rx = crate::camera::install_test_slot(&state, "web:aaa111", 2, slot_token, dummy_cam);
        let mut wrong = connect_web_ws(port, "/web/v1/camera", &origin, &cookie_b).await;
        wrong.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        assert_ws_closed(&mut wrong).await;
        assert!(cam_rx.try_recv().is_err());

        let mut ok = connect_web_ws(port, "/web/v1/camera", &origin, &cookie_a).await;
        ok.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        let _cam_ws = timeout(Duration::from_secs(2), cam_rx.recv()).await.unwrap().unwrap();
        drop(ok);

        // Mic: native phone slot refused for web device; web slot accepted for matching device.
        let dummy_mic_phone = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut mic_phone_rx = crate::mic::install_test_slot(&state, "phone123", 3, slot_token, dummy_mic_phone);
        let mut wrong = connect_web_ws(port, "/web/v1/mic", &origin, &cookie_a).await;
        wrong.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        assert_ws_closed(&mut wrong).await;
        assert!(mic_phone_rx.try_recv().is_err());

        let dummy_mic = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut mic_rx = crate::mic::install_test_slot(&state, "web:aaa111", 4, slot_token, dummy_mic);
        let mut ok = connect_web_ws(port, "/web/v1/mic", &origin, &cookie_a).await;
        ok.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        let _mic_ws = timeout(Duration::from_secs(2), mic_rx.recv()).await.unwrap().unwrap();
        drop(ok);

        // The events socket was untouched and still works.
        assert_eq!(state.lock().unwrap().web_conns.get("web:aaa111").map(|c| c.serial), Some(events_serial));
        events_ws.send(Message::text(json!({"t": "ping", "id": 7}).to_string())).await.unwrap();
        let msg = next_event(&mut ev_rx, "msg").await;
        assert_eq!(msg["m"]["id"], 7);

        op(&state, &json!({"op": "web", "a": "stop"}));
        let _ = next_event(&mut ev_rx, "web").await;
        let _ = fs::remove_dir_all(&base);
    }

    #[tokio::test]
    async fn revoke_and_stop_close_media_sockets_and_emit_end_once() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_web_media_revoke_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let state_dir = base.join("state");
        let web_dir = base.join("web");
        fs::create_dir_all(&state_dir).unwrap();
        fs::create_dir_all(&web_dir).unwrap();

        let (ev_tx, mut ev_rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(ev_tx);
        let _ev_guard = EventGuard;

        let state = test_state(state_dir);
        let tok_a = "c".repeat(64);
        let tok_b = "d".repeat(64);
        add_test_peer(&state, "aaa111", &tok_a);
        add_test_peer(&state, "bbb222", &tok_b);
        let cookie_a = format!("aaa111.{tok_a}");
        let cookie_b = format!("bbb222.{tok_b}");
        let slot_token = "fedcba9876543210fedcba9876543210";

        let (port, origin) = start_test_web(&state, &web_dir, &mut ev_rx).await;

        // Screen slot for peer A whose task holds the accepted socket until aborted.
        let (srx_tx, srx_rx) = tokio::sync::oneshot::channel();
        let (sgot_tx, sgot_rx) = tokio::sync::oneshot::channel();
        let s_holder = tokio::spawn(async move {
            let mut rx: mpsc::UnboundedReceiver<crate::screen::PhoneConn> = srx_rx.await.unwrap();
            if let Some((mut ws, _, _)) = rx.recv().await {
                let _ = sgot_tx.send(());
                while ws.next().await.is_some() {}
            }
        });
        let s_rx = crate::screen::install_test_slot(&state, "web:aaa111", 10, slot_token, s_holder.abort_handle());
        srx_tx.send(s_rx).unwrap();

        // Camera slot for peer A as well.
        let (crx_tx, crx_rx) = tokio::sync::oneshot::channel();
        let (cgot_tx, cgot_rx) = tokio::sync::oneshot::channel();
        let c_holder = tokio::spawn(async move {
            let mut rx: mpsc::UnboundedReceiver<crate::camera::Ws> = crx_rx.await.unwrap();
            if let Some(mut ws) = rx.recv().await {
                let _ = cgot_tx.send(());
                while ws.next().await.is_some() {}
            }
        });
        let c_rx = crate::camera::install_test_slot(&state, "web:aaa111", 11, slot_token, c_holder.abort_handle());
        crx_tx.send(c_rx).unwrap();

        let mut screen_ws = connect_web_ws(port, "/web/v1/screen", &origin, &cookie_a).await;
        screen_ws.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        timeout(Duration::from_secs(2), sgot_rx).await.unwrap().unwrap();

        let mut cam_ws = connect_web_ws(port, "/web/v1/camera", &origin, &cookie_a).await;
        cam_ws.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        timeout(Duration::from_secs(2), cgot_rx).await.unwrap().unwrap();

        // Revoke peer A: both media sockets close and screenEnd + cameraEnd fire once each.
        op(&state, &json!({"op": "web", "a": "revoke", "id": "web:aaa111"}));
        assert_ws_closed(&mut screen_ws).await;
        assert_ws_closed(&mut cam_ws).await;

        let mut screen_ends = 0;
        let mut cam_ends = 0;
        let deadline = tokio::time::Instant::now() + Duration::from_millis(200);
        while let Ok(Some(ev)) = timeout(deadline.saturating_duration_since(tokio::time::Instant::now()), ev_rx.recv()).await {
            if ev["ev"] == "screenEnd" && ev["dev"] == "web:aaa111" && ev["sid"] == 10 {
                assert_eq!(ev["reason"], "stopped");
                screen_ends += 1;
            }
            if ev["ev"] == "cameraEnd" && ev["dev"] == "web:aaa111" && ev["sid"] == 11 {
                assert_eq!(ev["reason"], "stopped");
                cam_ends += 1;
            }
        }
        assert_eq!(screen_ends, 1);
        assert_eq!(cam_ends, 1);

        // Web stop closes web mic socket and emits micEnd once, while leaving a native phone slot alone.
        let (mrx_tx, mrx_rx) = tokio::sync::oneshot::channel();
        let (mgot_tx, mgot_rx) = tokio::sync::oneshot::channel();
        let m_holder = tokio::spawn(async move {
            let mut rx: mpsc::UnboundedReceiver<crate::mic::Ws> = mrx_rx.await.unwrap();
            if let Some(mut ws) = rx.recv().await {
                let _ = mgot_tx.send(());
                while ws.next().await.is_some() {}
            }
        });
        let m_rx = crate::mic::install_test_slot(&state, "web:bbb222", 12, slot_token, m_holder.abort_handle());
        mrx_tx.send(m_rx).unwrap();
        let phone_task = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let _phone_rx = crate::camera::install_test_slot(&state, "phone123", 13, slot_token, phone_task);

        let mut mic_ws = connect_web_ws(port, "/web/v1/mic", &origin, &cookie_b).await;
        mic_ws.send(Message::text(json!({"t": "hello", "token": slot_token}).to_string())).await.unwrap();
        timeout(Duration::from_secs(2), mgot_rx).await.unwrap().unwrap();

        op(&state, &json!({"op": "web", "a": "stop"}));
        assert_ws_closed(&mut mic_ws).await;
        let mic_end = next_event(&mut ev_rx, "micEnd").await;
        assert_eq!(mic_end["dev"], "web:bbb222");
        assert_eq!(mic_end["reason"], "stopped");
        assert!(state.lock().unwrap().camera.is_some(), "web stop must not touch native phone slot");
        crate::camera::stop_if(&mut state.lock().unwrap(), |_| true);

        let _ = fs::remove_dir_all(&base);
    }

    async fn plain_ws_pair() -> (WebSocketStream<TcpStream>, crate::MediaWs) {
        let listener = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = tokio::spawn(async move {
            let (sock, _) = listener.accept().await.unwrap();
            let config = WebSocketConfig::default().max_message_size(Some(8 << 20)).max_frame_size(Some(4 << 20));
            tokio_tungstenite::accept_async_with_config(crate::MediaStream::Plain(sock), Some(config))
                .await
                .unwrap()
        });
        let tcp = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        let req = format!("ws://127.0.0.1:{port}/").into_client_request().unwrap();
        let (client, _) = tokio_tungstenite::client_async(req, tcp).await.unwrap();
        let server_ws = server.await.unwrap();
        (client, server_ws)
    }

    #[tokio::test]
    async fn native_media_serve_refuses_web_slot_and_accepts_phone_slot() {
        let _lock = TEST_LOCK.lock().await;
        let base = std::env::temp_dir().join(format!("ii_link_native_media_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        let state = test_state(base.clone());
        let token = "11223344556677881122334455667788";

        // Native socket (web_dev = None) must not enter a web: slot.
        let dummy = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut web_rx = crate::screen::install_test_slot(&state, "web:aaa111", 20, token, dummy);
        let (mut client, server_ws) = plain_ws_pair().await;
        let serve_task = tokio::spawn(crate::screen::serve(server_ws, state.clone(), None));
        client.send(Message::text(json!({"t": "hello", "token": token, "udp": true, "udpAudio": true}).to_string())).await.unwrap();
        serve_task.await.unwrap();
        assert_ws_closed(&mut client).await;
        assert!(web_rx.try_recv().is_err());
        crate::screen::stop_if(&mut state.lock().unwrap(), |_| true);

        // Native socket entering a phone slot succeeds and preserves udp/udpAudio flags.
        let dummy = tokio::spawn(std::future::pending::<()>()).abort_handle();
        let mut phone_rx = crate::screen::install_test_slot(&state, "phone123", 21, token, dummy);
        let (mut client, server_ws) = plain_ws_pair().await;
        let serve_task = tokio::spawn(crate::screen::serve(server_ws, state.clone(), None));
        client.send(Message::text(json!({"t": "hello", "token": token, "udp": true, "udpAudio": true}).to_string())).await.unwrap();
        serve_task.await.unwrap();
        let (_ws, wants_udp, udp_audio) = timeout(Duration::from_secs(2), phone_rx.recv()).await.unwrap().unwrap();
        assert!(wants_udp && udp_audio, "native screen must keep UDP flags");
        crate::screen::stop_if(&mut state.lock().unwrap(), |_| true);

        let _ = fs::remove_dir_all(&base);
    }

    type Events = mpsc::UnboundedReceiver<Value>;

    async fn event(rx: &mut Events, name: &str, state: &str) -> Value {
        loop {
            let e = timeout(Duration::from_secs(5), rx.recv()).await.unwrap_or_else(|_| panic!("no {name} {state}")).unwrap();
            if e["ev"] == name && (state.is_empty() || e["state"] == state) {
                return e;
            }
        }
    }

    fn free_port() -> u16 {
        StdTcpListener::bind(("0.0.0.0", 0)).unwrap().local_addr().unwrap().port()
    }

    async fn setup_get(port: u16, path: &str, host: &str) -> (String, Vec<u8>) {
        let mut s = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        s.write_all(format!("GET {path} HTTP/1.1\r\nHost: {host}\r\nAccept-Language: pt-BR\r\n\r\n").as_bytes()).await.unwrap();
        let mut out = Vec::new();
        let _ = s.read_to_end(&mut out).await;
        let at = find_header_end(&out).unwrap();
        (String::from_utf8_lossy(&out[..at]).into_owned(), out[at + 4..].to_vec())
    }

    #[tokio::test]
    async fn local_mode_serves_https_with_the_installed_root_only() {
        let _lock = TEST_LOCK.lock().await;
        let _guard = EventGuard;
        let (tx, mut rx) = mpsc::unbounded_channel();
        *crate::TEST_EVENTS.lock().unwrap() = Some(tx);
        let tmp = std::env::temp_dir().join(format!("ii_web_local_{}", random_hex(4)));
        let web_dir = tmp.join("web");
        fs::create_dir_all(web_dir.join("setup")).unwrap();
        fs::create_dir_all(web_dir.join("icons")).unwrap();
        fs::write(web_dir.join("index.html"), "the app").unwrap();
        fs::write(web_dir.join("setup/index.html"), "the guide").unwrap();
        fs::write(web_dir.join("icons/a.png"), "png").unwrap();
        let state = test_state(tmp.clone());
        let (port, setup_port) = (free_port(), free_port());
        // A name of its own: this really answers on the network while the test runs.
        let name = format!("ii-test-{}", random_hex(4));
        let start_op = json!({"op": "web", "a": "start", "mode": "local", "name": name, "port": port, "setupPort": setup_port, "dir": web_dir.to_string_lossy()});

        op(&state, &json!({"op": "web", "a": "start", "mode": "local", "name": "Bad Name", "port": port, "dir": ""}));
        assert_eq!(event(&mut rx, "web", "error").await["code"], "badName");
        op(&state, &start_op);
        let up = event(&mut rx, "web", "up").await;
        assert_eq!(up["origin"], format!("https://{name}.local:{port}"));
        // The guide is not there until a window is open.
        assert!(TcpStream::connect(("127.0.0.1", setup_port)).await.is_err());

        op(&state, &json!({"op": "web", "a": "pair"}));
        assert!(event(&mut rx, "webPairing", "").await["expires"].as_u64().unwrap() > now_ms() + 800_000);
        event(&mut rx, "webSetup", "").await;
        let ip = "127.0.0.1";
        assert_eq!(setup_get(setup_port, "/", ip).await.1, b"the guide");
        assert_eq!(setup_get(setup_port, "/icons/a.png", ip).await.1, b"png");
        for path in ["/index.html", "/web/v1/session", "/setup", "/icons/none", "/icons/../index.html", "/webpeers.json"] {
            assert!(setup_get(setup_port, path, ip).await.0.starts_with("HTTP/1.1 404"), "{path}");
        }
        assert!(setup_get(setup_port, "/", "evil.example").await.0.starts_with("HTTP/1.1 421"));
        let info: Value = serde_json::from_slice(&setup_get(setup_port, "/info.json", ip).await.1).unwrap();
        // Only the PC's screen may show it: this page can be tampered with on the way.
        assert!(info["fingerprint"].is_null() && info["host"] == format!("{name}.local"));
        let first = up["fingerprint"].clone();
        let root = setup_get(setup_port, "/ca.crt", ip).await.1;
        assert_eq!(sha256_hex(&root), up["fingerprint"].as_str().unwrap());
        assert!(String::from_utf8(setup_get(setup_port, "/ca.mobileconfig", ip).await.1).unwrap().contains("com.apple.security.root"));

        // Opening again right away reuses the port; closing frees it.
        // Each step once, and never back: the page and the file were asked for more than once.
        assert_eq!(event(&mut rx, "webStep", "").await["step"], "opened");
        assert_eq!(event(&mut rx, "webStep", "").await["step"], "profile");
        op(&state, &json!({"op": "web", "a": "pair"}));
        while event(&mut rx, "webSetup", "").await["urls"].as_array().unwrap().is_empty() {}
        assert_eq!(setup_get(setup_port, "/", ip).await.1, b"the guide");

        let connect = |trusted: bool| {
            let root = root.clone();
            let name = name.clone();
            async move {
                let mut roots = rustls::RootCertStore::empty();
                if trusted {
                    roots.add(rustls::pki_types::CertificateDer::from(root)).unwrap();
                }
                let cfg = rustls::ClientConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
                    .with_safe_default_protocol_versions()
                    .unwrap()
                    .with_root_certificates(roots)
                    .with_no_client_auth();
                let tcp = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
                let server = rustls::pki_types::ServerName::try_from(format!("{name}.local")).unwrap();
                tokio_rustls::TlsConnector::from(Arc::new(cfg)).connect(server, tcp).await
            }
        };
        assert!(connect(false).await.is_err());
        let mut tls = connect(true).await.unwrap();
        tls.write_all(format!("GET / HTTP/1.1\r\nHost: {name}.local:{port}\r\n\r\n").as_bytes()).await.unwrap();
        let mut out = Vec::new();
        // An unclean end would be an error here.
        tls.read_to_end(&mut out).await.unwrap();
        assert!(out.starts_with(b"HTTP/1.1 200") && out.ends_with(b"the app"));

        // Half-open connections from one address do not pile up, and are given back.
        let mut held = Vec::new();
        for _ in 0..24 {
            held.push(TcpStream::connect(("127.0.0.1", port)).await.unwrap());
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
        assert!(connect(true).await.is_err());
        drop(held);
        tokio::time::sleep(Duration::from_millis(100)).await;
        assert!(connect(true).await.is_ok());

        // Behind Tailscale instead, on the same port, and back.
        op(&state, &json!({"op": "web", "a": "start", "port": port, "dir": web_dir.to_string_lossy(), "origins": ["https://pc.x.ts.net"]}));
        let up = event(&mut rx, "web", "up").await;
        assert!(up["mode"].is_null());
        assert!(TcpStream::connect(("127.0.0.1", setup_port)).await.is_err());
        op(&state, &start_op);
        op(&state, &start_op);
        assert_eq!(event(&mut rx, "web", "up").await["fingerprint"], first);
        op(&state, &json!({"op": "web", "a": "certReset", "name": name}));
        let mut fresh = event(&mut rx, "web", "up").await;
        while fresh["fingerprint"] == first {
            fresh = event(&mut rx, "web", "up").await;
        }
        op(&state, &json!({"op": "web", "a": "stop"}));
        tokio::time::sleep(Duration::from_millis(50)).await;
        assert!(TcpStream::connect(("127.0.0.1", port)).await.is_err());
        let _ = fs::remove_dir_all(&tmp);
    }
}
