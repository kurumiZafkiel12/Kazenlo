use serde::Deserialize;
use serde_json::{Value, json};
use serde_yaml::Value as Yaml;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::net::{Ipv4Addr, SocketAddrV4, TcpListener};
use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::Path;

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum StorageRequest {
    Directory { path: String },
    Protect { path: String },
    Write { path: String, text: String },
}

pub(crate) fn storage(input: &str) -> Result<Value, String> {
    let request = serde_json::from_str(input).map_err(|error| error.to_string())?;
    match request {
        StorageRequest::Directory { path } => private_directory(Path::new(&path)),
        StorageRequest::Protect { path } => protect_file(Path::new(&path)),
        StorageRequest::Write { path, text } => private_write(Path::new(&path), &text),
    }
    .map_err(|error| format!("无法保护本地配置：{error}"))?;
    Ok(json!({}))
}

fn private_directory(path: &Path) -> io::Result<()> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent)?;
    }
    match DirBuilder::new().mode(0o700).create(path) {
        Ok(()) => {}
        Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
        Err(error) => return Err(error),
    }
    let dir = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_DIRECTORY)
        .open(path)?;
    if dir.metadata()?.uid() != unsafe { libc::geteuid() } {
        return Err(io::Error::other(
            "data directory must belong to the current user",
        ));
    }
    dir.set_permissions(fs::Permissions::from_mode(0o700))
}

fn protect_file(path: &Path) -> io::Result<()> {
    let file = match OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
    {
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
        result => result?,
    };
    let metadata = file.metadata()?;
    if !metadata.is_file() || metadata.uid() != unsafe { libc::geteuid() } || metadata.nlink() != 1
    {
        return Err(io::Error::other(
            "expected a private, user-owned regular file",
        ));
    }
    file.set_permissions(fs::Permissions::from_mode(0o600))
}

fn private_write(path: &Path, text: &str) -> io::Result<()> {
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?;
    let result = file
        .write_all(text.as_bytes())
        .and_then(|_| file.sync_all());
    if result.is_err() {
        let _ = fs::remove_file(path);
    }
    result
}

pub(crate) fn launch_yaml(input: &str) -> Result<Value, String> {
    #[derive(Deserialize)]
    struct Request {
        text: String,
        secret: String,
    }
    let req: Request = serde_json::from_str(input).map_err(|error| error.to_string())?;
    let source = req.text.trim_start_matches('\u{feff}');
    let mut doc: Yaml =
        serde_yaml::from_str(source).map_err(|error| format!("YAML 解析失败：{error}"))?;
    doc.apply_merge()
        .map_err(|error| format!("YAML 合并失败：{error}"))?;
    let map = doc.as_mapping_mut().ok_or("YAML 顶层必须是映射。")?;
    map.insert("allow-lan".into(), false.into());
    map.insert("bind-address".into(), "127.0.0.1".into());
    map.insert("tun".into(), Yaml::Mapping(Default::default()));
    // Keep resolver settings; desktop does not need a DNS listener (which may
    // otherwise require a privileged port or a TUN device for fake IPs).
    if let Some(dns) = map.get_mut("dns").and_then(Yaml::as_mapping_mut) {
        dns.remove("listen");
    }
    // Let the kernel select a free, loopback-only controller port atomically.
    map.insert("external-controller".into(), "127.0.0.1:0".into());
    map.insert("secret".into(), req.secret.into());
    if ["mixed-port", "socks-port", "port"]
        .iter()
        .all(|key| map.get(*key).is_none_or(Yaml::is_null))
    {
        map.insert("mixed-port".into(), 7890.into());
    }
    let mut adjusted_mixed_port = None;
    if let Some(port) = map.get("mixed-port").and_then(|value| {
        value
            .as_u64()
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                value
                    .as_str()
                    .and_then(|text| text.trim().parse::<u16>().ok())
            })
    }) && port > 0
        && let Err(error) = TcpListener::bind(SocketAddrV4::new(Ipv4Addr::LOCALHOST, port))
        && matches!(
            error.kind(),
            io::ErrorKind::AddrInUse | io::ErrorKind::PermissionDenied
        )
    {
        map.insert("mixed-port".into(), 0.into());
        adjusted_mixed_port = Some(port);
    }
    let yaml = serde_yaml::to_string(&doc).map_err(|error| error.to_string())?;
    Ok(json!({"yaml": yaml, "adjusted_mixed_port": adjusted_mixed_port}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn launch_policy_overrides_merged_and_quoted_runtime_keys() {
        let source = "---\n<<: &settings {allow-lan: true, bind-address: '*', tun: {enable: true}}\n\
                      'external-controller': '0.0.0.0:9090'\nsecret: old\n'mixed-port': 0\n\
                      dns: {enable: true, listen: '127.0.0.1:53', nameserver: [system]}\n\
                      rules: ['MATCH,DIRECT']\n";
        let result =
            launch_yaml(&json!({"text": source, "secret": "generated"}).to_string()).unwrap();
        let actual: Yaml = serde_yaml::from_str(result["yaml"].as_str().unwrap()).unwrap();
        assert_eq!(actual["allow-lan"], Yaml::Bool(false));
        assert_eq!(actual["bind-address"], Yaml::String("127.0.0.1".into()));
        assert!(actual["tun"].as_mapping().unwrap().is_empty());
        assert_eq!(actual["mixed-port"].as_u64(), Some(0));
        assert_eq!(actual["external-controller"].as_str(), Some("127.0.0.1:0"));
        assert_eq!(actual["secret"].as_str(), Some("generated"));
        assert!(actual["dns"].get("listen").is_none());
        assert_eq!(actual["dns"]["nameserver"][0].as_str(), Some("system"));
        assert_eq!(actual["rules"][0].as_str(), Some("MATCH,DIRECT"));
    }
}
