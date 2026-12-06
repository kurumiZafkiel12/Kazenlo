mod dialog;
mod http;
mod update;

use ipnet::IpNet;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::ffi::{CStr, CString, c_char};
use std::net::{SocketAddr, TcpListener};
use std::panic::catch_unwind;
use std::sync::OnceLock;
use windows_sys::Win32::Foundation::{CloseHandle, WAIT_TIMEOUT};
use windows_sys::Win32::System::JobObjects::*;
use windows_sys::Win32::System::Threading::{
    GetCurrentProcess, OpenProcess, PROCESS_SYNCHRONIZE, WaitForSingleObject,
};

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Action {
    Direct,
    Reject,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "match", rename_all = "snake_case", deny_unknown_fields)]
enum Rule {
    Domain { value: String, action: Action },
    DomainSuffix { value: String, action: Action },
    IpCidr { value: IpNet, action: Action },
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Config {
    socks5: SocketAddr,
    http_connect: SocketAddr,
    default_action: Action,
    #[serde(default)]
    rules: Vec<Rule>,
}

fn valid_domain(value: &str) -> bool {
    let value = value.strip_suffix('.').unwrap_or(value);
    value.len() <= 253
        && value.split('.').all(|label| {
            (1..=63).contains(&label.len())
                && !label.starts_with('-')
                && !label.ends_with('-')
                && label
                    .bytes()
                    .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-')
        })
}

fn parse(text: &str) -> Result<Value, String> {
    let config: Config = toml::from_str(text).map_err(|error| error.to_string())?;
    if !config.socks5.ip().is_loopback() || !config.http_connect.ip().is_loopback() {
        return Err("SOCKS5 和 HTTP CONNECT 必须使用本机回环地址。".into());
    }
    if config.socks5 == config.http_connect && config.socks5.port() != 0 {
        return Err("SOCKS5 和 HTTP CONNECT 需要使用不同端口。".into());
    }
    for (index, rule) in config.rules.iter().enumerate() {
        match rule {
            Rule::Domain { value, .. } | Rule::DomainSuffix { value, .. }
                if !valid_domain(value) =>
            {
                return Err(format!(
                    "第 {} 条规则包含无效域名。请使用 ASCII 或 Punycode。",
                    index + 1
                ));
            }
            _ => {}
        }
    }
    serde_json::to_value(config).map_err(|error| error.to_string())
}

unsafe fn json_call(
    input: *const c_char,
    callback: impl FnOnce(&str) -> Result<Value, String> + std::panic::UnwindSafe,
) -> *mut c_char {
    let result = catch_unwind(|| {
        if input.is_null() {
            return Err("缺少参数。".into());
        }
        let input = unsafe { CStr::from_ptr(input) };
        callback(input.to_str().map_err(|error| error.to_string())?)
    })
    .unwrap_or_else(|_| Err("Rust 模块执行失败。".into()));
    let envelope = match result {
        Ok(value) => json!({"value": value}),
        Err(error) => json!({"error": error}),
    };
    CString::new(envelope.to_string()).unwrap().into_raw()
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_parse(input: *const c_char) -> *mut c_char {
    unsafe { json_call(input, parse) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_release(input: *const c_char) -> *mut c_char {
    unsafe { json_call(input, update::stage) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_port(input: *const c_char) -> *mut c_char {
    unsafe {
        json_call(input, |endpoint| {
            let endpoint = endpoint
                .parse::<SocketAddr>()
                .map_err(|error| error.to_string())?;
            let error = TcpListener::bind(endpoint)
                .err()
                .and_then(|error| error.raw_os_error());
            Ok(json!({"error_code": error}))
        })
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_dialog(input: *const c_char) -> *mut c_char {
    unsafe { json_call(input, dialog::choose) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kazenlo_free(value: *mut c_char) {
    if !value.is_null() {
        unsafe { drop(CString::from_raw(value)) };
    }
}

#[unsafe(no_mangle)]
extern "C" fn kazenlo_alive(pid: u32) -> i32 {
    let process = unsafe { OpenProcess(PROCESS_SYNCHRONIZE, 0, pid) };
    if process.is_null() {
        return 0;
    }
    let alive = unsafe { WaitForSingleObject(process, 0) == WAIT_TIMEOUT };
    unsafe { CloseHandle(process) };
    i32::from(alive)
}

// The host owns the only job handle. Children inherit membership, and Windows
// closes the handle and terminates them even if the host is force-terminated.
#[unsafe(no_mangle)]
extern "C" fn kazenlo_install_job() -> i32 {
    static JOB: OnceLock<i32> = OnceLock::new();
    *JOB.get_or_init(|| unsafe {
        let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
        if job.is_null() {
            return std::io::Error::last_os_error().raw_os_error().unwrap_or(1);
        }
        let mut info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        let configured = SetInformationJobObject(
            job,
            JobObjectExtendedLimitInformation,
            (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
            std::mem::size_of_val(&info) as u32,
        );
        if configured == 0 || AssignProcessToJobObject(job, GetCurrentProcess()) == 0 {
            let error = std::io::Error::last_os_error().raw_os_error().unwrap_or(1);
            CloseHandle(job);
            return error;
        }
        0
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_real_example_and_preserves_rule_order() {
        let text = include_str!("../../vendor/avenroute.example.toml");
        let validated = parse(text).unwrap();
        assert_eq!(validated["rules"][0]["match"], "domain_suffix");
        assert_eq!(validated["rules"][1]["match"], "ip_cidr");
    }

    #[test]
    fn rejects_invalid_domain_cidr_and_nonlocal_listeners() {
        let text = include_str!("../../vendor/avenroute.example.toml");
        assert!(parse(&text.replace("example.invalid", "-bad.invalid")).is_err());
        assert!(parse(&text.replace("192.0.2.0/24", "192.0.2.0/80")).is_err());
        assert!(parse(&text.replace("127.0.0.1:1080", "0.0.0.0:1080")).is_err());
    }
}
