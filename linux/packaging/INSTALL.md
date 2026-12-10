# Kazenlo for Linux

The release workflow targets **x86-64** (`amd64` in Debian package naming).
Both packages are built and smoke-tested in CI on **Ubuntu 22.04 LTS**
(glibc 2.35). This is the compatibility baseline, not a guarantee for other
Linux distributions. A GTK 3 desktop with OpenGL/EGL support is required.

Download both the desired package and `SHA256SUMS.txt` from the same build.
Run `sha256sum --check --ignore-missing SHA256SUMS.txt` in the download directory.

- **Portable** (`Kazenlo-<version>-linux-x64.tar.gz`): extract the archive and
  run `./kazenlo` from the extracted directory. Keep the whole directory
  together; the app, `avenroute`, and `libkazenlo_native.so` are side by side.
  If needed on Ubuntu 22.04, install the runtime libraries with
  `sudo apt install libgtk-3-0 libstdc++6 libegl1 libgl1 libgl1-mesa-dri`.
- **Debian package** (`kazenlo_<version>_amd64.deb`): install with
  `sudo apt install ./kazenlo_<version>_amd64.deb`, then open Kazenlo from the
  desktop menu or run `kazenlo` in a terminal. Remove with
  `sudo apt remove kazenlo`.

Both packages ship AvenRoute v0.1.4 and launch without root. RPM, AppImage,
ARM64 and older glibc distributions are not part of this release workflow.

## Desktop proxy

GNOME and XFCE (including Zorin Lite) system proxy support requires `gsettings` and a working user dconf / D-Bus session. On Ubuntu and Zorin the relevant packages are `libglib2.0-bin`, `gsettings-desktop-schemas`, and `dconf-gsettings-backend`. Start Kazenlo from the normal desktop session, not with `sudo`. Other desktops and applications that ignore GNOME settings can still use the HTTP or SOCKS5 address manually. Some applications ignore these settings. The Linux TUN switch reports why it is unavailable: the bundled core has no Linux TUN backend and the package does not install a privileged helper.
