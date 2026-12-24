//! The web app's own certificate, for HTTPS without Tailscale: a small authority an iPhone
//! installs once, limited to a single `<name>.local`.
//!
//! What installs an authority trusts it for all it may sign, so the root's key signs one
//! intermediate and is dropped, never stored; and both authorities carry critical name
//! constraints. A stolen intermediate key is good for this PC's name and nothing else.

use std::fs;
use std::net::{Ipv4Addr, Ipv6Addr};
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::sync::Arc;

use rcgen::{
    BasicConstraints, CertificateParams, CidrSubnet, DistinguishedName, DnType, ExtendedKeyUsagePurpose, GeneralSubtree, IsCa,
    Issuer, KeyPair, KeyUsagePurpose, NameConstraints, SanType,
};
use rustls::client::danger::ServerCertVerifier;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use time::{Duration as Days, OffsetDateTime};

use crate::{sha256_hex, write_private};

const CA_DAYS: i64 = 3650;
/// Apple refuses server certificates longer than 825 days.
const LEAF_DAYS: i64 = 397;
const RENEW_DAYS: i64 = 60;
const DAY_MS: u64 = 86_400_000;

pub enum Fail {
    /// The stored set is unreadable: replacing it would lock out every iPhone that has it.
    Broken(String),
    Io(String),
}

pub struct Identity {
    pub root: Vec<u8>,
    /// SHA-256 of the root, what iOS shows in the profile's details.
    pub fingerprint: String,
    pub expires_ms: u64,
    pub config: Arc<rustls::ServerConfig>,
}

impl Identity {
    pub fn due(&self, now_ms: u64) -> bool {
        now_ms + RENEW_DAYS as u64 * DAY_MS >= self.expires_ms
    }
}

pub fn valid_name(name: &str) -> bool {
    let b = name.as_bytes();
    (1..=32).contains(&b.len())
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'-')
        && b[0] != b'-'
        && b[b.len() - 1] != b'-'
}

pub fn host(name: &str) -> String {
    format!("{name}.local")
}

fn set_dir(state_dir: &Path, name: &str) -> PathBuf {
    state_dir.join("webtls").join(name)
}

fn constraints(name: &str) -> NameConstraints {
    NameConstraints {
        permitted_subtrees: vec![GeneralSubtree::DnsName(host(name))],
        // Names of other kinds are not limited by a DNS subtree: addresses need their own.
        excluded_subtrees: vec![
            GeneralSubtree::IpAddress(CidrSubnet::from_addr_prefix(Ipv4Addr::UNSPECIFIED.into(), 0)),
            GeneralSubtree::IpAddress(CidrSubnet::from_addr_prefix(Ipv6Addr::UNSPECIFIED.into(), 0)),
        ],
    }
}

fn authority(name: &str, cn: &str, below: u8, now: OffsetDateTime) -> CertificateParams {
    let mut p = CertificateParams::default();
    p.distinguished_name = DistinguishedName::new();
    p.distinguished_name.push(DnType::CommonName, cn);
    p.distinguished_name.push(DnType::OrganizationName, "ii tools");
    p.is_ca = IsCa::Ca(BasicConstraints::Constrained(below));
    p.key_usages = vec![KeyUsagePurpose::KeyCertSign];
    p.name_constraints = Some(constraints(name));
    p.use_authority_key_identifier_extension = true;
    p.not_before = now - Days::days(1);
    p.not_after = now + Days::days(CA_DAYS);
    p
}

/// Only its name and key matter when it signs, so it can be rebuilt without parsing a file.
fn intermediate(name: &str, now: OffsetDateTime) -> CertificateParams {
    let mut p = authority(name, &format!("ii tools ({name}) server"), 0, now);
    p.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];
    p
}

fn new_leaf(name: &str, inter_key: KeyPair, now: OffsetDateTime) -> Result<(Vec<u8>, Vec<u8>), rcgen::Error> {
    let mut p = CertificateParams::default();
    p.distinguished_name = DistinguishedName::new();
    p.distinguished_name.push(DnType::CommonName, host(name));
    p.subject_alt_names = vec![SanType::DnsName(host(name).try_into()?)];
    p.is_ca = IsCa::ExplicitNoCa;
    p.key_usages = vec![KeyUsagePurpose::DigitalSignature];
    p.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];
    p.use_authority_key_identifier_extension = true;
    p.not_before = now - Days::days(1);
    p.not_after = now + Days::days(LEAF_DAYS);
    let key = KeyPair::generate()?;
    let cert = p.signed_by(&key, &Issuer::new(intermediate(name, now), inter_key))?;
    Ok((cert.der().to_vec(), key.serialize_der()))
}

