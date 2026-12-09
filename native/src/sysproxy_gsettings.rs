//! GNOME GSettings (GIO), using the dconf backend used by GNOME/Zorin.
//!
//! Delay-apply on the root *before* opening its children gives them one shared
//! transaction: no observer sees manual mode with only some endpoints updated.

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::ptr::{null, null_mut};

use super::{KEYS, Snapshot};

// Link to the runtime SONAMEs already shipped with the GNOME/Flutter desktop,
// without requiring unversioned .so symlinks or extra Cargo dependencies.
#[link(name = "libgio-2.0.so.0", kind = "dylib", modifiers = "+verbatim")]
unsafe extern "C" {
    fn g_settings_backend_get_default() -> *mut c_void;
    fn g_settings_schema_source_get_default() -> *mut c_void;
    fn g_settings_schema_source_lookup(
        source: *mut c_void,
        id: *const c_char,
        recursive: c_int,
    ) -> *mut c_void;
    fn g_settings_schema_has_key(schema: *mut c_void, key: *const c_char) -> c_int;
    fn g_settings_schema_list_children(schema: *mut c_void) -> *mut *mut c_char;
    fn g_settings_schema_get_path(schema: *mut c_void) -> *const c_char;
    fn g_settings_schema_unref(schema: *mut c_void);
    fn g_settings_new_full(
        schema: *mut c_void,
        backend: *mut c_void,
        path: *const c_char,
    ) -> *mut c_void;
    fn g_settings_get_child(settings: *mut c_void, name: *const c_char) -> *mut c_void;
    fn g_settings_is_writable(settings: *mut c_void, key: *const c_char) -> c_int;
    fn g_settings_get_user_value(settings: *mut c_void, key: *const c_char) -> *mut c_void;
    fn g_settings_get_value(settings: *mut c_void, key: *const c_char) -> *mut c_void;
    fn g_settings_set_value(settings: *mut c_void, key: *const c_char, value: *mut c_void)
    -> c_int;
    fn g_settings_reset(settings: *mut c_void, key: *const c_char);
    fn g_settings_delay(settings: *mut c_void);
    fn g_settings_revert(settings: *mut c_void);
    fn g_settings_apply(settings: *mut c_void);
    fn g_settings_sync();
}

#[link(name = "libgobject-2.0.so.0", kind = "dylib", modifiers = "+verbatim")]
unsafe extern "C" {
    fn g_object_unref(object: *mut c_void);
    fn g_type_name_from_instance(object: *mut c_void) -> *const c_char;
}

#[link(name = "libglib-2.0.so.0", kind = "dylib", modifiers = "+verbatim")]
unsafe extern "C" {
    fn g_strfreev(strings: *mut *mut c_char);
    fn g_free(ptr: *mut c_void);
    fn g_variant_get_type_string(value: *mut c_void) -> *const c_char;
    fn g_variant_print(value: *mut c_void, type_annotate: c_int) -> *mut c_char;
    fn g_variant_parse(
        ty: *const c_void,
        text: *const c_char,
        limit: *const c_char,
        end: *mut *const c_char,
        error: *mut *mut c_void,
    ) -> *mut c_void;
    fn g_variant_unref(value: *mut c_void);
}

const SCHEMAS: [&CStr; 4] = [
    c"org.gnome.system.proxy",
    c"org.gnome.system.proxy.http",
    c"org.gnome.system.proxy.https",
    c"org.gnome.system.proxy.socks",
];
const CHILDREN: [&CStr; 3] = [c"http", c"https", c"socks"];

struct Object(*mut c_void);
impl Drop for Object {
    fn drop(&mut self) {
        unsafe { g_object_unref(self.0) }
    }
}
struct Schema(*mut c_void);
impl Drop for Schema {
    fn drop(&mut self) {
        unsafe { g_settings_schema_unref(self.0) }
    }
}
struct Variant(*mut c_void);
impl Drop for Variant {
    fn drop(&mut self) {
        unsafe { g_variant_unref(self.0) }
    }
}

pub(super) struct Settings {
    children: [Object; 3],
    root: Object,
}

