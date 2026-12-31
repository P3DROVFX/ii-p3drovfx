//! The file lane over UDP (PROTOCOL.md, "Files", *Fast lane over UDP*): the receiving end of
//! a file the phone sends as datagrams (UdpLane.kt).
//!
//! TCP takes every lost packet for a full network and slows down. Here the lane of lane.rs is
//! opened as usual and stays up as the control channel: it carries the keys, the final status
//! byte and, when UDP does not get through, the rest of the file. The file itself comes in
//! sealed datagrams, each with one numbered chunk; this side answers every [`ACK_EVERY`] with
//! what arrived, and the phone sends again only what is missing, at the rate this side confirms.
//!
//! The same file as the Windows host's (ii-tools, windows/src/lane_udp.rs): a fix in one goes
//! in the other.

use std::fs::File;
use std::io::{self, Write};
use std::net::{IpAddr, SocketAddr};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc as std_mpsc;
use std::sync::Arc;
use std::time::{Duration, Instant};

use ring::aead::{Aad, LessSafeKey, Nonce, UnboundKey, AES_128_GCM};
use ring::rand::{SecureRandom, SystemRandom};
use tokio::net::UdpSocket;

/// First byte of every datagram (the second screen's is `0xA7`).
const MAGIC: u8 = 0xA8;
const T_DATA: u8 = 1;
const T_PROBE: u8 = 2;
const T_ACK: u8 = 3;
/// `[magic][type][u64 packet number]`, the AEAD's associated data.
const HEADER: usize = 10;
const TAG: usize = 16;
/// `[u32 chunk][u16 chunk size]`, sealed in front of a chunk's bytes.
const CHUNK_HEADER: usize = 6;
const MAX_DATAGRAM: usize = 2048;

/// Received packet numbers remembered, and so how far back an answer can confirm.
const HISTORY: u64 = 8192;
/// An answer covers many packets: a few a frame on the air, where every packet back takes
/// airtime from the file.
const ACK_EVERY: Duration = Duration::from_millis(2);
/// Until the phone is heard, an empty answer this often: it opens this PC's firewall for the
/// phone's port, so the lane needs no firewall rule of its own.
const PUNCH_EVERY: Duration = Duration::from_millis(40);
/// With nothing new to confirm: the phone may have missed that there is room again, and
/// takes a longer silence for a network that is gone.
const HEARTBEAT: Duration = Duration::from_millis(50);
const SOCKET_BUFFER: usize = 8 << 20;
/// Nothing for this long: the phone left the network, or its UDP stopped getting through.
const SILENCE: Duration = Duration::from_secs(20);

/// Chunks are gathered in blocks of this many, written to disk whole and in order.
const BLOCK_CHUNKS: usize = 512;
/// Blocks held while an earlier one waits for a chunk or the disk (about 32 MiB).
const BLOCKS: usize = 45;

/// What the phone needs: this side's port and the two directions' keys.
pub const OFFER_LEN: usize = 2 + 32;

pub struct Lane {
    socket: std::net::UdpSocket,
    data_key: LessSafeKey,
    ack_key: LessSafeKey,
    raw_keys: [u8; 32],
    phone: SocketAddr,
}

/// How far the datagrams got: everything before `written` is in `file`, in order.
pub struct Landed {
    pub file: File,
    pub written: u64,
}

fn key(raw: &[u8]) -> io::Result<LessSafeKey> {
    UnboundKey::new(&AES_128_GCM, raw)
        .map(LessSafeKey::new)
        .map_err(|_| io::Error::other("key"))
}

fn nonce(number: u64) -> Nonce {
    let mut n = [0u8; 12];
    n[4..].copy_from_slice(&number.to_be_bytes());
    Nonce::assume_unique_for_key(n)
}

impl Lane {
    /// A socket of its own for one file, from the phone at `ip` whose socket is on `port`.
    pub fn open(ip: IpAddr, port: u16) -> io::Result<Self> {
        let any: IpAddr = match ip {
            IpAddr::V4(_) => [0, 0, 0, 0].into(),
            IpAddr::V6(_) => [0u16; 8].into(),
        };
        let socket = std::net::UdpSocket::bind((any, 0))?;
        socket.set_nonblocking(true)?;
        // Best effort: the system may cap it.
        let _ = socket2::SockRef::from(&socket).set_recv_buffer_size(SOCKET_BUFFER);
        let mut raw_keys = [0u8; 32];
        SystemRandom::new()
            .fill(&mut raw_keys)
            .map_err(|_| io::Error::other("random"))?;
        Ok(Self {
            data_key: key(&raw_keys[..16])?,
            ack_key: key(&raw_keys[16..])?,
            raw_keys,
            socket,
            phone: SocketAddr::new(ip, port),
        })
    }