fn create(dir: &Path, name: &str, now: OffsetDateTime) -> Result<(), String> {
    let root_params = authority(name, &format!("ii tools ({name})"), 1, now);
    let root_key = KeyPair::generate().map_err(|e| e.to_string())?;
    let root = root_params.self_signed(&root_key).map_err(|e| e.to_string())?;
    let inter_key = KeyPair::generate().map_err(|e| e.to_string())?;
    let inter = intermediate(name, now).signed_by(&inter_key, &Issuer::new(root_params, root_key)).map_err(|e| e.to_string())?;
    let inter_key_der = inter_key.serialize_der();

    // All or nothing: a half-written set would look like a broken one.
    let parent = dir.parent().ok_or("no parent directory")?;
    let tmp = parent.join(format!("{name}.tmp"));
    let _ = fs::remove_dir_all(&tmp);
    fs::DirBuilder::new().recursive(true).mode(0o700).create(&tmp).map_err(|e| e.to_string())?;
    fs::set_permissions(parent, fs::Permissions::from_mode(0o700)).map_err(|e| e.to_string())?;
    for (file, data) in [("root.der", root.der().as_ref()), ("inter.der", inter.der().as_ref()), ("inter.key", &inter_key_der[..])] {
        write_private(&tmp.join(file), data).map_err(|e| e.to_string())?;
    }
    fs::rename(&tmp, dir).map_err(|e| e.to_string())
}

/// The chain as a browser would check it, name constraints included.
fn verify(root: &[u8], inter: &[u8], leaf: &[u8], name: &str) -> Result<(), String> {
    let mut roots = rustls::RootCertStore::empty();
    roots.add(CertificateDer::from(root.to_vec())).map_err(|e| e.to_string())?;
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let verifier =
        rustls::client::WebPkiServerVerifier::builder_with_provider(Arc::new(roots), provider).build().map_err(|e| e.to_string())?;
    let server = ServerName::try_from(host(name)).map_err(|e| e.to_string())?;
    verifier
        .verify_server_cert(&CertificateDer::from(leaf.to_vec()), &[CertificateDer::from(inter.to_vec())], &server, &[], UnixTime::now())
        .map(|_| ())
        .map_err(|e| e.to_string())
}

/// The leaf's end date sits beside it, so nothing here has to parse a certificate.
fn read_expiry(dir: &Path) -> Option<u64> {
    fs::read_to_string(dir.join("leaf.expires")).ok()?.trim().parse().ok()
}

fn server_config(leaf: &[u8], inter: &[u8], key: &[u8]) -> Result<rustls::ServerConfig, String> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let mut config = rustls::ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|e| e.to_string())?
        .with_no_client_auth()
        .with_single_cert(
            vec![CertificateDer::from(leaf.to_vec()), CertificateDer::from(inter.to_vec())],
            PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key.to_vec())),
        )
        .map_err(|e| e.to_string())?;
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    Ok(config)
}

/// Reads the set for `name`, making it the first time and renewing the server's own
/// certificate when it is near its end. The authorities are never replaced here.
pub fn load(state_dir: &Path, name: &str) -> Result<Identity, Fail> {
    let dir = set_dir(state_dir, name);
    let now = OffsetDateTime::now_utc();
    if !dir.exists() {
        create(&dir, name, now).map_err(Fail::Io)?;
    }
    let read = |file: &str| fs::read(dir.join(file)).map_err(|e| Fail::Broken(format!("{file}: {e}")));
    let (root, inter, inter_key) = (read("root.der")?, read("inter.der")?, read("inter.key")?);

    let now_ms = now.unix_timestamp().max(0) as u64 * 1000;
    let stored = fs::read(dir.join("leaf.der")).ok().zip(fs::read(dir.join("leaf.key")).ok()).zip(read_expiry(&dir)).and_then(
        |((leaf, key), expires)| {
            let fresh = now_ms + RENEW_DAYS as u64 * DAY_MS < expires;
            (fresh && verify(&root, &inter, &leaf, name).is_ok()).then(|| server_config(&leaf, &inter, &key).ok().map(|c| (c, expires))).flatten()
        },
    );
    let (config, expires_ms) = match stored {
        Some(s) => s,
        None => {
            let key = KeyPair::try_from(inter_key.as_slice()).map_err(|e| Fail::Broken(format!("inter.key: {e}")))?;
            let (leaf, leaf_key) = new_leaf(name, key, now).map_err(|e| Fail::Io(e.to_string()))?;
            verify(&root, &inter, &leaf, name).map_err(Fail::Broken)?;
            let config = server_config(&leaf, &inter, &leaf_key).map_err(Fail::Broken)?;
            let expires = (now + Days::days(LEAF_DAYS)).unix_timestamp() as u64 * 1000;
            // The date goes last: without it the pair above is not trusted and is made again.
            let _ = fs::remove_file(dir.join("leaf.expires"));
            for (file, data) in [("leaf.der", &leaf[..]), ("leaf.key", &leaf_key[..]), ("leaf.expires", expires.to_string().as_bytes())] {
                write_private(&dir.join(file), data).map_err(|e| Fail::Io(e.to_string()))?;
            }
            (config, expires)
        }
    };
    Ok(Identity { fingerprint: sha256_hex(&root), root, expires_ms, config: Arc::new(config) })
}

