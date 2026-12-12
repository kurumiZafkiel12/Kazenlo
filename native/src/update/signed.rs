use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use ring::signature::{ED25519, UnparsedPublicKey};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    payload: String,
    signature: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Metadata {
    pub version: String,
    pub sha256: String,
    pub archive_sha256: String,
    pub url: String,
    issued_at: u64,
    min_client: String,
    channel: String,
}
pub(super) fn key() -> Option<&'static str> {
    option_env!("KAZENLO_UPDATE_KEY").filter(|k| !k.is_empty())
}
pub(super) fn verify(
    data: &[u8],
    key: &str,
    current: &str,
    expected: &str,
) -> Result<Metadata, String> {
    let envelope: Envelope = serde_json::from_slice(data).map_err(|_| "更新清单格式无效")?;
    let decode = |s: &str| STANDARD.decode(s).map_err(|_| "更新清单编码错误");
    let bytes = decode(&envelope.payload)?;
    UnparsedPublicKey::new(&ED25519, decode(key)?)
        .verify(&bytes, &decode(&envelope.signature)?)
        .map_err(|_| "更新清单签名无效")?;
    let m: Metadata = serde_json::from_slice(&bytes).map_err(|_| "更新清单字段无效")?;
    let parse = |s: &str| version(s).ok_or("版本格式无效");
    if m.version != expected
        || parse(&m.version)? <= parse(current)?
        || parse(&m.version)? <= [0, 1, 8]
    {
        return Err("禁止内核降级或重复安装".into());
    }
    if parse(&m.min_client)? > parse(env!("CARGO_PKG_VERSION"))? {
        return Err(format!("请先升级 Kazenlo 至 {}", m.min_client));
    }
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|_| "系统时钟异常")?
        .as_secs();
    if m.channel != "stable"
        || m.issued_at == 0
        || m.issued_at > now + 300
        || !valid_digest(&m.sha256)
        || !valid_digest(&m.archive_sha256)
        || m.url != format!("{DOWNLOAD}v{expected}/AvenRoute-{expected}-windows-x86_64.zip")
    {
        return Err("更新清单来源、时间或摘要无效".into());
    }
    Ok(m)
}

fn receipt(slot: &Path) -> Option<bool> {
    let name = slot.file_name()?.to_str()?;
    let file = slot.join("update.json");
    if fs::metadata(&file).ok()?.len() > MAX_METADATA as u64 {
        return None;
    }
    let m = verify(&fs::read(file).ok()?, key()?, "0.1.8", name).ok()?;
    Some(
        format!(
            "{:x}",
            Sha256::digest(fs::read(slot.join("AvenRoute.exe")).ok()?)
        ) == m.sha256,
    )
}

// The runner passes a protected absolute UTF-16 slot path after its ACL checks.
#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_signed_slot(path: *const u16, len: usize) -> i32 {
    if path.is_null() || len > 32767 {
        return 0;
    }
    let Ok(path) = String::from_utf16(unsafe { std::slice::from_raw_parts(path, len) }) else {
        return 0;
    };
    i32::from(receipt(Path::new(&path)) == Some(true))
}

#[cfg(test)]
mod tests {
    use super::*;
    use ring::signature::{Ed25519KeyPair, KeyPair};
    #[test]
    fn signed_upgrade() {
        let pair = Ed25519KeyPair::from_seed_unchecked(&[42; 32]).unwrap();
        let key = STANDARD.encode(pair.public_key());
        let seal = |v: &Value| {
            let b = serde_json::to_vec(v).unwrap();
            serde_json::to_vec(
                &json!({"payload":STANDARD.encode(&b),"signature":STANDARD.encode(pair.sign(&b))}),
            )
            .unwrap()
        };
        let mut m = json!({"version":"0.1.9","channel":"stable","issued_at":1700000000,"min_client":"0.1.5",
 "sha256":"a".repeat(64),"archive_sha256":"b".repeat(64),"url":format!("{DOWNLOAD}v0.1.9/AvenRoute-0.1.9-windows-x86_64.zip")});
        let good = seal(&m);
        assert!(verify(&good, &key, "0.1.8", "0.1.9").is_ok());
        assert!(verify(&good, &key, "0.2.0", "0.1.9").is_err());
        for field in m.as_object().unwrap().keys() {
            let mut bad: Value = serde_json::from_slice(&good).unwrap();
            let mut altered = m.clone();
            altered[field] = json!("tampered");
            bad["payload"] = json!(STANDARD.encode(serde_json::to_vec(&altered).unwrap()));
            assert!(
                verify(&serde_json::to_vec(&bad).unwrap(), &key, "0.1.8", "0.1.9")
                    .err()
                    .unwrap()
                    .contains("签名")
            );
        }
        m["min_client"] = json!("0.2.0");
        assert!(
            verify(&seal(&m), &key, "0.1.8", "0.1.9")
                .err()
                .unwrap()
                .contains("升级")
        );
        println!("PASS Ed25519 0.1.8 -> 0.1.9 metadata, 7 mutations, downgrade, min_client");
    }
}
