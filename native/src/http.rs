use std::ffi::c_void;
use std::io;
use std::ptr::{null, null_mut};
use windows_sys::Win32::Networking::WinHttp::*;

struct Handle(*mut c_void);

impl Handle {
    fn new(handle: *mut c_void) -> io::Result<Self> {
        if handle.is_null() {
            Err(io::Error::last_os_error())
        } else {
            Ok(Self(handle))
        }
    }

    fn set(&self, option: u32, value: u32) -> io::Result<()> {
        win_ok(unsafe { WinHttpSetOption(self.0, option, (&value as *const u32).cast(), 4) })
    }
}

impl Drop for Handle {
    fn drop(&mut self) {
        unsafe { WinHttpCloseHandle(self.0) };
    }
}

pub struct Response {
    pub code: u32,
    pub location: Option<String>,
    pub body: Vec<u8>,
}

impl Response {
    pub fn ok(self) -> io::Result<Vec<u8>> {
        if self.code == 200 {
            return Ok(self.body);
        }
        Err(io::Error::other(format!("GitHub HTTP {}", self.code)))
    }
}

fn win_ok(status: i32) -> io::Result<()> {
    if status == 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(Some(0)).collect()
}

pub fn get(url: &str, redirects: bool, limit: usize) -> io::Result<Response> {
    let (host, resource) = url
        .strip_prefix("https://")
        .and_then(|path| path.split_once('/'))
        .ok_or_else(|| io::Error::other("更新地址必须使用 HTTPS。"))?;
    let session = Handle::new(unsafe {
        WinHttpOpen(
            wide("Kazenlo/0.0.1").as_ptr(),
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
            null(),
            null(),
            0,
        )
    })?;
    session.set(
        WINHTTP_OPTION_SECURE_PROTOCOLS,
        WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2,
    )?;
    win_ok(unsafe { WinHttpSetTimeouts(session.0, 6_000, 8_000, 8_000, 20_000) })?;
    let connection =
        Handle::new(unsafe { WinHttpConnect(session.0, wide(host).as_ptr(), 443, 0) })?;
    let request = Handle::new(unsafe {
        WinHttpOpenRequest(
            connection.0,
            wide("GET").as_ptr(),
            wide(&format!("/{resource}")).as_ptr(),
            null(),
            null(),
            null(),
            WINHTTP_FLAG_SECURE,
        )
    })?;
    request.set(
        WINHTTP_OPTION_REDIRECT_POLICY,
        if redirects {
            WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP
        } else {
            WINHTTP_OPTION_REDIRECT_POLICY_NEVER
        },
    )?;
    win_ok(unsafe { WinHttpSendRequest(request.0, null(), 0, null(), 0, 0, 0) })?;
    win_ok(unsafe { WinHttpReceiveResponse(request.0, null_mut()) })?;
    let mut code = 0u32;
    let mut code_size = 4;
    win_ok(unsafe {
        WinHttpQueryHeaders(
            request.0,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            null(),
            (&mut code as *mut u32).cast(),
            &mut code_size,
            null_mut(),
        )
    })?;
    let mut response = Response {
        code,
        location: None,
        body: Vec::new(),
    };
    if (300..400).contains(&code) {
        let mut value = [0u16; 2048];
        let mut size = (value.len() * 2) as u32;
        win_ok(unsafe {
            WinHttpQueryHeaders(
                request.0,
                WINHTTP_QUERY_LOCATION,
                null(),
                value.as_mut_ptr().cast(),
                &mut size,
                null_mut(),
            )
        })?;
        response.location = Some(String::from_utf16_lossy(&value[..(size / 2) as usize]));
    } else if code == 200 && limit > 0 {
        let mut chunk = [0u8; 16_384];
        loop {
            let mut read = 0u32;
            win_ok(unsafe {
                WinHttpReadData(
                    request.0,
                    chunk.as_mut_ptr().cast(),
                    chunk.len() as u32,
                    &mut read,
                )
            })?;
            if read == 0 {
                break;
            }
            if response.body.len() + read as usize > limit {
                return Err(io::Error::other("GitHub 响应超出大小限制。"));
            }
            response.body.extend_from_slice(&chunk[..read as usize]);
        }
    }
    Ok(response)
}
