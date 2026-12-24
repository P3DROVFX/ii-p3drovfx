//! The page that walks an iPhone through installing this PC's certificate. Plain HTTP, since
//! nothing is trusted yet, so it only hands out what is public, and only while a pairing
//! window is open.

use std::collections::HashMap;
use std::fs;
use std::net::{IpAddr, UdpSocket as StdUdpSocket};
use std::path::Path;

use serde_json::{json, Value};
use tokio::net::{TcpListener, TcpStream};
use tokio::time::timeout;

use crate::web::{
    content_type, parse_authority, read_request, resolve_static_path, write_response, HttpRequest, CACHE_NO_STORE, STATIC_WRITE_TIMEOUT,
};
use crate::web::{note_step, Step};
use crate::{MediaStream, State};

const MAX_CONNECTIONS: usize = 32;

/// Where a phone can open the page, the network the PC goes out through first.
pub fn urls(port: u16) -> Vec<String> {
    let mut ips: Vec<String> = crate::mdns::lans().into_iter().flat_map(|l| l.ips).map(|ip| ip.to_string()).collect();
    // Connecting a UDP socket sends nothing: it only asks the kernel for the route.
    let out = StdUdpSocket::bind("0.0.0.0:0").and_then(|s| s.connect("192.0.2.1:9").and_then(|()| s.local_addr()));
    if let Ok(addr) = out {
        ips.sort_by_key(|ip| *ip != addr.ip().to_string());
    }
    ips.into_iter().map(|ip| format!("http://{ip}:{port}/")).collect()
}

/// What the page is about; fixed while the window is open.
pub struct Info {
    pub name: String,
    pub origin: String,
    pub root: Vec<u8>,
    pub fingerprint: String,
    pub expires_ms: u64,
}

pub async fn accept_loop(listener: TcpListener, info: Info, state: State) {
    let info = std::sync::Arc::new(info);
    let slots = std::sync::Arc::new(tokio::sync::Semaphore::new(MAX_CONNECTIONS));
    loop {
        let Ok((stream, _)) = listener.accept().await else {
            tokio::time::sleep(std::time::Duration::from_millis(100)).await;
            continue;
        };
        let Ok(slot) = slots.clone().try_acquire_owned() else { continue };
        let (info, state) = (info.clone(), state.clone());
        tokio::spawn(async move {
            let _slot = slot;
            handle(MediaStream::Plain(stream), &info, &state).await;
        });
    }
}

fn host_ok(req: &HttpRequest, name: &str) -> bool {
    let Some((host, _)) = req.header("host").and_then(parse_authority) else { return false };
    host.parse::<IpAddr>().is_ok() || host == crate::webtls::host(name)
}

async fn handle(mut stream: MediaStream, info: &Info, state: &State) {
    let Ok((req, _)) = read_request(&mut stream).await else { return };
    let csp = format!(
        "default-src 'self'; img-src 'self' {}; style-src 'self'; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
        info.origin
    );
    let head = req.method == "HEAD";
    let path = req.target.split('?').next().unwrap_or("/").to_string();
    let (status, reason, kind, extra, body): (u16, &str, Option<&str>, Vec<(&str, String)>, Vec<u8>) = if !host_ok(&req, &info.name) {
        (421, "Misdirected Request", None, vec![], vec![])
    } else if !head && req.method != "GET" {
        (405, "Method Not Allowed", None, vec![], vec![])
    } else {
        match path.as_str() {
            "/info.json" => {
                let v: Value = json!({
                    "name": info.name, "host": crate::webtls::host(&info.name), "url": format!("{}/", info.origin),
                    "expires": info.expires_ms,
                });
                (200, "OK", Some("application/json; charset=utf-8"), vec![], v.to_string().into_bytes())
            }
            "/ca.mobileconfig" => {
                note_step(state, Step::Profile);
                let pt = req.header("accept-language").is_some_and(|l| l.trim_start().to_ascii_lowercase().starts_with("pt"));
                let xml = crate::webtls::mobileconfig(&info.name, &info.root, &info.fingerprint, pt);
                (200, "OK", Some("application/x-apple-aspen-config"), vec![attachment(&info.name, "mobileconfig")], xml.into_bytes())
            }
            "/ca.crt" => {
                note_step(state, Step::Profile);
                (200, "OK", Some("application/x-x509-ca-cert"), vec![attachment(&info.name, "crt")], info.root.clone())
            }
            _ => {
                if path == "/" && !head {
                    note_step(state, Step::Opened);
                }
                let dir = state.lock().unwrap().web.dir.clone();
                match tokio::task::spawn_blocking(move || page_file(&dir, &path)).await.ok().flatten() {
                    Some((ct, bytes)) => (200, "OK", Some(ct), vec![], bytes),
                    None => (404, "Not Found", None, vec![], vec![]),
                }
            }
        }
    };
    write_response(&mut stream, status, reason, kind, CACHE_NO_STORE, &csp, &extra, &body, !head, STATIC_WRITE_TIMEOUT).await;
}

