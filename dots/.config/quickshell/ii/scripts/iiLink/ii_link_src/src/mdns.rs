//! `<name>.local` on the home network, for the web app without Tailscale.
//!
//! Only what that needs of RFC 6762: probe for the name, announce it, answer `A`, deny
//! `AAAA`, say goodbye. It lives beside Avahi or systemd-resolved: bound to the group's
//! address rather than to every address, it never takes a unicast reply meant for them.

use std::io;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::sync::Arc;
use std::time::{Duration, Instant};

use serde_json::json;
use socket2::{Domain, InterfaceIndexOrAddress, Protocol, Socket, Type};
use tokio::io::unix::AsyncFd;
use tokio::net::UdpSocket;
use tokio::sync::watch;
use tokio::task::JoinSet;
use tokio::time::timeout;

use crate::emit;

const GROUP: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 251);
const PORT: u16 = 5353;
const TTL: u32 = 120;
const TYPE_A: u16 = 1;
const TYPE_AAAA: u16 = 28;
const TYPE_NSEC: u16 = 47;
const TYPE_ANY: u16 = 255;
const CACHE_FLUSH: u16 = 0x8000;

/// A network a phone can be on: its index and this PC's addresses there.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Lan {
    pub index: u32,
    pub ips: Vec<Ipv4Addr>,
}

pub fn lans() -> Vec<Lan> {
    let mut out: Vec<Lan> = Vec::new();
    for iface in if_addrs::get_if_addrs().unwrap_or_default() {
        let (IpAddr::V4(ip), Some(index)) = (iface.ip(), iface.index) else { continue };
        // Point to point is a VPN (Tailscale too): nobody at home is on it.
        if ip.is_loopback() || iface.is_p2p || crate::is_bridge(&iface.name) {
            continue;
        }
        match out.iter_mut().find(|l| l.index == index) {
            Some(l) => l.ips.push(ip),
            None => out.push(Lan { index, ips: vec![ip] }),
        }
    }
    out
}

// ── Wire format ──────────────────────────────────────────────────────────

/// Reads a possibly compressed name, lowercased; returns it and where the message goes on.
fn read_name(b: &[u8], mut at: usize) -> Option<(String, usize)> {
    let mut name = String::new();
    let mut end = None;
    // A pointer may only go back, so this always ends.
    let mut limit = at;
    loop {
        let len = *b.get(at)? as usize;
        match len {
            0 => return Some((name, end.unwrap_or(at + 1))),
            1..=63 => {
                let label = b.get(at + 1..at + 1 + len)?;
                if !name.is_empty() {
                    name.push('.');
                }
                name.push_str(&String::from_utf8_lossy(label).to_ascii_lowercase());
                if name.len() > 255 {
                    return None;
                }
                at += 1 + len;
            }
            192..=255 => {
                let to = ((len & 0x3f) << 8) | *b.get(at + 1)? as usize;
                end.get_or_insert(at + 2);
                if to >= limit {
                    return None;
                }
                limit = to;
                at = to;
            }
            _ => return None,
        }
    }
}

fn u16_at(b: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_be_bytes([*b.get(at)?, *b.get(at + 1)?]))
}

#[derive(Debug, Default, PartialEq)]
struct Packet {
    id: u16,
    response: bool,
    /// (name, type)
    questions: Vec<(String, u16)>,
    /// `A` records anywhere in the message: (name, address, ttl)
    addrs: Vec<(String, Ipv4Addr, u32)>,
}

fn parse(b: &[u8]) -> Option<Packet> {
    let mut p = Packet { id: u16_at(b, 0)?, response: u16_at(b, 2)? & 0x8000 != 0, ..Packet::default() };
    let questions = u16_at(b, 4)?;
    let records = u16_at(b, 6)? as usize + u16_at(b, 8)? as usize + u16_at(b, 10)? as usize;
    let mut at = 12;
    for _ in 0..questions {
        let (name, next) = read_name(b, at)?;
        p.questions.push((name, u16_at(b, next)?));
        at = next + 4;
    }
    for _ in 0..records {
        let Some((name, next)) = read_name(b, at) else { break };
        let (Some(kind), Some(hi), Some(lo), Some(len)) = (u16_at(b, next), u16_at(b, next + 4), u16_at(b, next + 6), u16_at(b, next + 8))
        else {
            break;
        };
        let Some(data) = b.get(next + 10..next + 10 + len as usize) else { break };
        if let (TYPE_A, &[a, b, c, d]) = (kind, data) {
            p.addrs.push((name, Ipv4Addr::new(a, b, c, d), (hi as u32) << 16 | lo as u32));
        }
        at = next + 10 + len as usize;
    }
    Some(p)
}

