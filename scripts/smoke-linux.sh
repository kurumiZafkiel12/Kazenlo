#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 4 ]]; then
  echo "Usage: $0 ARTIFACT_DIR AVENROUTE_SOURCE EXPECTED_CORE_VERSION INSTALLED_EXECUTABLE" >&2
  exit 2
fi

output=$(realpath -- "$1")
core=$(realpath -- "$2")
version=$3
installed_app=$4
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
app_pid=
stop_app() {
  if [[ -n "$app_pid" ]]; then
    kill -KILL "$app_pid" 2>/dev/null || true
    wait "$app_pid" 2>/dev/null || true
    app_pid=
  fi
}
cleanup() {
  stop_app
  rm -rf -- "$work"
}
trap cleanup EXIT

(cd -- "$output" && sha256sum --check --strict SHA256SUMS.txt)
shopt -s nullglob
archives=("$output"/Kazenlo-*-linux-x64.tar.gz)
[[ ${#archives[@]} == 1 ]] || { echo 'Expected exactly one Linux archive' >&2; exit 1; }
archive=${archives[0]}
name=$(basename -- "$archive" .tar.gz)
tar -xzf "$archive" -C "$work"
bundle="$work/$name"

# Check binaries including the prebuilt Flutter engine against the advertised baseline.
export LC_ALL=C
for elf in "$bundle/kazenlo" "$bundle/avenroute" "$bundle/"*.so "$bundle/lib/"*.so; do
  header=$(readelf --file-header "$elf")
  if [[ "$header" != *'Advanced Micro Devices X86-64'* ]]; then
    printf 'Expected an x86-64 ELF: %s\n' "$elf" >&2
    exit 1
  fi
  versions=$(readelf --version-info "$elf")
  if ! awk '
    match($0, /Name: GLIBC_[0-9]+\.[0-9]+(\.[0-9]+)?/) {
      split(substr($0, RSTART + 12, RLENGTH - 12), v, ".")
      if (v[1] > 2 || (v[1] == 2 && (v[2] > 35 || (v[2] == 35 && v[3] > 0)))) exit 1
    }
  ' <<< "$versions"; then
    printf 'ELF requires a glibc version newer than 2.35: %s\n' "$elf" >&2
    exit 1
  fi
done

# Launch from outside the bundle so all bundled lookups must be relocatable.
cd -- "$work"
actual=$(timeout 10s "$bundle/avenroute" --version)
if [[ "$actual" != "AvenRoute $version" ]]; then
  printf 'Unexpected bundled core version: %s\n' "$actual" >&2
  exit 1
fi
timeout 90s python3 "$core/tests/smoke.py" "$bundle/avenroute"
(cd -- "$repo" && KAZENLO_TEST_BUNDLE="$bundle" flutter test --no-pub test/linux_runtime_test.dart)

has_session_lock() {
  local fd
  for fd in /proc/"$app_pid"/fd/*; do
    if [[ "$fd" -ef "$KAZENLO_DATA_DIR/session.lock" ]]; then
      return 0
    fi
  done
  return 1
}

# The runner maps its window only after the first frame. An open session.lock
# confirms the GUI opened its isolated profile after loading FFI.
smoke_gui() {
  local executable=$1 label=$2
  export KAZENLO_DATA_DIR="$work/profile-$label"
  export XDG_CONFIG_HOME="$work/config-$label" XDG_DATA_HOME="$work/data-$label" \
    XDG_CACHE_HOME="$work/cache-$label"
  export GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1
  "$executable" > "$work/gui-$label.log" 2>&1 &
  app_pid=$!
  # The first Flutter frame (a loading screen) can precede AppModel.open.
  # Wait for both the mapped window and the app-owned session file.
  local deadline=$((SECONDS + 30))
  while (( SECONDS < deadline )) && kill -0 "$app_pid" 2>/dev/null; do
    if has_session_lock && xdotool search --onlyvisible --name '^Kazenlo$' >/dev/null 2>&1; then
      printf 'PASS: Kazenlo GUI initialized and rendered (%s)\n' "$label"
      stop_app
      return 0
    fi
    sleep 0.25
  done
  printf 'Kazenlo did not initialize and render (%s, pid %s)\n' "$label" "$app_pid" >&2
  if has_session_lock; then echo 'Session file open' >&2; else echo 'Session file not open' >&2; fi
  ls -ld -- "$KAZENLO_DATA_DIR" "$KAZENLO_DATA_DIR/session.lock" >&2 || true
  ls -l -- /proc/"$app_pid"/fd >&2 || true
  xdotool search --onlyvisible --name 'Kazenlo' >&2 || true
  cat "$work/gui-$label.log" >&2
  stop_app
  timeout -k 2s 6s strace -f -qq -e trace=%file -s 256 -o "$work/trace-$label.log" \
    "$executable" >&2 || true
  grep -E 'session\.lock|kazenlo_native|profile-' "$work/trace-$label.log" >&2 || true
  return 1
}

smoke_gui "$bundle/kazenlo" portable
installed_bundle=$(dirname -- "$(realpath -- "$installed_app")")
for file in kazenlo avenroute libkazenlo_native.so avenroute.example.yaml avenroute.example.toml; do
  cmp "$bundle/$file" "$installed_bundle/$file"
done
diff -qr "$bundle/lib" "$installed_bundle/lib"
diff -qr "$bundle/data" "$installed_bundle/data"
smoke_gui "$installed_app" installed
