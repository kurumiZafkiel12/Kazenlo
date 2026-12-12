mod signed;
use crate::http;
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{Read, Write};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const RELEASE: &str = "https://api.github.com/repos/kurumiZafkiel12/AvenRoute/releases/latest";
const DOWNLOAD: &str = "https://github.com/kurumiZafkiel12/AvenRoute/releases/download/";
const PUBLIC_LATEST: &str = "https://github.com/kurumiZafkiel12/AvenRoute/releases/latest";
const TAG_PAGE: &str = "https://github.com/kurumiZafkiel12/AvenRoute/releases/tag/";
const EXPANDED_ASSETS: &str =
    "https://github.com/kurumiZafkiel12/AvenRoute/releases/expanded_assets/";
const MAX_METADATA: usize = 1_048_576;
const MAX_BYTES: usize = 32 * 1024 * 1024;
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[derive(Deserialize)]
struct Request {
    version: String,
    directory: PathBuf,
}

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
    browser_download_url: String,
    digest: Option<String>,
    size: usize,
}

fn version(raw: &str) -> Option<[u32; 3]> {
    let parts = raw
        .split('.')
        .map(|part| {
            if part.bytes().all(|byte| byte.is_ascii_digit()) {
                part.parse().ok()
            } else {
                None
            }
        })
        .collect::<Option<Vec<_>>>()?;
    parts.try_into().ok()
}

pub fn stage(input: &str) -> Result<Value, String> {
    fetch(serde_json::from_str(input).map_err(|error| error.to_string())?)
        .map_err(|error| error.to_string())
}

fn candidate_filenames(latest: &str) -> [String; 4] {
    [
        format!("AvenRoute-{latest}-windows-x86_64.zip"),
        format!("AvenRoute-{latest}-windows-x64.zip"),
        format!("avenroute-{latest}-windows-x86_64.zip"),
        format!("avenroute-{latest}-windows-x64.zip"),
    ]
}

fn core_digest(manifest: &Value) -> Option<&str> {
    let files = manifest.get("files")?;
    files.get("AvenRoute.exe").or_else(|| files.get("avenroute.exe"))?
        .as_str().filter(|s| valid_digest(s))
}

fn fetch(request: Request) -> Result<Value, Box<dyn std::error::Error>> {
    let manifest: Value = serde_json::from_slice(&fs::read(request.directory.parent()
        .ok_or("缺少内核目录")?.join("kernel-manifest.json"))?)?;
    let digest = core_digest(&manifest).ok_or("内核清单缺少可执行文件摘要")?;
    if !format!("{:x}", Sha256::digest(fs::read(request.directory.join("AvenRoute.exe"))?)).eq_ignore_ascii_case(digest) {
        return Err("受保护的内核摘要不符。".into());
    }
    let release = http::get(RELEASE, true, MAX_METADATA)
        .and_then(http::Response::ok)
        .ok()
        .and_then(|body| serde_json::from_slice::<Release>(&body).ok());
    let tag = if let Some(release) = &release {
        release.tag_name.clone()
    } else {
        let page = http::get(PUBLIC_LATEST, false, 0)?;
        page.location
            .as_deref()
            .and_then(|url| url.strip_prefix(TAG_PAGE))
            .ok_or_else(|| format!("GitHub 发布页没有返回版本标签（HTTP {}）。", page.code))?
            .to_owned()
    };
    let latest = tag.strip_prefix('v').ok_or("发布标签缺少 v 前缀。")?;
    let latest_version = version(latest).ok_or("发布标签需要三段数字版本号。")?;
    let installed = version(&request.version).ok_or("本地版本号无效。")?;
    if latest_version <= installed {
        return Ok(json!({"version": latest, "available": false}));
    }
    if let Some(key)=signed::key(){
        let r=http::get(&format!("{DOWNLOAD}{tag}/update.json"),true,MAX_METADATA)?;
        if r.code!=404 {
            let data=r.ok()?;
            let metadata=signed::verify(&data,key,&request.version,latest)?;
            let archive=http::get(&metadata.url,true,MAX_BYTES)?.ok()?;
            let size=archive.len();
            let staged=stage_verified(archive,size,&metadata.archive_sha256,&request.directory,latest,&metadata.sha256)?;
            let slot=request.directory.join(latest);
            let temp=slot.join(format!("receipt-{}.tmp",std::process::id()));
            let mut file=fs::File::create_new(&temp)?;
            file.write_all(&data)?;
            file.sync_all()?;
            drop(file);
            fs::rename(temp,slot.join("update.json"))?;
            if fs::read(slot.join("update.json"))?!=data{return Err("更新清单落盘验证失败".into())}
            return Ok(staged)
        }
    }
    // A server-supplied digest cannot extend the embedded release allowlist.
    let pinned = option_env!("KAZENLO_APPROVED").unwrap_or("")
        .split(',').filter_map(|s| s.split_once('='))
        .find(|(v, hash)| *v == latest && valid_digest(hash))
        .ok_or("新版本未在客户端清单中登记，请更新已签名的客户端。")?.1;
    let candidates = candidate_filenames(latest);
    let (url, expected, size) = if let Some(release) = &release {
        let asset = release
            .assets
            .iter()
            .find(|asset| candidates.iter().any(|c| c == &asset.name))
            .ok_or("发布页缺少匹配的 Windows x64 便携包。")?;
        let expected_url = format!("{DOWNLOAD}{tag}/{}", asset.name);
        if !asset
            .browser_download_url
            .eq_ignore_ascii_case(&expected_url)
            || asset.size == 0
            || asset.size > MAX_BYTES
        {
            return Err("发布附件地址或大小无效。".into());
        }
        let expected = asset
            .digest
            .as_deref()
            .and_then(|value| value.strip_prefix("sha256:"))
            .filter(|digest| valid_digest(digest))
            .ok_or("GitHub 发布附件缺少 SHA-256。")?;
        (
            asset.browser_download_url.clone(),
            expected.to_owned(),
            Some(asset.size),
        )
    } else {
        let page = http::get(&format!("{EXPANDED_ASSETS}{tag}"), true, MAX_METADATA)?.ok()?;
        let html = String::from_utf8(page)?;
        let mut found = None;
        for name in &candidates {
            let candidate_url = format!("{DOWNLOAD}{tag}/{name}");
            let path = candidate_url.strip_prefix("https://github.com").unwrap();
            if let Some(digest) = asset_page_digest(&html, path) {
                found = Some((candidate_url, digest.to_owned(), None));
                break;
            }
        }
        found.ok_or("GitHub 发布页缺少匹配的 Windows x64 附件或 SHA-256。")?
    };
    let archive = http::get(&url, true, MAX_BYTES)?.ok()?;
    let size = size.unwrap_or(archive.len());
    stage_verified(archive, size, &expected, &request.directory, latest, pinned)
}