fn put_name(out: &mut Vec<u8>, host: &str) {
    for label in host.split('.') {
        out.push(label.len() as u8);
        out.extend_from_slice(label.as_bytes());
    }
    out.push(0);
}

fn header(out: &mut Vec<u8>, id: u16, flags: u16, questions: u16, answers: u16, extra: u16) {
    for v in [id, flags, questions, answers, 0, extra] {
        out.extend_from_slice(&v.to_be_bytes());
    }
}

fn record(out: &mut Vec<u8>, host: &str, kind: u16, flush: u16, ttl: u32, data: &[u8]) {
    put_name(out, host);
    out.extend_from_slice(&kind.to_be_bytes());
    out.extend_from_slice(&(1 | flush).to_be_bytes());
    out.extend_from_slice(&ttl.to_be_bytes());
    out.extend_from_slice(&(data.len() as u16).to_be_bytes());
    out.extend_from_slice(data);
}

fn query(host: &str) -> Vec<u8> {
    let mut out = Vec::new();
    header(&mut out, 0, 0, 1, 0, 0);
    put_name(&mut out, host);
    out.extend_from_slice(&TYPE_ANY.to_be_bytes());
    out.extend_from_slice(&1u16.to_be_bytes());
    out
}

/// "This name has an `A` and nothing else": iOS stops waiting for an IPv6 answer.
fn nsec(host: &str) -> Vec<u8> {
    let mut d = Vec::new();
    put_name(&mut d, host);
    d.extend_from_slice(&[0, 1, 0x40]);
    d
}

/// `legacy` is a plain DNS client asking from another port: it gets its id and question
/// back, a short life and no cache-flush bit (RFC 6762, 6.7).
fn answer(host: &str, ips: &[Ipv4Addr], ttl: u32, kind: u16, legacy: Option<u16>) -> Vec<u8> {
    let (flush, ttl) = if legacy.is_some() { (0, ttl.min(10)) } else { (CACHE_FLUSH, ttl) };
    let only_nsec = kind == TYPE_AAAA;
    let mut out = Vec::new();
    let answers = if only_nsec { 1 } else { ips.len() as u16 };
    header(&mut out, legacy.unwrap_or(0), 0x8400, legacy.is_some() as u16, answers, !only_nsec as u16);
    if legacy.is_some() {
        put_name(&mut out, host);
        out.extend_from_slice(&kind.to_be_bytes());
        out.extend_from_slice(&1u16.to_be_bytes());
    }
    if !only_nsec {
        for ip in ips {
            record(&mut out, host, TYPE_A, flush, ttl, &ip.octets());
        }
    }
    record(&mut out, host, TYPE_NSEC, flush, ttl, &nsec(host));
    out
}

/// What to send back for `p`, or None when it is not about us or the asker already knows.
fn reply(p: &Packet, host: &str, ips: &[Ipv4Addr], legacy: bool) -> Option<Vec<u8>> {
    if p.response {
        return None;
    }
    let mut kinds = p.questions.iter().filter(|(n, k)| n == host && matches!(*k, TYPE_A | TYPE_AAAA | TYPE_ANY)).map(|(_, k)| *k);
    let first = kinds.next()?;
    // Asked for both at once, the A answer carries the NSEC too.
    let kind = if first == TYPE_AAAA && kinds.any(|k| k != TYPE_AAAA) { TYPE_A } else { first };
    let known = |ip: &Ipv4Addr| p.addrs.iter().any(|(n, a, ttl)| n == host && a == ip && *ttl >= TTL / 2);
    if kind == TYPE_A && !legacy && ips.iter().all(known) {
        return None;
    }
    Some(answer(host, ips, TTL, kind, legacy.then_some(p.id)))
}

// ── Sockets ──────────────────────────────────────────────────────────────

fn open(lan: &Lan) -> io::Result<UdpSocket> {
    let s = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    s.set_reuse_address(true)?;
    s.set_reuse_port(true)?;
    // Without this every socket hears every network, and would answer with another's address.
    s.set_multicast_all_v4(false)?;
    s.bind(&SocketAddrV4::new(GROUP, PORT).into())?;
    s.join_multicast_v4_n(&GROUP, &InterfaceIndexOrAddress::Index(lan.index))?;
    s.set_multicast_if_v4(&lan.ips[0])?;
    s.set_multicast_ttl_v4(255)?;
    s.set_multicast_loop_v4(true)?;
    s.set_nonblocking(true)?;
    UdpSocket::from_std(s.into())
}

