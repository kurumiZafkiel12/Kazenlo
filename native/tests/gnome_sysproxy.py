#!/usr/bin/env python3
"""Run against an already-built Linux .so; all writes use a private dconf session.

Usage: python3 native/tests/gnome_sysproxy.py /absolute/path/to/libkazenlo_native.so
Requires dbus-run-session, gsettings, GNOME proxy schemas and the dconf service.
"""

import ctypes
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = 'org.gnome.system.proxy'
SERVER = '127.0.0.1:17890'
UPDATED = '127.0.0.1:17891'
KEYS = [(ROOT, 'mode'), (ROOT, 'ignore-hosts'), (ROOT + '.http', 'use-authentication')]
KEYS += [(f'{ROOT}.{protocol}', key) for protocol in ('http', 'https', 'socks')
         for key in ('host', 'port')]


def settings(op, schema, key, *args):
    p = subprocess.run(['gsettings', op, schema, key, *args], check=True,
                       text=True, capture_output=True, timeout=10)
    assert not p.stderr, p.stderr
    return p.stdout.strip()


def snapshot():
    return [settings('get', *key) for key in KEYS]


def interface(library, backup):
    lib = ctypes.CDLL(library)
    for name in ('kazenlo_sysproxy', 'kazenlo_sysproxy_recover'):
        fn = getattr(lib, name)
        fn.argtypes = [ctypes.c_char_p]
        fn.restype = ctypes.c_void_p
    lib.kazenlo_free.argtypes = [ctypes.c_void_p]
    lib.kazenlo_free.restype = None

    def call(recover=False, with_path=True, **request):
        if with_path:
            request['state_path'] = str(backup)
        fn = lib.kazenlo_sysproxy_recover if recover else lib.kazenlo_sysproxy
        ptr = fn(json.dumps(request).encode())
        try:
            return json.loads(ctypes.string_at(ptr))
        finally:
            lib.kazenlo_free(ptr)

    return call


def exercise(library, private):
    backup = private / 'sysproxy-backup.json'
    call = interface(library, backup)
    assert all(key.startswith(ROOT) for key, _ in KEYS)
    for schema, key in KEYS:
        settings('reset', schema, key)
    settings('set', ROOT, 'mode', "'auto'")
    settings('set', ROOT, 'autoconfig-url', "'https://example.invalid/proxy.pac'")
    settings('set', ROOT, 'ignore-hosts', "['existing.example', '10.42.0.0/16']")
    settings('set', ROOT + '.http', 'use-authentication', 'true')
    settings('set', ROOT + '.http', 'host', 'old.proxy')
    # Explicitly set this to its default; leave HTTPS and SOCKS unset.
    settings('set', ROOT + '.http', 'port', snapshot()[4])
    original = snapshot()

    no_backup = call(enable=False)
    assert no_backup.get('value', {}).get('restored') is False, no_backup
    assert snapshot() == original
    assert 'error' in call(enable=True, server='192.0.2.1:17890')
    assert 'error' in call(enable=True, server=SERVER, with_path=False)
    backup.write_text('broken JSON')
    assert 'error' in call(enable=True, server=SERVER)
    assert backup.read_text() == 'broken JSON' and snapshot() == original
    backup.unlink()

    assert call(action='status', server=SERVER, with_path=False)['value'] == {'active': False}
    assert call(enable=True, server=SERVER)['value']['enabled'] is True
    assert backup.is_file()
    saved = json.loads(backup.read_text())
    assert saved['original'][4] == original[4]  # Explicit default is recorded.
    assert saved['original'][5:] == [None] * 4  # Unset values are recorded separately.
    readback = snapshot()
    assert readback[0] == "'manual'" and readback[2] == 'false'
    assert readback[3:] == ["'127.0.0.1'", '17890'] * 3
    for host in ('localhost', '127.0.0.0/8', '::1', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16'):
        assert repr(host) in readback[1], readback
    assert call(action='status', server=SERVER, with_path=False)['value'] == {'active': True}
    assert call(action='status', server=UPDATED)['value'] == {'active': False}
    assert call(enable=True, server=UPDATED)['value']['enabled'] is True
    assert call(action='status', server=UPDATED)['value'] == {'active': True}

    worker = [sys.executable, __file__, library, 'worker', str(backup)]
    # A second Kazenlo process must not recover a live owner's settings.
    contended = subprocess.check_output(worker + ['recover'], text=True, timeout=10)
    assert 'error' in json.loads(contended), contended
    assert call(enable=False)['value']['restored'] is True
    assert not backup.exists() and snapshot() == original
    assert settings('get', ROOT, 'autoconfig-url') == "'https://example.invalid/proxy.pac'"

    # Simulate a process exiting without disable; re-open backup in this process.
    started = subprocess.check_output(worker + ['enable'], text=True, timeout=10)
    assert json.loads(started)['value']['enabled'] is True
    assert backup.exists() and call(action='status', server=SERVER)['value']['active'] is True
    assert json.loads(backup.read_text())['original'] == saved['original']
    assert call(recover=True)['value'] == {'recovered': True, 'skipped_external': False}
    assert not backup.exists() and snapshot() == original

    assert call(enable=True, server=SERVER)['value']['enabled'] is True
    settings('set', ROOT + '.https', 'port', '9999')
    externally_changed = snapshot()
    assert call(action='status', server=SERVER)['value']['active'] is False
    assert 'error' in call(enable=True, server=UPDATED)
    assert call(enable=False)['value']['skipped_external'] is True
    assert not backup.exists() and snapshot() == externally_changed

    # Force dconf publication to fail with an unreachable session bus.
    broken_env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS=f'unix:path={private}/missing.sock',
                      DISPLAY='', WAYLAND_DISPLAY='')
    failed = subprocess.check_output(worker + ['enable'], text=True, env=broken_env, timeout=10)
    assert 'error' in json.loads(failed), failed
    assert snapshot() == externally_changed
    assert call(recover=True)['value']['recovered'] is False

    unsupported = subprocess.check_output(worker + ['status'], text=True,
                                          env=dict(os.environ, XDG_CURRENT_DESKTOP='KDE'), timeout=10)
    assert 'error' in json.loads(unsupported), unsupported
    unsupported = subprocess.check_output(worker + ['enable'], text=True,
                                          env=dict(os.environ, XDG_CURRENT_DESKTOP='KDE'), timeout=10)
    assert 'error' in json.loads(unsupported) and not backup.exists(), unsupported
    assert snapshot() == externally_changed
    print('Isolated GNOME sysproxy regression checks passed')