    pub fn offer(&self) -> io::Result<[u8; OFFER_LEN]> {
        let mut out = [0u8; OFFER_LEN];
        out[..2].copy_from_slice(&self.socket.local_addr()?.port().to_be_bytes());
        out[2..].copy_from_slice(&self.raw_keys);
        Ok(out)
    }

    /// Receives `size` bytes into `file` on a thread of its own, so neither the disk nor the
    /// decryption holds up the link. Ends when the file is whole or `stop` is set; either way
    /// what came in order is on disk.
    pub async fn receive(self, file: File, size: u64, stop: Arc<AtomicBool>) -> io::Result<Landed> {
        let (done, result) = tokio::sync::oneshot::channel();
        std::thread::Builder::new()
            .name("lane-udp".into())
            .spawn(move || {
                let landed = tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build()
                    .and_then(|rt| rt.block_on(self.run(file, size, &stop)));
                let _ = done.send(landed);
            })?;
        result
            .await
            .unwrap_or_else(|_| Err(io::Error::other("lane thread")))
    }

    async fn run(self, file: File, size: u64, stop: &AtomicBool) -> io::Result<Landed> {
        let socket = UdpSocket::from_std(self.socket)?;
        let (to_disk, disk_rx) = std_mpsc::channel::<Vec<u8>>();
        let (disk_tx, from_disk) = std_mpsc::channel::<io::Result<Vec<u8>>>();
        let writer = std::thread::Builder::new()
            .name("lane-disk".into())
            .spawn(move || write_blocks(file, disk_rx, disk_tx))?;

        let mut phone = self.phone;
        let mut seen = Seen::default();
        let mut chunks: Option<Chunks> = None;
        let mut largest_probe = 0u16;
        let mut acks = 0u64;
        let mut unanswered = false;
        let mut last_ack = Instant::now();
        let mut newest_at = Instant::now();
        let mut buf = [0u8; MAX_DATAGRAM];
        let mut out = Vec::with_capacity(MAX_DATAGRAM);
        // The first answer opens the firewall; the phone's probe may already be on its way.
        let mut answer_now = true;

        loop {
            if stop.load(Ordering::Relaxed) || newest_at.elapsed() > SILENCE {
                break;
            }
            while let Ok(back) = from_disk.try_recv() {
                match (back, chunks.as_mut()) {
                    (Ok(block), Some(c)) => {
                        c.recycle(block);
                        unanswered = true;
                    }
                    (Err(e), _) => return Err(e),
                    _ => {}
                }
            }
            if chunks.as_ref().is_some_and(Chunks::on_disk) {
                break;
            }

            let due = last_ack
                + match (seen.any(), unanswered) {
                    (false, _) => PUNCH_EVERY,
                    (true, true) => ACK_EVERY,
                    (true, false) => HEARTBEAT,
                };
            if answer_now || Instant::now() >= due {
                answer_now = false;
                unanswered = false;
                last_ack = Instant::now();
                acks += 1;
                out.clear();
                out.extend_from_slice(&[MAGIC, T_ACK]);
                out.extend_from_slice(&acks.to_be_bytes());
                out.extend_from_slice(&largest_probe.to_be_bytes());
                let (whole, room) = chunks.as_ref().map_or((0, 0), |c| (c.whole, c.room()));
                out.extend_from_slice(&whole.to_be_bytes());
                out.extend_from_slice(&room.to_be_bytes());
                let delay = newest_at.elapsed().as_micros().min(u32::MAX as u128) as u32;
                out.extend_from_slice(&delay.to_be_bytes());
                seen.write(&mut out);
                let (head, body) = out.split_at_mut(HEADER);
                let tag = self
                    .ack_key
                    .seal_in_place_separate_tag(nonce(acks), Aad::from(head), body)
                    .map_err(|_| io::Error::other("seal"))?;
                out.extend_from_slice(tag.as_ref());
                // A lost answer is covered by the next one.
                let _ = socket.try_send_to(&out, phone);
            }

            // Everything the socket holds, up to the next answer.
            let mut drained = false;
            for _ in 0..64 {
                let (len, from) = match socket.try_recv_from(&mut buf) {
                    Ok(got) => got,
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                        drained = true;
                        break;
                    }
                    // Windows reports an earlier answer's "port unreachable" here.
                    Err(_) => continue,
                };
                if len < HEADER + TAG || buf[0] != MAGIC || !matches!(buf[1], T_DATA | T_PROBE) {
                    continue;
                }
                let number = u64::from_be_bytes(buf[2..HEADER].try_into().unwrap());
                let (head, body) = buf[..len].split_at_mut(HEADER);
                let Ok(plain) = self
                    .data_key
                    .open_in_place(nonce(number), Aad::from(&*head), body)
                else {
                    continue;
                };
                phone = from;
                if !seen.insert(number) {
                    continue;
                }
                newest_at = Instant::now();
                unanswered = true;
                if head[1] == T_PROBE {
                    largest_probe = largest_probe.max(len as u16);
                    answer_now = true;
                    continue;
                }
                if plain.len() <= CHUNK_HEADER {
                    continue;
                }
                let index = u32::from_be_bytes(plain[..4].try_into().unwrap());
                let chunk = u16::from_be_bytes(plain[4..6].try_into().unwrap()) as usize;
                let c = match chunks.as_mut() {
                    Some(c) => c,
                    None => match Chunks::new(size, chunk) {
                        Some(c) => chunks.insert(c),
                        None => continue,
                    },
                };
                if c.chunk == chunk && c.insert(index, &plain[CHUNK_HEADER..]) {
                    while let Some(block) = c.next_block() {
                        if to_disk.send(block).is_err() {
                            break;
                        }
                    }
                    if c.whole == c.total {
                        // The phone stops here instead of asking about its last packets.
                        answer_now = true;
                    }
                }
            }
            if drained && !answer_now {
                // The disk hands blocks back without waking this loop: look again soon.
                let wait = due
                    .saturating_duration_since(Instant::now())
                    .min(Duration::from_millis(10));
                let _ = tokio::time::timeout(wait, socket.readable()).await;
            }
        }