impl Settings {
    pub(super) fn open(delayed: bool) -> Result<Self, String> {
        // All pointers used here are owned by their wrappers or borrowed from
        // GLib for the process lifetime. Validate schemas before calling any
        // GSettings API that treats a missing schema, key or child as fatal.
        unsafe {
            let backend = g_settings_backend_get_default();
            if backend.is_null()
                || CStr::from_ptr(g_type_name_from_instance(backend)) != c"DConfSettingsBackend"
            {
                return Err("GNOME 系统代理需要 dconf GSettings 后端。".into());
            }
            let source = g_settings_schema_source_get_default();
            if source.is_null() {
                return Err("未找到 GNOME GSettings schemas。".into());
            }
            let mut schemas = Vec::new();
            for id in SCHEMAS {
                let ptr = g_settings_schema_source_lookup(source, id.as_ptr(), 1);
                if ptr.is_null() {
                    return Err(format!(
                        "未找到 GNOME GSettings schema：{}",
                        id.to_string_lossy()
                    ));
                }
                schemas.push(Schema(ptr));
            }
            let path = g_settings_schema_get_path(schemas[0].0);
            if path.is_null() || CStr::from_ptr(path) != c"/system/proxy/" {
                return Err("GNOME GSettings 代理 schema 路径无效。".into());
            }
            let children = g_settings_schema_list_children(schemas[0].0);
            let mut declared = [false; 3];
            if !children.is_null() {
                let mut entry = children;
                while !(*entry).is_null() {
                    for (i, child) in CHILDREN.iter().enumerate() {
                        declared[i] |= CStr::from_ptr(*entry) == *child;
                    }
                    entry = entry.add(1);
                }
                g_strfreev(children);
            }
            if !declared.iter().all(|&found| found)
                || KEYS.iter().any(|&(schema, key, _)| {
                    g_settings_schema_has_key(schemas[schema].0, key.as_ptr()) == 0
                })
            {
                return Err("GNOME GSettings 代理 schema 不完整。".into());
            }
            let root = Object(g_settings_new_full(schemas[0].0, null_mut(), null()));
            if delayed {
                g_settings_delay(root.0);
            }
            let children = CHILDREN.map(|name| Object(g_settings_get_child(root.0, name.as_ptr())));
            Ok(Self { children, root })
        }
    }

    fn target(&self, schema: usize) -> *mut c_void {
        if schema == 0 {
            self.root.0
        } else {
            self.children[schema - 1].0
        }
    }

    pub(super) fn snapshot(&self, user: bool) -> Snapshot {
        KEYS.map(|(schema, key, _)| unsafe {
            let value = if user {
                g_settings_get_user_value(self.target(schema), key.as_ptr())
            } else {
                g_settings_get_value(self.target(schema), key.as_ptr())
            };
            if value.is_null() {
                return None;
            }
            let value = Variant(value);
            let text = g_variant_print(value.0, 0);
            let result = CStr::from_ptr(text).to_string_lossy().into_owned();
            g_free(text.cast());
            Some(result)
        })
    }

    /// Stage only changed keys, with no writes to the real backend yet.
    pub(super) fn stage(&self, before: &Snapshot, after: &Snapshot) -> Result<(), String> {
        for (i, (schema, key, ty)) in KEYS.into_iter().enumerate() {
            if before[i] == after[i] {
                continue;
            }
            let target = self.target(schema);
            unsafe {
                if g_settings_is_writable(target, key.as_ptr()) == 0 {
                    return Err(format!(
                        "GNOME 系统代理设置不可写：{}",
                        key.to_string_lossy()
                    ));
                }
                if let Some(text) = &after[i] {
                    let text = CString::new(text.as_str()).map_err(|e| e.to_string())?;
                    // GVariantType is an opaque view of a NUL-terminated type string.
                    let value = g_variant_parse(
                        ty.as_ptr().cast(),
                        text.as_ptr(),
                        null(),
                        null_mut(),
                        null_mut(),
                    );
                    if value.is_null() {
                        return Err(format!(
                            "无效的 GNOME 系统代理备份值：{}",
                            key.to_string_lossy()
                        ));
                    }
                    let value = Variant(value);
                    // Do not invoke g_settings_set_value with a mismatched schema type.
                    let actual = Variant(g_settings_get_value(target, key.as_ptr()));
                    if CStr::from_ptr(g_variant_get_type_string(actual.0)) != ty
                        || g_settings_set_value(target, key.as_ptr(), value.0) == 0
                    {
                        return Err(format!(
                            "无法写入 GNOME 系统代理设置：{}",
                            key.to_string_lossy()
                        ));
                    }
                } else {
                    g_settings_reset(target, key.as_ptr());
                }
            }
        }
        if self.snapshot(true) != *after {
            return Err("无法暂存 GNOME 系统代理设置。".into());
        }
        Ok(())
    }

    pub(super) fn publish(&self) {
        unsafe {
            g_settings_apply(self.root.0);
            g_settings_sync();
        }
    }
}

impl Drop for Settings {
    fn drop(&mut self) {
        // Also discards staged changes on failures before publish. Revert on a
        // non-delayed GSettings object is documented as doing nothing.
        unsafe { g_settings_revert(self.root.0) }
    }
}
