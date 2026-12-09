#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 4 ]]; then
  echo "Usage: $0 FLUTTER_BUNDLE AVENROUTE_SOURCE NATIVE_LIBRARY OUTPUT_DIR" >&2
  exit 2
fi

bundle=$1
core=$2
native=$3
output=$4

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
version=$(awk '/^version: / { sub(/\+.*/, "", $2); print $2 }' "$repo/pubspec.yaml")
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo 'Could not determine package version from pubspec.yaml' >&2
  exit 1
fi

require_file() {
  if [[ ! -s "$1" ]]; then
    printf 'Missing or empty bundle input: %s\n' "$1" >&2
    exit 1
  fi
}

app_id=io.github.kurumizafkiel12.kazenlo
for file in "$bundle/kazenlo" "$bundle/lib/libapp.so" \
  "$bundle/lib/libflutter_linux_gtk.so" "$bundle/data/icudtl.dat" \
  "$bundle/data/flutter_assets/AssetManifest.bin" "$core/target/release/AvenRoute" \
  "$core/avenroute.example.yaml" "$core/avenroute.example.toml" "$native" \
  "$repo/assets/app_icon.png" "$repo/linux/packaging/$app_id.desktop"; do
  require_file "$file"
done

name="Kazenlo-${version}-linux-x64"
# Debian sorts a prerelease with '~' before the corresponding final release.
deb_version=${version/-/~}
deb="kazenlo_${deb_version}_amd64.deb"
umask 022
mkdir -p -- "$output"
work=$(mktemp -d -- "$output/.package-linux.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
stage="$work/$name"
mkdir -- "$stage"
cp -a -- "$bundle/data" "$bundle/lib" "$stage/"
install -m 0755 -- "$bundle/kazenlo" "$stage/kazenlo"
install -m 0755 -- "$core/target/release/AvenRoute" "$stage/avenroute"
install -m 0644 -- "$native" "$stage/libkazenlo_native.so"
install -m 0644 -- "$core/avenroute.example.yaml" "$core/avenroute.example.toml" "$stage/"
install -m 0644 -- "$repo/linux/packaging/INSTALL.md" "$stage/INSTALL.md"

tar -C "$work" --owner=0 --group=0 --numeric-owner --mode='go-w,a-s' \
  -czf "$work/$name.tar.gz" -- "$name"

deb_root="$work/deb"
install -d -m 0755 "$deb_root/DEBIAN" "$deb_root/usr/bin" "$deb_root/usr/lib"
cp -a -- "$stage" "$deb_root/usr/lib/kazenlo"
rm -- "$deb_root/usr/lib/kazenlo/INSTALL.md"
ln -s ../lib/kazenlo/kazenlo "$deb_root/usr/bin/kazenlo"
install -Dm0644 -- "$repo/linux/packaging/$app_id.desktop" \
  "$deb_root/usr/share/applications/$app_id.desktop"
install -Dm0644 -- "$repo/assets/app_icon.png" \
  "$deb_root/usr/share/icons/hicolor/256x256/apps/$app_id.png"
install -Dm0644 -- "$repo/linux/packaging/INSTALL.md" \
  "$deb_root/usr/share/doc/kazenlo/INSTALL.md"
chmod -R go-w,a-s "$deb_root"
cat > "$deb_root/DEBIAN/control" <<EOF
Package: kazenlo
Version: $deb_version
Section: net
Priority: optional
Architecture: amd64
Maintainer: Kazenlo contributors
Depends: libc6 (>= 2.35), libgcc-s1, libstdc++6 (>= 12), libgtk-3-0 | libgtk-3-0t64, libegl1, libgl1
Recommends: libgl1-mesa-dri, libglib2.0-bin, gsettings-desktop-schemas, dconf-gsettings-backend
Homepage: https://github.com/kurumiZafkiel12/Kazenlo
Description: Desktop controller for the AvenRoute proxy core
 Includes the Kazenlo GTK interface, AvenRoute and the native bridge.
EOF
dpkg-deb --root-owner-group --build "$deb_root" "$work/$deb"
(cd -- "$work" && sha256sum -- "$name.tar.gz" "$deb" > SHA256SUMS.txt)
mv -- "$work/$name.tar.gz" "$work/$deb" "$work/SHA256SUMS.txt" "$output/"
