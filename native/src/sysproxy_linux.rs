use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::ffi::CStr;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::net::{Ipv4Addr, SocketAddrV4};
use std::os::fd::AsRawFd;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

#[path = "sysproxy_gsettings.rs"]
mod gsettings;
use gsettings::Settings;

// Schema index, key name, GVariant type; order is part of the backup format.
const KEYS: [(usize, &CStr, &CStr); 9] = [
    (0, c"mode", c"s"),
    (0, c"ignore-hosts", c"as"),
    (1, c"use-authentication", c"b"),
    (1, c"host", c"s"),
    (1, c"port", c"i"),
    (2, c"host", c"s"),
    (2, c"port", c"i"),
    (3, c"host", c"s"),
    (3, c"port", c"i"),
];
const BYPASS: &str = "['localhost', '127.0.0.0/8', '::1', '*.local', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '169.254.0.0/16', 'fc00::/7', 'fe80::/10']";
const BACKEND: &str = "gnome-gsettings-v1";
const DEFAULT_SERVER: &str = "127.0.0.1:7890";

type Snapshot = [Option<String>; KEYS.len()];

#[derive(Deserialize)]
struct Request {
    action: Option<String>,
    enable: Option<bool>,
    server: Option<String>,
    state_path: Option<PathBuf>,
}

#[derive(Deserialize)]
struct RecoverRequest {
    state_path: PathBuf,
}

#[derive(Serialize, Deserialize)]
struct Backup {
    backend: String,
    original: Snapshot,
    owned: Snapshot,
    // While replacing the port, either the previous or the new transaction
    // can be on disk if the process exits around GSettings apply().
    previous: Option<Snapshot>,
}

struct Lease {
    state_path: PathBuf,
    _file: File,
}

// Serialize FFI mutations within the process, and keep an interprocess lock
// while we own the proxy. The kernel drops it even if the app is killed.
static LEASE: Mutex<Option<Lease>> = Mutex::new(None);

fn ensure_desktop() -> Result<(), String> {
    let desktop = std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default();
    if desktop.split(':').any(|name| {
        [
            "GNOME",
            "GNOME-Classic",
            "Zorin",
            "Zorin OS",
            "Zorin Lite",
            "Zorin OS Lite",
            "zorin-os-lite",
            "XFCE",
        ]
        .iter()
        .any(|supported| name.eq_ignore_ascii_case(supported))
    }) {
        Ok(())
    } else {
        Err(format!(
            "当前 Linux 桌面不支持系统代理（{desktop}）。支持 GNOME、Zorin 和 XFCE。"
        ))
    }
}

fn endpoint(server: &str) -> Result<SocketAddrV4, String> {
    let addr: SocketAddrV4 = server
        .parse()
        .map_err(|_| "GNOME 系统代理需要 127.0.0.1:<端口>。".to_owned())?;
    if *addr.ip() != Ipv4Addr::LOCALHOST || addr.port() == 0 {
        return Err("GNOME 系统代理需要 127.0.0.1 和非零端口。".into());
    }
    Ok(addr)
}

fn desired(addr: SocketAddrV4) -> Snapshot {
    let host = format!("'{}'", addr.ip());
    let port = addr.port().to_string();
    [
        "'manual'", BYPASS, "false", &host, &port, &host, &port, &host, &port,
    ]
    .map(|value| Some(value.to_owned()))
}

fn active(current: &Snapshot, expected: &Snapshot) -> bool {
    // Authentication would prevent the unauthenticated local HTTP listener
    // from working. Ignore-hosts does not determine the proxy endpoint.
    current[0] == expected[0] && current[2..] == expected[2..]
}

fn backup_error(e: impl std::fmt::Display) -> String {
    format!("无法处理 GNOME 系统代理备份：{e}")
}

fn read_backup(path: &Path) -> Result<Option<Backup>, String> {
    let raw = match fs::read(path) {
        Ok(raw) => raw,
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(backup_error(err)),
    };
    let backup: Backup = serde_json::from_slice(&raw).map_err(backup_error)?;
    if backup.backend != BACKEND {
        return Err(backup_error("不支持的备份格式"));
    }
    Ok(Some(backup))
}

fn sidecar(path: &Path, suffix: &str) -> PathBuf {
    let mut name = path.as_os_str().to_os_string();
    name.push(suffix);
    PathBuf::from(name)
}