fn group() -> SocketAddr {
    SocketAddr::from((GROUP, PORT))
}

/// Someone else on the network answering for `host`.
async fn probe(socks: &[(Lan, Arc<UdpSocket>)], host: &str) -> Option<Ipv4Addr> {
    let mine: Vec<IpAddr> = if_addrs::get_if_addrs().unwrap_or_default().iter().map(|i| i.ip()).collect();
    let q = query(host);
    let mut buf = vec![0u8; 9000];
    for _ in 0..3 {
        for (_, s) in socks {
            let _ = s.send_to(&q, group()).await;
        }
        let until = tokio::time::Instant::now() + Duration::from_millis(250);
        for (_, s) in socks {
            // A ready answer is read even past the deadline, so a second network's, waiting in
            // its own buffer, still count; the bound is for a network that never goes quiet.
            for _ in 0..64 {
                let Ok(Ok((n, _))) = tokio::time::timeout_at(until, s.recv_from(&mut buf)).await else { break };
                let Some(p) = parse(&buf[..n]).filter(|p| p.response) else { continue };
                if let Some((_, ip, _)) = p.addrs.iter().find(|(n, ip, ttl)| n == host && *ttl > 0 && !mine.contains(&IpAddr::V4(*ip))) {
                    return Some(*ip);
                }
            }
        }
    }
    None
}

async fn serve(lan: Lan, sock: Arc<UdpSocket>, host: String) {
    let hello = answer(&host, &lan.ips, TTL, TYPE_A, None);
    let _ = sock.send_to(&hello, group()).await;
    tokio::time::sleep(Duration::from_secs(1)).await;
    let _ = sock.send_to(&hello, group()).await;
    let mut last: Option<Instant> = None;
    let mut buf = vec![0u8; 9000];
    loop {
        let Ok((n, from)) = sock.recv_from(&mut buf).await else {
            // The interface went away; the network watcher replaces this task.
            tokio::time::sleep(Duration::from_secs(1)).await;
            continue;
        };
        let legacy = from.port() != PORT;
        let Some(out) = parse(&buf[..n]).and_then(|p| reply(&p, &host, &lan.ips, legacy)) else { continue };
        if legacy {
            let _ = sock.send_to(&out, from).await;
            continue;
        }
        // Everyone hears a multicast answer: a burst of questions needs only one.
        if last.is_some_and(|t| t.elapsed() < Duration::from_millis(200)) {
            continue;
        }
        last = Some(Instant::now());
        let _ = sock.send_to(&out, group()).await;
    }
}

/// The kernel says when an address comes or goes, so nothing has to look.
fn address_events() -> io::Result<AsyncFd<OwnedFd>> {
    // SAFETY: plain socket calls on a descriptor owned from the moment it exists.
    unsafe {
        let fd = libc::socket(libc::AF_NETLINK, libc::SOCK_RAW | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK, libc::NETLINK_ROUTE);
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        let fd = OwnedFd::from_raw_fd(fd);
        let mut addr: libc::sockaddr_nl = std::mem::zeroed();
        addr.nl_family = libc::AF_NETLINK as u16;
        addr.nl_groups = libc::RTMGRP_IPV4_IFADDR as u32;
        let len = std::mem::size_of::<libc::sockaddr_nl>() as libc::socklen_t;
        if libc::bind(fd.as_raw_fd(), (&raw const addr).cast(), len) < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(AsyncFd::register(fd)?)
    }
}

fn drain(fd: &OwnedFd) {
    let mut buf = [0u8; 4096];
    // SAFETY: reads into a local buffer of the length given; the socket never blocks.
    while unsafe { libc::recv(fd.as_raw_fd(), buf.as_mut_ptr().cast(), buf.len(), 0) } > 0 {}
}

/// Waits until this PC's networks differ from `known`.
async fn networks_changed(events: &Option<AsyncFd<OwnedFd>>, known: &[Lan]) {
    let Some(events) = events else { return std::future::pending().await };
    loop {
        let Ok(mut ready) = events.readable().await else { return std::future::pending().await };
        drain(events.get_ref());
        ready.clear_ready();
        // Wi-Fi drops the old address and gets the new one a moment later.
        tokio::time::sleep(Duration::from_millis(700)).await;
        drain(events.get_ref());
        if lans() != known {
            return;
        }
    }
}

