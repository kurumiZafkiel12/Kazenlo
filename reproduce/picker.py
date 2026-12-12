"""Exercise the actual application DLL and cancel only this process's own picker."""
import ctypes as ct
import json
import os
import sys
import threading
import time
from ctypes import wintypes as w
from pathlib import Path

user = ct.WinDLL("user32", use_last_error=True)
callback_type = ct.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
user.GetWindowThreadProcessId.argtypes = [w.HWND, ct.POINTER(w.DWORD)]
user.GetClassNameW.argtypes = [w.HWND, w.LPWSTR, ct.c_int]
user.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]
found = threading.Event()

@callback_type
def close_picker(window, _):
    pid = w.DWORD()
    user.GetWindowThreadProcessId(window, ct.byref(pid))
    if pid.value == os.getpid():
        name = ct.create_unicode_buffer(128)
        user.GetClassNameW(window, name, len(name))
        if name.value == '#32770':
            found.set()
            user.PostMessageW(window, 0x10, 0, 0)
            return False
    return True

def cancel():
    for _ in range(150):
        time.sleep(.1)
        user.EnumWindows(close_picker, 0)
        if found.is_set():
            return
    os._exit(2)

dll = ct.CDLL(str(Path(sys.argv[1]).resolve()))
dll.kazenlo_dialog.argtypes = [ct.c_char_p]
dll.kazenlo_dialog.restype = ct.c_void_p
dll.kazenlo_free.argtypes = [ct.c_void_p]
threading.Thread(target=cancel, daemon=True).start()
pointer = dll.kazenlo_dialog(b'open')
try:
    reply = json.loads(ct.string_at(pointer))
finally:
    dll.kazenlo_free(pointer)
assert found.is_set() and reply == {"value":{"path":None}}, reply
print('PASS: native Windows picker opened and cancelled', reply)