fn persist(path: &Path, backup: &Backup) -> Result<(), String> {
    let data = serde_json::to_vec(backup).map_err(backup_error)?;
    let temporary = sidecar(path, ".gnome.tmp");
    // The file is private, and the per-backup lease serializes replacement.
    let mut file = OpenOptions::new()
        .write(true)
        .truncate(true)
        .create(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(&temporary)
        .map_err(backup_error)?;
    let result = (|| {
        file.write_all(&data)?;
        file.sync_all()?;
        fs::rename(&temporary, path)?;
        File::open(path.parent().unwrap())?.sync_all()
    })();
    if result.is_err() {
        let _ = fs::remove_file(temporary);
    }
    result.map_err(backup_error)
}

fn clear(path: &Path) -> Result<(), String> {
    fs::remove_file(path).map_err(backup_error)?;
    File::open(path.parent().unwrap())
        .and_then(|dir| dir.sync_all())
        .map_err(backup_error)
}

fn path_for(path: &Path, create: bool) -> Result<PathBuf, String> {
    let name = path.file_name().ok_or_else(|| backup_error("缺少文件名"))?;
    let dir = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    if create {
        fs::create_dir_all(dir).map_err(backup_error)?;
    }
    dir.canonicalize()
        .map(|dir| dir.join(name))
        .map_err(backup_error)
}

fn take_lease(state_path: PathBuf) -> Result<Lease, String> {
    // The lock file is never removed: waiters must always lock the same inode.
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(sidecar(&state_path, ".lock"))
        .map_err(backup_error)?;
    if unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err(format!(
            "无法获取 GNOME 系统代理备份锁；另一个 Kazenlo 实例可能正在使用它：{}",
            io::Error::last_os_error()
        ));
    }
    Ok(Lease {
        state_path,
        _file: file,
    })
}

fn mutate<T>(path: PathBuf, f: impl FnOnce(&Path) -> Result<T, String>) -> Result<T, String> {
    let mut guard = LEASE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(lease) = guard.as_ref() {
        if lease.state_path != path {
            return Err(backup_error("另一个备份路径仍拥有系统代理"));
        }
    } else {
        *guard = Some(take_lease(path.clone())?);
    }
    let result = f(&path);
    // Keep ownership on an uncertain failure so this instance can retry.
    if matches!(path.try_exists(), Ok(false)) {
        *guard = None;
    }
    result
}

#[derive(Debug, PartialEq, Eq)]
enum Restore {
    AlreadyOriginal,
    Owned,
    External,
}

fn restore_action(backup: &Backup, current: &Snapshot) -> Restore {
    if current == &backup.original {
        Restore::AlreadyOriginal
    } else if current == &backup.owned || backup.previous.as_ref() == Some(current) {
        Restore::Owned
    } else {
        Restore::External
    }
}

fn restore(path: &Path) -> Result<(bool, bool), String> {
    let Some(backup) = read_backup(path)? else {
        return Ok((false, false));
    };
    let live = Settings::open(false)?;
    let current = live.snapshot(true);
    match restore_action(&backup, &current) {
        Restore::AlreadyOriginal => {
            clear(path)?;
            Ok((false, false))
        }
        Restore::External => {
            clear(path)?;
            Ok((false, true))
        }
        Restore::Owned => {
            let transaction = Settings::open(true)?;
            transaction.stage(&current, &backup.original)?;
            if live.snapshot(true) != current {
                // No compare-and-swap is available in GSettings. Avoid publishing
                // if an external change is seen just before the transaction.
                clear(path)?;
                return Ok((false, true));
            }
            transaction.publish();
            if live.snapshot(true) != backup.original {
                return Err("无法确认已恢复 GNOME 系统代理；备份已保留。".into());
            }
            clear(path)?;
            Ok((true, false))
        }
    }
}

fn enable(path: &Path, expected: Snapshot) -> Result<(), String> {
    let old = read_backup(path)?;
    let live = Settings::open(false)?;
    let current = live.snapshot(true);
    if old
        .as_ref()
        .is_some_and(|backup| restore_action(backup, &current) == Restore::External)
    {
        return Err("GNOME 系统代理已被其他应用修改；请先关闭 Kazenlo 系统代理。".into());
    }
    let transaction = Settings::open(true)?;
    transaction.stage(&current, &expected)?;
    let original = old
        .as_ref()
        .map_or_else(|| current.clone(), |backup| backup.original.clone());
    let mut backup = Backup {
        backend: BACKEND.into(),
        previous: (current != original && current != expected).then(|| current.clone()),
        original,
        owned: expected,
    };
    persist(path, &backup)?;
    if live.snapshot(true) != current {
        return Err("GNOME 系统代理在开启时被其他应用修改；未应用设置。".into());
    }
    transaction.publish();
    if live.snapshot(true) != backup.owned || !active(&live.snapshot(false), &backup.owned) {
        // If publication did not change dconf, restore the previous journal.
        // If it did, roll back only while the whole transaction is still ours.
        let after = live.snapshot(true);
        if after == backup.owned && after != current {
            let rollback = Settings::open(true)?;
            rollback.stage(&after, &current)?;
            if live.snapshot(true) == after {
                rollback.publish();
            }
        }
        if live.snapshot(true) == current {
            match old {
                Some(old) => persist(path, &old)?,
                None => clear(path)?,
            }
        }
        return Err("无法确认 GNOME 系统代理已生效。请检查 dconf 和会话 D-Bus。".into());
    }
    if backup.previous.take().is_some() {
        // If this cleanup fails, the pending journal is still recoverable.
        // Try the same ownership-checked restore instead of returning an error
        // while leaving a proxy pointed at the new listener.
        if let Err(error) = persist(path, &backup) {
            restore(path).map_err(|restore| format!("{error}；{restore}"))?;
            return Err(error);
        }
    }
    Ok(())
}