fn valid_digest(digest: &str) -> bool {
    digest.len() == 64 && digest.bytes().all(|b| b.is_ascii_hexdigit())
}

fn asset_page_digest<'a>(html: &'a str, path: &str) -> Option<&'a str> {
    let (_, rest) = html.split_once(&format!("href=\"{path}\""))?;
    let (row, _) = rest.split_once("</li>")?;
    let (_, sha) = row.split_once("sha256:")?;
    sha.get(..64).filter(|digest| valid_digest(digest))
}

fn stage_verified(
    archive: Vec<u8>,
    size: usize,
    expected: &str,
    directory: &Path,
    latest: &str,
    pinned: &str,
) -> Result<Value, Box<dyn std::error::Error>> {
    if archive.len() != size || format!("{:x}", Sha256::digest(&archive)) != expected {
        return Err("内核下载的 SHA-256 或文件大小校验失败。".into());
    }

    let slot = directory.join(latest);
    match fs::create_dir(&slot) {
        Ok(()) => (),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
            use std::os::windows::fs::MetadataExt;
            let meta = fs::symlink_metadata(&slot)?;
            if !meta.is_dir() || meta.file_attributes() & 0x400 != 0 {
                return Err("内核更新目录无效。".into());
            }
        }
        Err(e) => return Err(e.into()),
    }
    let temporary_zip = slot.join(format!("download-{}.zip", std::process::id()));
    fs::write(&temporary_zip, archive)?;
    let extracted = extract(&temporary_zip, "AvenRoute.exe")
        .or_else(|_| extract(&temporary_zip, "avenroute.exe"));
    let _ = fs::remove_file(temporary_zip);
    let bytes = extracted?;
    if format!("{:x}", Sha256::digest(&bytes)) != pinned {
        return Err("内核与内置清单不匹配。".into());
    }
    if !is_x64_pe(&bytes) {
        return Err("发布包中的内核不是 Windows x64 可执行文件。".into());
    }
    let path = slot.join("AvenRoute.exe");
    let temporary = slot.join(format!("download-{}.tmp", std::process::id()));
    {
        let mut file = fs::File::create(&temporary)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
    }
    let legacy = fs::read_dir(&slot)?.collect::<Result<Vec<_>, _>>()?.into_iter()
        .find(|f| f.file_name() == "avenroute.exe");
    let backup = slot.join("AvenRoute.exe.legacy");
    if let Some(old) = &legacy {
        if backup.exists() { return Err("内核迁移尚未完成。".into()); }
        fs::rename(old.path(), &backup)?;
    }
    if let Err(error) = fs::rename(&temporary, &path) {
        if let Some(old) = &legacy { fs::rename(&backup, old.path())?; }
        let _ = fs::remove_file(&temporary);
        return Err(error.into());
    }
    if !fs::read_dir(&slot)?.any(|entry|entry.is_ok_and(|e|e.file_name()=="AvenRoute.exe")) || fs::read(&path)? != bytes {
        return Err("落盘内核校验失败。".into());
    }
    if legacy.is_some() { fs::remove_file(backup)?; }
    Ok(json!({"version": latest, "available": true, "path": path}))
}