        // The start of the block still being filled, if the phone gave up on UDP.
        if let Some(c) = chunks.as_mut() {
            if let Some(rest) = c.take_partial() {
                let _ = to_disk.send(rest);
            }
        }
        drop(to_disk);
        let (file, written) = writer
            .join()
            .map_err(|_| io::Error::other("disk thread"))??;
        Ok(Landed { file, written })
    }
}

fn write_blocks(
    mut file: File,
    blocks: std_mpsc::Receiver<Vec<u8>>,
    back: std_mpsc::Sender<io::Result<Vec<u8>>>,
) -> io::Result<(File, u64)> {
    let mut written = 0u64;
    for block in blocks {
        if let Err(e) = file.write_all(&block) {
            let _ = back.send(Err(io::Error::new(e.kind(), e.to_string())));
            return Err(e);
        }
        written += block.len() as u64;
        let _ = back.send(Ok(block));
    }
    Ok((file, written))
}

/// Which packet numbers arrived, of the last [`HISTORY`].
struct Seen {
    bits: Vec<u64>,
    /// One past the highest.
    end: u64,
    /// Every number before this one arrived or fell out of the history.
    base: u64,
}

impl Default for Seen {
    fn default() -> Self {
        Self {
            bits: vec![0; (HISTORY / 64) as usize],
            end: 0,
            base: 0,
        }
    }
}

impl Seen {
    fn any(&self) -> bool {
        self.end > 0
    }

    fn has(&self, n: u64) -> bool {
        self.bits[(n % HISTORY / 64) as usize] >> (n % 64) & 1 == 1
    }

    /// False for one already seen or too old to tell.
    fn insert(&mut self, n: u64) -> bool {
        if n >= self.end {
            // Only the holder of the key gets here, but a jump must still not spin for long.
            for skipped in self.end.max((n + 1).saturating_sub(HISTORY))..n {
                self.bits[(skipped % HISTORY / 64) as usize] &= !(1 << (skipped % 64));
            }
            self.end = n + 1;
            self.base = self.base.max(self.end.saturating_sub(HISTORY));
        } else if n < self.base || self.has(n) {
            return false;
        }
        self.bits[(n % HISTORY / 64) as usize] |= 1 << (n % 64);
        while self.base < self.end && self.has(self.base) {
            self.base += 1;
        }
        true
    }

