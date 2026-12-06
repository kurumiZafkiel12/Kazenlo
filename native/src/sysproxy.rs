use serde::Deserialize;
use serde_json::{Value, json};
use std::ptr::{null, null_mut};
use std::sync::{Mutex, OnceLock};
use windows_sys::Win32::Foundation::ERROR_FILE_NOT_FOUND;
use windows_sys::Win32::Networking::WinInet::{
    INTERNET_OPTION_REFRESH, INTERNET_OPTION_SETTINGS_CHANGED, InternetSetOptionW,
};
use windows_sys::Win32::System::Registry::{
    HKEY, HKEY_CURRENT_USER, KEY_QUERY_VALUE, KEY_SET_VALUE, REG_DWORD, REG_SZ, RegCloseKey,
    RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW,
};

const INTERNET_SETTINGS: &str = "Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
const PROXY_BYPASS: &str =
    "localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>";

#[derive(Deserialize)]
struct SysProxyRequest {
    enable: bool,
    server: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct ProxySnapshot {
    enable: Option<u32>,
    server: Option<String>,
    override_list: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct SavedSysProxy {
    original: ProxySnapshot,
    owned_server: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum RestoreAction {
    Restore(ProxySnapshot),
    SkipExternalChange,
    DisableOnly,
}

fn saved_state() -> &'static Mutex<Option<SavedSysProxy>> {
    static STATE: OnceLock<Mutex<Option<SavedSysProxy>>> = OnceLock::new();
    STATE.get_or_init(|| Mutex::new(None))
}

fn compute_restore_action(
    saved: Option<&SavedSysProxy>,
    current_server: Option<&str>,
) -> RestoreAction {
    match saved {
        Some(prev) => {
            if current_server == Some(prev.owned_server.as_str()) {
                RestoreAction::Restore(prev.original.clone())
            } else {
                RestoreAction::SkipExternalChange
            }
        }
        None => RestoreAction::DisableOnly,
    }
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(Some(0)).collect()
}

unsafe fn read_reg_dword(hkey: HKEY, name: &str) -> Option<u32> {
    let mut val: u32 = 0;
    let mut size: u32 = 4;
    let mut kind: u32 = 0;
    let name_w = wide(name);
    let err = unsafe {
        RegQueryValueExW(
            hkey,
            name_w.as_ptr(),
            null_mut(),
            &mut kind,
            (&mut val as *mut u32).cast(),
            &mut size,
        )
    };
    if err == 0 && kind == REG_DWORD {
        Some(val)
    } else {
        None
    }
}

unsafe fn read_reg_string(hkey: HKEY, name: &str) -> Option<String> {
    let name_w = wide(name);
    let mut kind: u32 = 0;
    let mut size: u32 = 0;
    let err = unsafe {
        RegQueryValueExW(
            hkey,
            name_w.as_ptr(),
            null_mut(),
            &mut kind,
            null_mut(),
            &mut size,
        )
    };
    if err != 0 || kind != REG_SZ || size == 0 {
        return None;
    }
    let mut buf = vec![0u16; (size as usize).div_ceil(2)];
    let err = unsafe {
        RegQueryValueExW(
            hkey,
            name_w.as_ptr(),
            null_mut(),
            &mut kind,
            buf.as_mut_ptr().cast(),
            &mut size,
        )
    };
    if err != 0 || kind != REG_SZ {
        return None;
    }
    let len = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
    Some(String::from_utf16_lossy(&buf[..len]))
}

unsafe fn read_snapshot(hkey: HKEY) -> ProxySnapshot {
    ProxySnapshot {
        enable: unsafe { read_reg_dword(hkey, "ProxyEnable") },
        server: unsafe { read_reg_string(hkey, "ProxyServer") },
        override_list: unsafe { read_reg_string(hkey, "ProxyOverride") },
    }
}

unsafe fn write_reg_dword(hkey: HKEY, name: &str, value: u32) -> u32 {
    let name_w = wide(name);
    unsafe {
        RegSetValueExW(
            hkey,
            name_w.as_ptr(),
            0,
            REG_DWORD,
            (&value as *const u32).cast(),
            4,
        )
    }
}

unsafe fn write_reg_string(hkey: HKEY, name: &str, value: &str) -> u32 {
    let name_w = wide(name);
    let val_w = wide(value);
    unsafe {
        RegSetValueExW(
            hkey,
            name_w.as_ptr(),
            0,
            REG_SZ,
            val_w.as_ptr().cast(),
            (val_w.len() * 2) as u32,
        )
    }
}

unsafe fn delete_reg_value(hkey: HKEY, name: &str) -> u32 {
    let name_w = wide(name);
    let err = unsafe { RegDeleteValueW(hkey, name_w.as_ptr()) };
    if err == ERROR_FILE_NOT_FOUND { 0 } else { err }
}

pub fn apply(input: &str) -> Result<Value, String> {
    let req: SysProxyRequest = serde_json::from_str(input).map_err(|e| e.to_string())?;
    let mut hkey: HKEY = null_mut();
    let subkey = wide(INTERNET_SETTINGS);
    let status = unsafe {
        RegOpenKeyExW(
            HKEY_CURRENT_USER,
            subkey.as_ptr(),
            0,
            KEY_QUERY_VALUE | KEY_SET_VALUE,
            &mut hkey,
        )
    };
    if status != 0 {
        return Err(format!(
            "无法打开 Windows Internet Settings 注册表项（{status}）。"
        ));
    }

    let mut restored = false;
    let mut skipped_external = false;
    let res = if req.enable {
        let server = req.server.as_deref().unwrap_or("127.0.0.1:7890");
        let mut guard = saved_state().lock().unwrap_or_else(|e| e.into_inner());
        if let Some(existing) = guard.as_mut() {
            existing.owned_server = server.to_owned();
        } else {
            let snapshot = unsafe { read_snapshot(hkey) };
            *guard = Some(SavedSysProxy {
                original: snapshot,
                owned_server: server.to_owned(),
            });
        }
        drop(guard);

        unsafe {
            let mut err = write_reg_dword(hkey, "ProxyEnable", 1);
            if err == 0 {
                err = write_reg_string(hkey, "ProxyServer", server);
            }
            if err == 0 {
                err = write_reg_string(hkey, "ProxyOverride", PROXY_BYPASS);
            }
            err
        }
    } else {
        let saved = saved_state()
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take();
        let current_server = unsafe { read_reg_string(hkey, "ProxyServer") };
        match compute_restore_action(saved.as_ref(), current_server.as_deref()) {
            RestoreAction::Restore(orig) => {
                restored = true;
                unsafe {
                    let mut err = write_reg_dword(hkey, "ProxyEnable", orig.enable.unwrap_or(0));
                    if err == 0 {
                        err = match orig.server.as_deref() {
                            Some(s) => write_reg_string(hkey, "ProxyServer", s),
                            None => delete_reg_value(hkey, "ProxyServer"),
                        };
                    }
                    if err == 0 {
                        err = match orig.override_list.as_deref() {
                            Some(o) => write_reg_string(hkey, "ProxyOverride", o),
                            None => delete_reg_value(hkey, "ProxyOverride"),
                        };
                    }
                    err
                }
            }
            RestoreAction::SkipExternalChange => {
                skipped_external = true;
                0
            }
            RestoreAction::DisableOnly => unsafe { write_reg_dword(hkey, "ProxyEnable", 0) },
        }
    };

    unsafe {
        RegCloseKey(hkey);
    }

    if res != 0 {
        return Err(format!("写入系统代理注册表失败（{res}）。"));
    }

    if !skipped_external {
        unsafe {
            InternetSetOptionW(null(), INTERNET_OPTION_SETTINGS_CHANGED, null(), 0);
            InternetSetOptionW(null(), INTERNET_OPTION_REFRESH, null(), 0);
        }
    }

    Ok(json!({
        "enabled": req.enable,
        "server": req.server,
        "restored": restored,
        "skipped_external": skipped_external,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restores_original_proxy_only_when_still_owned_by_kazenlo() {
        let orig = ProxySnapshot {
            enable: Some(1),
            server: Some("127.0.0.1:10809".into()),
            override_list: Some("localhost;<local>".into()),
        };
        let saved = SavedSysProxy {
            original: orig.clone(),
            owned_server: "127.0.0.1:7890".into(),
        };

        // Still owned by Kazenlo -> restore original values
        assert_eq!(
            compute_restore_action(Some(&saved), Some("127.0.0.1:7890")),
            RestoreAction::Restore(orig)
        );

        // Modified externally by another proxy app -> do not clobber
        assert_eq!(
            compute_restore_action(Some(&saved), Some("127.0.0.1:9999")),
            RestoreAction::SkipExternalChange
        );

        // Never enabled in this session -> disable only
        assert_eq!(
            compute_restore_action(None, Some("127.0.0.1:7890")),
            RestoreAction::DisableOnly
        );
    }
}