async fn stopped(stop: &mut watch::Receiver<bool>) {
    // The guard it returns must not live across an await; a dropped sender is a stop too.
    let _ = stop.wait_for(|s| *s).await.map(|_| ());
}

/// Keeps `<name>.local` answered on every home network until `stop` turns true.
pub async fn run(name: String, mut stop: watch::Receiver<bool>, on_change: impl Fn() + Send) {
    let host = crate::webtls::host(&name);
    let events = address_events().ok();
    loop {
        let nets = lans();
        let mut failed = String::new();
        let mut socks = Vec::new();
        for lan in &nets {
            match open(lan) {
                Ok(s) => socks.push((lan.clone(), Arc::new(s))),
                Err(e) => failed = e.to_string(),
            }
        }
        let mut tasks = JoinSet::new();
        if socks.is_empty() {
            let msg = if failed.is_empty() { "no network".to_string() } else { failed };
            emit(json!({"ev": "webName", "state": "off", "msg": msg}));
        } else {
            let taken = tokio::select! {
                t = probe(&socks, &host) => t,
                _ = stopped(&mut stop) => return,
            };
            if let Some(by) = taken {
                emit(json!({"ev": "webName", "state": "taken", "by": by.to_string()}));
            } else {
                for (lan, sock) in &socks {
                    tasks.spawn(serve(lan.clone(), sock.clone(), host.clone()));
                }
                emit(json!({"ev": "webName", "state": "ok"}));
            }
        }
        tokio::select! {
            _ = networks_changed(&events, &nets) => on_change(),
            _ = stopped(&mut stop) => {
                if !tasks.is_empty() {
                    tasks.shutdown().await;
                    for (lan, sock) in &socks {
                        let _ = timeout(Duration::from_millis(200), sock.send_to(&answer(&host, &lan.ips, 0, TYPE_A, None), group())).await;
                    }
                }
                return;
            }
        }
        tasks.shutdown().await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const IP: Ipv4Addr = Ipv4Addr::new(192, 168, 1, 17);

    fn ask(host: &str, kind: u16) -> Packet {
        let mut b = Vec::new();
        header(&mut b, 7, 0, 1, 0, 0);
        put_name(&mut b, host);
        b.extend_from_slice(&kind.to_be_bytes());
        // The "answer me by unicast" bit iOS sets on its first question.
        b.extend_from_slice(&0x8001u16.to_be_bytes());
        parse(&b).unwrap()
    }

    #[test]
    fn answers_its_own_name_only() {
        let p = parse(&reply(&ask("Mesa.local", TYPE_A), "mesa.local", &[IP], false).unwrap()).unwrap();
        assert!(p.response && p.id == 0 && p.questions.is_empty());
        assert_eq!(p.addrs, [("mesa.local".to_string(), IP, TTL)]);
        assert!(reply(&ask("outra.local", TYPE_A), "mesa.local", &[IP], false).is_none());
        assert!(reply(&ask("mesa.local", 33), "mesa.local", &[IP], false).is_none());
        let aaaa = parse(&reply(&ask("mesa.local", TYPE_AAAA), "mesa.local", &[IP], false).unwrap()).unwrap();
        assert!(aaaa.addrs.is_empty());
    }

    #[test]
    fn legacy_clients_get_their_id_back() {
        let p = parse(&reply(&ask("mesa.local", TYPE_A), "mesa.local", &[IP], true).unwrap()).unwrap();
        assert_eq!((p.id, p.questions.len(), p.addrs[0].2), (7, 1, 10));
    }

    #[test]
    fn stays_quiet_when_the_asker_knows() {
        let mut p = ask("mesa.local", TYPE_A);
        p.addrs.push(("mesa.local".into(), IP, 100));
        assert!(reply(&p, "mesa.local", &[IP], false).is_none());
        p.addrs[0].2 = 10;
        assert!(reply(&p, "mesa.local", &[IP], false).is_some());
        // An answer is never a question: two responders must not feed each other.
        p.response = true;
        assert!(reply(&p, "mesa.local", &[IP], false).is_none());
    }

    #[test]
    fn hostile_packets_do_not_hang_or_panic() {
        let mut looped = vec![0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xc0, 12, 0, 1, 0, 1];
        assert!(parse(&looped).is_none());
        looped[13] = 200;
        assert!(parse(&looped).is_none());
        let good = answer("mesa.local", &[IP], TTL, TYPE_A, Some(1));
        for n in 0..good.len() {
            let _ = parse(&good[..n]);
            let mut bad = good.clone();
            bad[n] ^= 0xff;
            let _ = parse(&bad);
        }
    }
}