def main():
    library = str(Path(sys.argv[1]).resolve(strict=True))
    if len(sys.argv) == 2:
        with tempfile.TemporaryDirectory(prefix='kazenlo-gnome-test-') as name:
            private = Path(name).resolve()
            for subdir in ('config', 'runtime', 'data', 'cache'):
                (private / subdir).mkdir(mode=0o700)
            profile = private / 'dconf-profile'
            profile.write_text('user-db:kazenlo_test\n')  # Also a D-Bus path component.
            env = dict(os.environ, HOME=name, XDG_CONFIG_HOME=str(private / 'config'),
                       XDG_RUNTIME_DIR=str(private / 'runtime'), XDG_DATA_HOME=str(private / 'data'),
                       XDG_CACHE_HOME=str(private / 'cache'), DCONF_PROFILE=str(profile),
                       GSETTINGS_BACKEND='dconf', XDG_CURRENT_DESKTOP='zorin:GNOME')
            for key in ('DBUS_SESSION_BUS_ADDRESS', 'DBUS_STARTER_ADDRESS', 'DBUS_STARTER_BUS_TYPE',
                        'GSETTINGS_SCHEMA_DIR', 'DCONF_PROFILE_DIR'):
                env.pop(key, None)
            subprocess.run(['dbus-run-session', '--', sys.executable, __file__, library,
                            'isolated', name], env=env, check=True, timeout=90)
        return

    private = Path(sys.argv[3])
    # Refuse to operate if invoked directly with the user's desktop environment.
    scratch = private if sys.argv[2] == 'isolated' else private.parent
    if not (os.environ.get('HOME') == str(scratch)
            and os.environ.get('XDG_CONFIG_HOME') == str(scratch / 'config')
            and os.environ.get('DCONF_PROFILE') == str(scratch / 'dconf-profile')
            and os.environ.get('GSETTINGS_BACKEND') == 'dconf'
            and scratch.name.startswith('kazenlo-gnome-test-')
            and (scratch / 'dconf-profile').read_text() == 'user-db:kazenlo_test\n'):
        raise SystemExit('Refusing to use a non-isolated dconf profile')
    if sys.argv[2] == 'isolated':
        exercise(library, private)
    else:
        call = interface(library, private)
        actions = {'enable': dict(enable=True, server=SERVER), 'recover': dict(recover=True),
                   'status': dict(action='status', server=SERVER)}
        print(json.dumps(call(**actions[sys.argv[4]])))


if __name__ == '__main__':
    main()