/// Forgets the set for `name`: the next [load] makes another, and iPhones must install it.
pub fn reset(state_dir: &Path, name: &str) -> Result<(), String> {
    if !valid_name(name) {
        return Err("invalid name".into());
    }
    match fs::remove_dir_all(set_dir(state_dir, name)) {
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.to_string()),
        _ => Ok(()),
    }
}

/// The root as an iOS configuration profile. Its ids come from the fingerprint, so
/// installing the same root again replaces the profile instead of adding another.
pub fn mobileconfig(name: &str, root: &[u8], fingerprint: &str, portuguese: bool) -> String {
    use base64::Engine;
    let uuid = |at: usize| {
        let h = &fingerprint[at..at + 32];
        format!("{}-{}-{}-{}-{}", &h[..8], &h[8..12], &h[12..16], &h[16..20], &h[20..]).to_uppercase()
    };
    let der = base64::engine::general_purpose::STANDARD.encode(root);
    let h = host(name);
    let about = if portuguese {
        format!("Deixa este aparelho abrir o ii tools em {h}. Vale somente para esse endereço.")
    } else {
        format!("Lets this device open ii tools at {h}. It is valid for that address only.")
    };
    format!(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>PayloadContent</key><array><dict>
<key>PayloadCertificateFileName</key><string>ii-tools-{name}.cer</string>
<key>PayloadContent</key><data>{der}</data>
<key>PayloadDisplayName</key><string>ii tools ({name})</string>
<key>PayloadIdentifier</key><string>dev.ii.tools.ca.{name}.root</string>
<key>PayloadType</key><string>com.apple.security.root</string>
<key>PayloadUUID</key><string>{}</string>
<key>PayloadVersion</key><integer>1</integer>
</dict></array>
<key>PayloadDescription</key><string>{about}</string>
<key>PayloadDisplayName</key><string>ii tools ({name})</string>
<key>PayloadIdentifier</key><string>dev.ii.tools.ca.{name}</string>
<key>PayloadOrganization</key><string>ii tools</string>
<key>PayloadType</key><string>Configuration</string>
<key>PayloadUUID</key><string>{}</string>
<key>PayloadVersion</key><integer>1</integer>
</dict></plist>
"#,
        uuid(0),
        uuid(32),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("ii_webtls_{tag}_{}", crate::random_hex(4)));
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn names() {
        for ok in ["a", "pedro-pc", "pc2", "a".repeat(32).as_str()] {
            assert!(valid_name(ok), "{ok}");
        }
        for bad in ["", "-a", "a-", "A", "a.b", "a b", "ç", "../x", "a".repeat(33).as_str()] {
            assert!(!valid_name(bad), "{bad}");
        }
    }

    #[test]
    fn the_root_key_is_never_stored_and_files_are_private() {
        let d = scratch("files");
        load(&d, "mesa").ok().unwrap();
        let mut files: Vec<_> = fs::read_dir(d.join("webtls/mesa")).unwrap().map(|e| e.unwrap()).collect();
        files.sort_by_key(|e| e.file_name());
        let names: Vec<_> = files.iter().map(|e| e.file_name().into_string().unwrap()).collect();
        assert_eq!(names, ["inter.der", "inter.key", "leaf.der", "leaf.expires", "leaf.key", "root.der"]);
        for f in &files {
            assert_eq!(f.metadata().unwrap().permissions().mode() & 0o777, 0o600);
        }
        for p in ["webtls", "webtls/mesa"] {
            assert_eq!(fs::metadata(d.join(p)).unwrap().permissions().mode() & 0o777, 0o700, "{p}");
        }
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn renewing_keeps_the_root() {
        let d = scratch("renew");
        let a = load(&d, "mesa").ok().unwrap();
        let same = load(&d, "mesa").ok().unwrap();
        assert_eq!(a.expires_ms, same.expires_ms);
        let leaf = fs::read(d.join("webtls/mesa/leaf.der")).unwrap();
        // Near its end, and then gone altogether.
        fs::write(d.join("webtls/mesa/leaf.expires"), (crate::now_ms() + 10 * DAY_MS).to_string()).unwrap();
        let b = load(&d, "mesa").ok().unwrap();
        assert_eq!(a.fingerprint, b.fingerprint);
        assert!(!b.due(crate::now_ms()));
        assert_ne!(leaf, fs::read(d.join("webtls/mesa/leaf.der")).unwrap());
        fs::remove_file(d.join("webtls/mesa/leaf.key")).unwrap();
        assert_eq!(a.fingerprint, load(&d, "mesa").ok().unwrap().fingerprint);
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn a_broken_set_is_reported_and_only_reset_replaces_it() {
        let d = scratch("broken");
        let a = load(&d, "mesa").ok().unwrap();
        fs::write(d.join("webtls/mesa/inter.key"), b"junk").unwrap();
        fs::remove_file(d.join("webtls/mesa/leaf.der")).unwrap();
        assert!(matches!(load(&d, "mesa"), Err(Fail::Broken(_))));
        fs::remove_file(d.join("webtls/mesa/root.der")).unwrap();
        assert!(matches!(load(&d, "mesa"), Err(Fail::Broken(_))));
        assert!(!d.join("webtls/mesa/root.der").exists());
        reset(&d, "mesa").unwrap();
        assert_ne!(a.fingerprint, load(&d, "mesa").ok().unwrap().fingerprint);
        assert!(reset(&d, "../peers").is_err());
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn a_stolen_intermediate_can_not_sign_other_names() {
        let d = scratch("limits");
        load(&d, "mesa").ok().unwrap();
        let f = |n: &str| fs::read(d.join("webtls/mesa").join(n)).unwrap();
        let (root, inter) = (f("root.der"), f("inter.der"));
        for san in [
            SanType::DnsName("bank.example".try_into().unwrap()),
            SanType::DnsName("outra.local".try_into().unwrap()),
            SanType::IpAddress("192.168.1.10".parse().unwrap()),
        ] {
            let target = match &san {
                SanType::IpAddress(ip) => ServerName::from(*ip),
                SanType::DnsName(n) => ServerName::try_from(n.as_str().to_string()).unwrap(),
                _ => unreachable!(),
            };
            let now = OffsetDateTime::now_utc();
            let mut p = CertificateParams::default();
            p.subject_alt_names = vec![san];
            p.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];
            p.not_before = now - Days::days(1);
            p.not_after = now + Days::days(30);
            let key = KeyPair::generate().unwrap();
            let stolen = KeyPair::try_from(f("inter.key").as_slice()).unwrap();
            let forged = p.signed_by(&key, &Issuer::new(intermediate("mesa", now), stolen)).unwrap();
            let mut roots = rustls::RootCertStore::empty();
            roots.add(CertificateDer::from(root.clone())).unwrap();
            let v = rustls::client::WebPkiServerVerifier::builder_with_provider(Arc::new(roots), Arc::new(rustls::crypto::ring::default_provider()))
                .build()
                .unwrap();
            let r = v.verify_server_cert(forged.der(), &[CertificateDer::from(inter.clone())], &target, &[], UnixTime::now());
            let e = format!("{:?}", r.unwrap_err());
            assert!(e.contains("NameConstraint"), "{e}");
        }
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn profile_has_stable_ids() {
        let fp = "ab".repeat(32);
        let a = mobileconfig("mesa", b"der", &fp, false);
        assert_eq!(a, mobileconfig("mesa", b"der", &fp, false));
        assert!(a.contains("ABABABAB-ABAB-ABAB-ABAB-ABABABABABAB") && a.contains("com.apple.security.root"));
        assert!(mobileconfig("mesa", b"der", &fp, true).contains("somente"));
    }
}
