use serde_json::{Value, json};
use windows_sys::Win32::System::Threading::GetCurrentProcessId;
use windows_sys::Win32::UI::Controls::Dialogs::*;
use windows_sys::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId};

pub fn choose(input: &str) -> Result<Value, String> {
    let save = input != "open";
    let mut name = vec![0u16; 32_768];
    if save {
        for (slot, unit) in name.iter_mut().zip(input.encode_utf16().take(255)) {
            *slot = unit;
        }
    }
    let filter: Vec<u16> = "TOML 配置 (*.toml)\0*.toml\0\0".encode_utf16().collect();
    let extension: Vec<u16> = "toml\0".encode_utf16().collect();
    let mut owner = unsafe { GetForegroundWindow() };
    let mut process_id = 0;
    unsafe { GetWindowThreadProcessId(owner, &mut process_id) };
    if process_id != unsafe { GetCurrentProcessId() } {
        owner = std::ptr::null_mut();
    }
    let mut info = OPENFILENAMEW {
        lStructSize: std::mem::size_of::<OPENFILENAMEW>() as u32,
        hwndOwner: owner,
        lpstrFilter: filter.as_ptr(),
        nFilterIndex: 1,
        lpstrFile: name.as_mut_ptr(),
        nMaxFile: name.len() as u32,
        lpstrDefExt: extension.as_ptr(),
        Flags: OFN_EXPLORER
            | OFN_NOCHANGEDIR
            | OFN_PATHMUSTEXIST
            | if save {
                OFN_OVERWRITEPROMPT
            } else {
                OFN_FILEMUSTEXIST
            },
        ..Default::default()
    };
    let accepted = unsafe {
        if save {
            GetSaveFileNameW(&mut info)
        } else {
            GetOpenFileNameW(&mut info)
        }
    };
    if accepted == 0 {
        let error = unsafe { CommDlgExtendedError() };
        if error != 0 {
            return Err(format!("Windows 文件对话框错误（0x{error:04X}）。"));
        }
        return Ok(json!({"path": null}));
    }
    let length = name
        .iter()
        .position(|&unit| unit == 0)
        .unwrap_or(name.len());
    Ok(json!({"path": String::from_utf16_lossy(&name[..length])}))
}
