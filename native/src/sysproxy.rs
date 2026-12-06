use serde::Deserialize;
use serde_json::{Value, json};
use std::ptr::{null, null_mut};
use windows_sys::Win32::Networking::WinInet::{
    INTERNET_OPTION_REFRESH, INTERNET_OPTION_SETTINGS_CHANGED, InternetSetOptionW,
};
use windows_sys::Win32::System::Registry::{
    HKEY, HKEY_CURRENT_USER, KEY_SET_VALUE, REG_DWORD, REG_SZ, RegCloseKey, RegOpenKeyExW,
    RegSetValueExW,
};

const INTERNET_SETTINGS: &str = "Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
const PROXY_BYPASS: &str =
    "localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>";

#[derive(Deserialize)]
struct SysProxyRequest {
    enable: bool,
    server: Option<String>,
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(Some(0)).collect()
}

pub fn apply(input: &str) -> Result<Value, String> {
    let req: SysProxyRequest = serde_json::from_str(input).map_err(|e| e.to_string())?;
    let mut hkey: HKEY = null_mut();
    let subkey = wide(INTERNET_SETTINGS);
    let status = unsafe { RegOpenKeyExW(HKEY_CURRENT_USER, subkey.as_ptr(), 0, KEY_SET_VALUE, &mut hkey) };
    if status != 0 {
        return Err(format!("无法打开 Windows Internet Settings 注册表项（{status}）。"));
    }

    let enable_val: u32 = if req.enable { 1 } else { 0 };
    let res = unsafe {
        let mut err = RegSetValueExW(
            hkey,
            wide("ProxyEnable").as_ptr(),
            0,
            REG_DWORD,
            (&enable_val as *const u32).cast(),
            4,
        );
        if err == 0 && req.enable {
            let server = req.server.as_deref().unwrap_or("127.0.0.1:7890");
            let server_w = wide(server);
            err = RegSetValueExW(
                hkey,
                wide("ProxyServer").as_ptr(),
                0,
                REG_SZ,
                server_w.as_ptr().cast(),
                (server_w.len() * 2) as u32,
            );
            if err == 0 {
                let bypass_w = wide(PROXY_BYPASS);
                err = RegSetValueExW(
                    hkey,
                    wide("ProxyOverride").as_ptr(),
                    0,
                    REG_SZ,
                    bypass_w.as_ptr().cast(),
                    (bypass_w.len() * 2) as u32,
                );
            }
        }
        RegCloseKey(hkey);
        err
    };

    if res != 0 {
        return Err(format!("写入系统代理注册表失败（{res}）。"));
    }

    unsafe {
        InternetSetOptionW(null(), INTERNET_OPTION_SETTINGS_CHANGED, null(), 0);
        InternetSetOptionW(null(), INTERNET_OPTION_REFRESH, null(), 0);
    }

    Ok(json!({ "enabled": req.enable, "server": req.server }))
}
