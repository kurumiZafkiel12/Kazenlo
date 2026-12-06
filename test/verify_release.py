"""Call the actual in-process updater against GitHub without installing anything."""
import ctypes
import hashlib
import json
from pathlib import Path
import sys
import tempfile


dll, reference = map(lambda item: Path(item).resolve(), sys.argv[1:3])
native = ctypes.CDLL(str(dll))
native.kazenlo_release.argtypes = [ctypes.c_char_p]
native.kazenlo_release.restype = ctypes.c_void_p
native.kazenlo_free.argtypes = [ctypes.c_void_p]
native.kazenlo_free.restype = None


def stage(version, folder):
    payload = json.dumps({"version": version, "directory": str(folder)}).encode()
    pointer = native.kazenlo_release(payload)
    try:
        result = json.loads(ctypes.string_at(pointer))
    finally:
        native.kazenlo_free(pointer)
    if "error" in result:
        raise AssertionError(result["error"])
    return result["value"]


with tempfile.TemporaryDirectory(prefix="kazenlo-update-") as folder:
    assert stage("0.0.1", folder) == {"available": False, "version": "0.0.1"}
    candidate = stage("0.0.0", folder)
    assert candidate["available"] and candidate["version"] == "0.0.1"
    assert hashlib.sha256(Path(candidate["path"]).read_bytes()).digest() == hashlib.sha256(reference.read_bytes()).digest()
    print("PASS: GitHub release check, actual download, SHA-256, Windows x64 extraction")