    /// `[u64 end][u64 base][bits from base, first number in the high bit]`.
    fn write(&self, out: &mut Vec<u8>) {
        out.extend_from_slice(&self.end.to_be_bytes());
        out.extend_from_slice(&self.base.to_be_bytes());
        let mut n = self.base;
        while n < self.end {
            let mut byte = 0u8;
            for bit in 0..8 {
                if n + bit < self.end && self.has(n + bit) {
                    byte |= 0x80 >> bit;
                }
            }
            out.push(byte);
            n += 8;
        }
    }
}

struct Block {
    bytes: Vec<u8>,
    got: [u64; BLOCK_CHUNKS / 64],
    count: usize,
}

/// The chunks that arrived and are not on disk yet, in blocks.
struct Chunks {
    size: u64,
    chunk: usize,
    total: u32,
    /// Chunks from the start of the file with none missing.
    whole: u32,
    /// The window: the block at the front is the next to go to disk.
    window: std::collections::VecDeque<Option<Block>>,
    first_block: u32,
    /// Blocks the disk has finished with, as buffers to use again.
    spare: Vec<Vec<u8>>,
    disk_done: u32,
}

impl Chunks {
    fn new(size: u64, chunk: usize) -> Option<Self> {
        if !(512..=MAX_DATAGRAM).contains(&chunk) {
            return None;
        }
        Some(Self {
            size,
            chunk,
            total: u32::try_from(size.div_ceil(chunk as u64)).ok()?,
            whole: 0,
            window: (0..BLOCKS).map(|_| None).collect(),
            first_block: 0,
            spare: Vec::new(),
            disk_done: 0,
        })
    }

    fn block_count(&self) -> u32 {
        self.total.div_ceil(BLOCK_CHUNKS as u32)
    }

    fn on_disk(&self) -> bool {
        self.disk_done == self.block_count()
    }

    /// The first chunk there is no room for yet: blocks the disk still has count as taken.
    fn room(&self) -> u32 {
        (self.disk_done + BLOCKS as u32)
            .saturating_mul(BLOCK_CHUNKS as u32)
            .min(self.total)
    }

    fn chunks_in(&self, block: u32) -> usize {
        ((self.total - block * BLOCK_CHUNKS as u32) as usize).min(BLOCK_CHUNKS)
    }

    fn bytes_in(&self, block: u32) -> usize {
        let start = block as u64 * (BLOCK_CHUNKS * self.chunk) as u64;
        ((self.size - start) as usize).min(BLOCK_CHUNKS * self.chunk)
    }

    /// Keeps a chunk; false when it was here already, has no room or has the wrong length.
    fn insert(&mut self, index: u32, bytes: &[u8]) -> bool {
        if index < self.whole || index >= self.room() {
            return false;
        }
        let at = index as u64 * self.chunk as u64;
        if bytes.len() as u64 != (self.size - at).min(self.chunk as u64) {
            return false;
        }
        let block = index / BLOCK_CHUNKS as u32;
        let slot = index as usize % BLOCK_CHUNKS;
        let len = self.bytes_in(block);
        let spare = &mut self.spare;
        let b = self.window[(block - self.first_block) as usize].get_or_insert_with(|| {
            let mut bytes = spare.pop().unwrap_or_default();
            bytes.resize(len, 0);
            Block {
                bytes,
                got: [0; BLOCK_CHUNKS / 64],
                count: 0,
            }
        });
        if b.got[slot / 64] >> (slot % 64) & 1 == 1 {
            return false;
        }
        b.got[slot / 64] |= 1 << (slot % 64);
        b.count += 1;
        b.bytes[slot * self.chunk..][..bytes.len()].copy_from_slice(bytes);
        while self.whole < self.total && self.has(self.whole) {
            self.whole += 1;
        }
        true
    }

    fn has(&self, index: u32) -> bool {
        let block = (index / BLOCK_CHUNKS as u32 - self.first_block) as usize;
        let slot = index as usize % BLOCK_CHUNKS;
        self.window
            .get(block)
            .and_then(Option::as_ref)
            .is_some_and(|b| b.got[slot / 64] >> (slot % 64) & 1 == 1)
    }

    /// The next block for the disk, once all of it is here.
    fn next_block(&mut self) -> Option<Vec<u8>> {
        if self.first_block == self.block_count() {
            return None;
        }
        let full = self.chunks_in(self.first_block);
        self.window.front()?.as_ref().filter(|b| b.count == full)?;
        self.first_block += 1;
        self.window.push_back(None);
        self.window.pop_front()?.map(|b| b.bytes)
    }