fn restore_if_present(path: &Path) -> Result<(bool, bool), String> {
    if !path.try_exists().map_err(backup_error)? {
        return Ok((false, false));
    }
    ensure_desktop()?;
    mutate(path_for(path, false)?, restore)
}

pub fn recover(input: &str) -> Result<Value, String> {
    let req: RecoverRequest = serde_json::from_str(input).map_err(|e| e.to_string())?;
    let (recovered, skipped_external) = restore_if_present(&req.state_path)?;
    Ok(json!({ "recovered": recovered, "skipped_external": skipped_external }))
}

pub fn apply(input: &str) -> Result<Value, String> {
    let req: Request = serde_json::from_str(input).map_err(|e| e.to_string())?;
    ensure_desktop()?;
    match req.action.as_deref() {
        Some("status") => {
            let server = req.server.as_deref().ok_or("查询系统代理需要 server。")?;
            let expected = desired(endpoint(server)?);
            let _guard = LEASE.lock().unwrap_or_else(|e| e.into_inner());
            let current = Settings::open(false)?.snapshot(false);
            return Ok(json!({ "active": active(&current, &expected) }));
        }
        Some(action) => return Err(format!("未支持的系统代理操作：{action}")),
        None => {}
    }
    let enabled = req.enable.ok_or("缺少系统代理 enable 参数。")?;
    let (restored, skipped_external) = if enabled {
        let expected = desired(endpoint(req.server.as_deref().unwrap_or(DEFAULT_SERVER))?);
        let path = req
            .state_path
            .as_deref()
            .ok_or("开启 GNOME 系统代理需要备份路径 state_path。")?;
        mutate(path_for(path, true)?, |path| enable(path, expected))?;
        (false, false)
    } else if let Some(path) = req.state_path {
        restore_if_present(&path)?
    } else {
        return Err("关闭 GNOME 系统代理需要备份路径 state_path。".into());
    };
    Ok(
        json!({ "enabled": enabled, "server": req.server, "restored": restored, "skipped_external": skipped_external }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recovery_accepts_only_original_or_an_owned_transaction() {
        let original = [const { None }; KEYS.len()];
        let previous = desired(endpoint(DEFAULT_SERVER).unwrap());
        let owned = desired(endpoint("127.0.0.1:7891").unwrap());
        let mut backup = Backup {
            backend: BACKEND.into(),
            original,
            owned,
            previous: Some(previous.clone()),
        };
        assert_eq!(
            restore_action(&backup, &backup.original),
            Restore::AlreadyOriginal
        );
        assert_eq!(restore_action(&backup, &backup.owned), Restore::Owned);
        assert_eq!(restore_action(&backup, &previous), Restore::Owned);
        let mut external = backup.owned.clone();
        external[1] = None;
        assert_eq!(restore_action(&backup, &external), Restore::External);
        backup.previous = None;
        assert_eq!(restore_action(&backup, &previous), Restore::External);
    }

    #[test]
    fn status_requires_manual_mode_and_every_expected_endpoint() {
        let expected = desired(endpoint(DEFAULT_SERVER).unwrap());
        assert!(active(&expected, &expected));
        for i in [0, 2, 3, 4, 5, 6, 7, 8] {
            let mut changed = expected.clone();
            changed[i] = None;
            assert!(!active(&changed, &expected), "key index {i}");
        }
        let mut bypass_changed = expected.clone();
        bypass_changed[1] = None;
        assert!(active(&bypass_changed, &expected));
    }

    #[test]
    fn rejects_nonlocal_and_invalid_endpoints() {
        for server in [
            "127.0.0.1:0",
            "127.0.0.1:65536",
            "192.0.2.1:7890",
            "http://127.0.0.1:7890",
            "127.0.0.1",
        ] {
            assert!(endpoint(server).is_err(), "{server}");
        }
    }
}