fn attachment(name: &str, ext: &str) -> (&'static str, String) {
    ("Content-Disposition", format!("attachment; filename=\"ii-tools-{name}.{ext}\""))
}

/// The page's own files and what it shares with the app. The app itself needs HTTPS.
fn page_file(dir: &Path, path: &str) -> Option<(&'static str, Vec<u8>)> {
    let file = match path {
        "/" => "/setup/index.html".to_string(),
        "/setup.js" | "/setup.css" => format!("/setup{path}"),
        p if p.starts_with("/fonts/") || p.starts_with("/icons/") => p.to_string(),
        _ => return None,
    };
    let hit = resolve_static_path(dir, &file)?;
    // Unknown names without an extension fall back to the app's page: not here.
    if hit.path.file_name() == Some("index.html".as_ref()) && path != "/" {
        return None;
    }
    Some((content_type(&hit.path), fs::read(&hit.path).ok()?))
}

/// Connections that have not shown a paired device's session yet, by address: anyone on the
/// network can open those, so they get a share of their own.
#[derive(Default)]
pub struct Strangers {
    total: usize,
    by_ip: HashMap<IpAddr, usize>,
}

const MAX_STRANGERS: usize = 48;
/// Safari loads the app over several connections at once.
const MAX_PER_IP: usize = 16;

pub struct StrangerSlot {
    state: State,
    ip: IpAddr,
}

impl StrangerSlot {
    pub fn take(state: &State, ip: IpAddr) -> Option<Self> {
        let mut s = state.lock().unwrap();
        let st = &mut s.web.strangers;
        let mine = st.by_ip.get(&ip).copied().unwrap_or(0);
        if st.total >= MAX_STRANGERS || mine >= MAX_PER_IP {
            return None;
        }
        st.total += 1;
        st.by_ip.insert(ip, mine + 1);
        Some(Self { state: state.clone(), ip })
    }
}

impl Drop for StrangerSlot {
    fn drop(&mut self) {
        let mut s = self.state.lock().unwrap();
        let st = &mut s.web.strangers;
        st.total = st.total.saturating_sub(1);
        if let Some(n) = st.by_ip.get_mut(&self.ip) {
            *n -= 1;
            if *n == 0 {
                st.by_ip.remove(&self.ip);
            }
        }
    }
}

/// The TLS side of one connection, or None when it is not a browser that trusts us.
pub async fn tls(stream: TcpStream, config: std::sync::Arc<rustls::ServerConfig>) -> Option<MediaStream> {
    let tls = timeout(crate::HANDSHAKE_TIMEOUT, tokio_rustls::TlsAcceptor::from(config).accept(stream)).await.ok()?.ok()?;
    Some(MediaStream::WebTls(Box::new(tls)))
}