    fn recycle(&mut self, block: Vec<u8>) {
        self.disk_done += 1;
        self.spare.push(block);
    }

    /// What is whole at the start of an unfinished block, for the disk.
    fn take_partial(&mut self) -> Option<Vec<u8>> {
        // None once the whole file went: the last block is rarely a full one.
        let mut bytes = self.window.front_mut()?.take()?.bytes;
        let chunks = (self.whole - self.first_block * BLOCK_CHUNKS as u32) as usize;
        bytes.truncate(chunks * self.chunk);
        Some(bytes).filter(|b| !b.is_empty())
    }
}

/// The phone's half of the format, as `UdpLane.kt` writes it.
#[cfg(test)]
pub mod testing {
    use super::*;

    pub struct Phone {
        pub socket: std::net::UdpSocket,
        data_key: LessSafeKey,
        ack_key: LessSafeKey,
        next: u64,
    }

    impl Phone {
        pub fn new(socket: std::net::UdpSocket, offer: &[u8]) -> Self {
            let port = u16::from_be_bytes(offer[..2].try_into().unwrap());
            socket.connect(("127.0.0.1", port)).unwrap();
            socket
                .set_read_timeout(Some(Duration::from_millis(5)))
                .unwrap();
            Self {
                socket,
                data_key: key(&offer[2..18]).unwrap(),
                ack_key: key(&offer[18..34]).unwrap(),
                next: 0,
            }
        }

        fn seal(&mut self, kind: u8, body: &[u8]) -> Vec<u8> {
            let mut out = vec![MAGIC, kind];
            out.extend_from_slice(&self.next.to_be_bytes());
            let mut body = body.to_vec();
            self.data_key
                .seal_in_place_append_tag(nonce(self.next), Aad::from(&out), &mut body)
                .unwrap();
            self.next += 1;
            out.extend(body);
            out
        }

        pub fn probe(&mut self, len: usize) -> Vec<u8> {
            self.seal(T_PROBE, &vec![0; len - HEADER - TAG])
        }

        pub fn data(&mut self, file: &[u8], chunk: usize, index: u32) -> Vec<u8> {
            let at = index as usize * chunk;
            let mut body = index.to_be_bytes().to_vec();
            body.extend_from_slice(&(chunk as u16).to_be_bytes());
            body.extend_from_slice(&file[at..file.len().min(at + chunk)]);
            self.seal(T_DATA, &body)
        }