fn extract(path: &Path, entry: &str) -> Result<Vec<u8>, Box<dyn std::error::Error>> {
    let system = std::env::var_os("SystemRoot").ok_or("缺少 Windows 系统目录。")?;
    let mut child = Command::new(PathBuf::from(system).join("System32").join("tar.exe"))
        .arg("-xOf")
        .arg(path)
        .arg(entry)
        .creation_flags(CREATE_NO_WINDOW)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    let mut bytes = Vec::new();
    let read_result = child
        .stdout
        .take()
        .ok_or("无法读取 ZIP 内容。")?
        .take((MAX_BYTES + 1) as u64)
        .read_to_end(&mut bytes);
    if read_result.is_err() || bytes.len() > MAX_BYTES {
        let _ = child.kill();
    }
    if !child.wait()?.success()
        || read_result.is_err()
        || bytes.is_empty()
        || bytes.len() > MAX_BYTES
    {
        return Err("无法从 ZIP 读取内核，或可执行文件超出大小限制。".into());
    }
    Ok(bytes)
}

fn is_x64_pe(bytes: &[u8]) -> bool {
    if !bytes.starts_with(b"MZ") {
        return false;
    }
    let Some(offset) = bytes.get(60..64) else {
        return false;
    };
    let offset = u32::from_le_bytes(offset.try_into().unwrap()) as usize;
    bytes.get(offset..offset.saturating_add(6)) == Some(b"PE\0\0\x64\x86")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_legacy_manifest_and_prefers_current_key() {
        let mut value=json!({"files":{"avenroute.exe":"a".repeat(64)}});
        assert_eq!(core_digest(&value).unwrap(),"a".repeat(64));
        value["files"]["AvenRoute.exe"]=json!("b".repeat(64));
        assert_eq!(core_digest(&value).unwrap(),"b".repeat(64));
    }

    #[test]
    fn recognizes_only_numeric_release_versions() {
        assert_eq!(version("0.1.2"), Some([0, 1, 2]));
        assert_eq!(version("0.1.2-rc"), None);
        assert_eq!(version("0.+1.2"), None);
        assert_eq!(version("../0.1.2"), None);
    }

    #[test]
    fn verifies_and_extracts_official_windows_archive() {
        let source = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../vendor/AvenRoute-0.1.4-windows-x86_64.zip");
        let archive = fs::read(source).expect("Pinned AvenRoute 0.1.4 archive missing.");
        let directory =
            std::env::temp_dir().join(format!("kazenlo-release-test-{}", std::process::id()));
        let size = archive.len();
        assert!(
            stage_verified(archive.clone(), size, "wrong-digest", &directory, "0.1.4", "invalid").is_err()
        );
        assert!(!directory.exists());
        fs::create_dir(&directory).unwrap();
        assert!(stage_verified(archive.clone(), size, &format!("{:x}", Sha256::digest(&archive)),
            &directory, "0.1.4", "invalid").is_err());
        assert!(!directory.join("0.1.4/AvenRoute.exe").exists());
        for _ in 0..2 {
            let staged = stage_verified(
                archive.clone(),
                size,
                "12236ff149e9f0cb327d1c1ec8c82c8b68eca4d03cba9dfa476700f5b6104050",
                &directory,
                "0.1.4",
                "26488943420000e0a15c43f58050d3c98cbeb6a58dc41bd314eb0491769847d3",
            )
            .unwrap();
            let path = staged["path"].as_str().unwrap();
            assert!(is_x64_pe(&fs::read(path).unwrap()));
            assert!(fs::read_dir(directory.join("0.1.4")).unwrap()
                .any(|entry|entry.unwrap().file_name()=="AvenRoute.exe"));
        }
        fs::remove_dir_all(directory).unwrap();
    }
}
