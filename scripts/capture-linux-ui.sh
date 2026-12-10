#!/usr/bin/env bash
# CI: xvfb-run -a -s '-screen 0 1440x900x24' bash scripts/capture-linux-ui.sh \
#       /usr/bin/kazenlo "$RUNNER_TEMP/kazenlo-screenshots"
# Requires xdotool, ImageMagick (import/identify), and fonts-noto-cjk.
# This script only runs an existing package; it does not build or run tests.
set -euo pipefail

if [[ $# != 2 || -z ${DISPLAY:-} ]]; then
  echo "Usage (under Xvfb): $0 PACKAGED_EXECUTABLE OUTPUT_DIR" >&2
  exit 2
fi
for tool in xdotool import identify timeout; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }
done
executable=$(realpath -- "$1")
output=$(realpath -m -- "$2")
[[ -f "$executable" && -x "$executable" ]]
work=$(mktemp -d)
app_pid=
stop_app() {
  if [[ -n "$app_pid" ]]; then
    # Capture mode never starts the core or enables system proxy.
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

export GDK_BACKEND=x11 GDK_SCALE=1 GDK_DPI_SCALE=1 LIBGL_ALWAYS_SOFTWARE=1
export KAZENLO_CI_CAPTURE=1 XDG_CURRENT_DESKTOP=XFCE GSETTINGS_BACKEND=memory
# Avoid registering with the caller's desktop application session.
unset DBUS_SESSION_BUS_ADDRESS
mkdir -m 700 -- "$work/home" "$work/staging"
export HOME="$work/home"
cd -- "$work"

for theme in dark light; do
  for page in overview proxies config logs; do
    label="$theme-$page"
    export KAZENLO_CAPTURE_THEME="$theme" KAZENLO_CAPTURE_PAGE="$page"
    export KAZENLO_DATA_DIR="$work/profile-$label"
    export XDG_CONFIG_HOME="$work/config-$label" XDG_DATA_HOME="$work/data-$label"
    export XDG_CACHE_HOME="$work/cache-$label" XDG_RUNTIME_DIR="$work/runtime-$label"
    mkdir -m 700 -- "$XDG_RUNTIME_DIR"

    log="$work/$label.log"
    "$executable" >"$log" 2>&1 &
    app_pid=$!
    window=
    deadline=$((SECONDS + 30))
    while (( SECONDS < deadline )) && kill -0 "$app_pid" 2>/dev/null; do
      if grep -Fxq "Kazenlo capture ready: $theme/$page" "$log"; then
        window=$(xdotool search --all --onlyvisible --pid "$app_pid" --name '^Kazenlo$' 2>/dev/null || true)
        [[ $window =~ ^[0-9]+$ ]] && break
        window=
      fi
      sleep 0.2
    done
    if [[ -z "$window" ]]; then
      printf 'No rendered Kazenlo window for %s\n' "$label" >&2
      cat "$log" >&2
      exit 1
    fi

    image="$work/staging/kazenlo-$label.png"
    # The Dart readiness marker can precede presentation to X11. Capture the
    # visible screen region, including the Flutter GL child surface, and wait
    # for real pixels rather than treating a mapped window as a rendered frame.
    deadline=$((SECONDS + 12))
    width=0 height=0 colors=0
    while (( SECONDS < deadline )) && kill -0 "$app_pid" 2>/dev/null; do
      if timeout 4s import -screen -window "$window" "PNG:$image"; then
        read -r width height colors < <(identify -format '%w %h %k\n' "$image")
        if (( width >= 1200 && height >= 650 && colors >= 64 )); then break; fi
      fi
      sleep 0.25
    done
    if (( width < 1200 || height < 650 || colors < 64 )); then
      printf 'Unexpected capture for %s: %sx%s, %s colors\n' "$label" "$width" "$height" "$colors" >&2
      exit 1
    fi
    stop_app
  done
done

mkdir -p -- "$output"
cp -- "$work"/staging/*.png "$output/"
printf 'Captured 8 Kazenlo workspace screenshots in %s\n' "$output"