        /// The next answer: `(largest probe, whole, room, end, base, bits)`.
        pub fn answer(&self) -> Option<(u16, u32, u32, u64, u64, Vec<u8>)> {
            let mut buf = [0u8; MAX_DATAGRAM];
            let len = self.socket.recv(&mut buf).ok()?;
            let number = u64::from_be_bytes(buf[2..HEADER].try_into().unwrap());
            let (head, body) = buf[..len].split_at_mut(HEADER);
            assert_eq!(head[..2], [MAGIC, T_ACK]);
            let p = self
                .ack_key
                .open_in_place(nonce(number), Aad::from(&*head), body)
                .unwrap();
            Some((
                u16::from_be_bytes(p[..2].try_into().unwrap()),
                u32::from_be_bytes(p[2..6].try_into().unwrap()),
                u32::from_be_bytes(p[6..10].try_into().unwrap()),
                u64::from_be_bytes(p[14..22].try_into().unwrap()),
                u64::from_be_bytes(p[22..30].try_into().unwrap()),
                p[30..].to_vec(),
            ))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::testing::Phone;
    use super::*;

    fn bytes(len: usize) -> Vec<u8> {
        (0..len).map(|i| (i * 31 + i / 251) as u8).collect()
    }

    #[test]
    fn answers_name_every_missing_packet() {
        let mut seen = Seen::default();
        for n in [0, 1, 3, 4, 9] {
            assert!(seen.insert(n));
        }
        assert!(!seen.insert(3), "a copy is not news");
        let mut out = Vec::new();
        seen.write(&mut out);
        assert_eq!(out[..8], 10u64.to_be_bytes());
        assert_eq!(out[8..16], 2u64.to_be_bytes());
        // 2 missing, 3 and 4 here, 5 to 8 missing, 9 here.
        assert_eq!(out[16..], [0b0110_0001]);

        // Far ahead: what fell out of the history is forgotten, not reported.
        assert!(seen.insert(HISTORY + 100));
        assert!(!seen.insert(5));
        assert!(!seen.has(101));
        assert_eq!(seen.base, 101);
    }

    #[test]
    fn chunks_have_to_fit_the_file_and_the_window() {
        assert!(Chunks::new(1 << 20, 100).is_none());
        let mut c = Chunks::new(1200 * 3 + 7, 1200).unwrap();
        assert_eq!((c.total, c.room()), (4, 4));
        assert!(!c.insert(4, &[0; 1200]), "past the end");
        assert!(!c.insert(3, &[0; 1200]), "the last one is short");
        assert!(!c.insert(0, &[0; 7]));
        assert!(c.insert(3, &[4; 7]));
        assert!(c.insert(0, &[1; 1200]));
        assert!(!c.insert(0, &[9; 1200]), "the first copy stays");
        assert_eq!(c.whole, 1);
        assert_eq!(c.take_partial().unwrap(), [1; 1200]);

        let big = Chunks::new(1 << 32, 1200).unwrap();
        assert_eq!(big.room() as usize, BLOCKS * BLOCK_CHUNKS);
    }

    /// Loses one datagram in seven, sends some twice and each run of them backwards, with
    /// strangers' packets in between; the file must still be the same.
    #[tokio::test]
    async fn a_file_lands_whole_through_loss_copies_and_disorder() {
        let path = std::env::temp_dir().join(format!("ii-lane-udp-{}", std::process::id()));
        // More than the window holds, so that it has to move.
        let sent = bytes(40_000_123);
        let chunk = 1440;
        let local = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let lane = Lane::open([127, 0, 0, 1].into(), local.local_addr().unwrap().port()).unwrap();
        let offer = lane.offer().unwrap();
        let file = File::create(&path).unwrap();
        let size = sent.len() as u64;
        let receiving = tokio::spawn(lane.receive(file, size, Arc::default()));

        let expected = sent.clone();
        tokio::task::spawn_blocking(move || {
            let mut phone = Phone::new(local, &offer);
            let total = sent.len().div_ceil(chunk) as u32;
            let probe = phone.probe(1472);
            phone.socket.send(&probe).unwrap();
            while phone.answer().is_none_or(|a| a.0 != 1472) {}

            let (mut whole, mut room, mut count) = (0u32, 64, 0u32);
            let started = Instant::now();
            while whole < total {
                assert!(
                    started.elapsed() < Duration::from_secs(60),
                    "stuck at {whole}"
                );
                for index in (whole..room.min(whole + 64)).rev() {
                    let packet = phone.data(&sent, chunk, index);
                    count += 1;
                    if count % 7 == 0 {
                        continue;
                    }
                    let _ = phone.socket.send(&packet);
                    if count % 11 == 0 {
                        let _ = phone.socket.send(&packet);
                        let mut forged = packet;
                        forged[40] ^= 1;
                        let _ = phone.socket.send(&forged);
                    }
                }
                if let Some(a) = phone.answer() {
                    whole = whole.max(a.1);
                    room = a.2;
                }
            }
        })
        .await
        .unwrap();

        let landed = receiving.await.unwrap().unwrap();
        assert_eq!(landed.written, size);
        drop(landed);
        assert!(std::fs::read(&path).unwrap() == expected);
        let _ = std::fs::remove_file(&path);
    }

    #[tokio::test]
    async fn a_stopped_lane_leaves_what_came_in_order() {
        let path = std::env::temp_dir().join(format!("ii-lane-udp-stop-{}", std::process::id()));
        let sent = bytes(1200 * 20);
        let local = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let lane = Lane::open([127, 0, 0, 1].into(), local.local_addr().unwrap().port()).unwrap();
        let mut phone = Phone::new(local, &lane.offer().unwrap());
        for index in [0, 1, 2, 4, 5] {
            let packet = phone.data(&sent, 1200, index);
            phone.socket.send(&packet).unwrap();
        }
        let stop = Arc::new(AtomicBool::new(false));
        let file = File::create(&path).unwrap();
        let receiving = tokio::spawn(lane.receive(file, sent.len() as u64, stop.clone()));
        tokio::task::spawn_blocking(move || while phone.answer().is_none_or(|a| a.3 < 5) {})
            .await
            .unwrap();
        stop.store(true, Ordering::Relaxed);
        let landed = receiving.await.unwrap().unwrap();
        assert_eq!(landed.written, 3 * 1200);
        assert!(std::fs::read(&path).unwrap() == sent[..3 * 1200]);
        let _ = std::fs::remove_file(&path);
    }
}
