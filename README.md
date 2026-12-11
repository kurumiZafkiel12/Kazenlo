# Kazenlo

Desktop controller for the **AvenRoute** proxy core.

## Windows x64

Run the installer or extract the entire portable ZIP and start Kazenlo.exe. The Windows build includes AvenRoute v0.1.4, the signed amd64 Wintun DLL, and the new glass workspace. Import your configuration or subscription, then start the core from the overview. The system proxy switch is separate from core startup.

Windows TUN is experimental. It requires administrator privileges and externally configured capture routes. The adapter-ready status confirms the driver session, while system traffic depends on the routes in Windows.

## Linux x64

The Linux bundle targets AvenRoute **v0.1.4**. Extract the entire archive and run `kazenlo` from the extracted bundle. Keep the bundled `avenroute` and native library with the application; installing the core separately or running the app as root is not required.

1. Open **节点与订阅** to import a local configuration, paste share links, or fetch a subscription.
2. Select the profile and start the core from **概览**.
3. Select an available group or node on the proxy page. For applications that do not use desktop proxy settings, enter the HTTP or SOCKS5 address shown in **概览**.

On GNOME (including Zorin's GNOME desktop), enable **系统代理** in **概览** to set the current user's desktop proxy. Starting the core alone does not change application traffic. Use the displayed HTTP or SOCKS5 address for applications that ignore desktop settings or on unsupported desktops. Linux TUN is not enabled. GitHub Actions builds the portable `.tar.gz` and installable `.deb` on Ubuntu 22.04 LTS (x86-64, glibc 2.35). See [installation and compatibility](linux/packaging/INSTALL.md).

## Earlier Windows changes (v0.0.2)

- **Bundled Core Upgraded to AvenRoute v0.0.3** (100% pure Rust):
  - Native Mihomo / Clash YAML import (`mixed-port`, `allow-lan`, `mode`, `external-controller`, `dns`, `proxy-providers`, `rule-providers`, `rules`).
  - Full mainstream protocols: `socks5`, `http`/`https`, `shadowsocks` (AEAD), `vmess` (AEAD), `trojan`, `vless` (+ XTLS Reality), `hysteria2` (QUIC), `tuic` v5 (QUIC), `wireguard` (userspace Noise + smoltcp), plus WS & gRPC transports.
- **Node & Subscription Import (`节点与订阅`)**:
  - Fetch remote **Clash/Mihomo YAML** or **Base64** subscription URLs directly via Rust WinHttp.
  - Paste multi-line share links (`vless://`, `vmess://`, `trojan://`, `ss://`, `hysteria2://`, `tuic://`, `socks5://`) or import local `.yaml`/`.yml`/`.toml` files with automatic merge into `Proxy` / `Auto` groups.
- **Live Clash External Controller Integration**:
  - Visual proxy group & node switcher, one-click group latency testing, live `rule` / `global` / `direct` mode switching, and live upload/download traffic & active connection stats.
- **Windows System Proxy Toggle**:
  - One-click Windows system proxy configuration (with LAN/loopback bypass and automatic cleanup on stop/exit).
- **Backward Compatibility**:
  - Preserves legacy AvenRoute v0.0.1 TOML configuration editor and transactional rollback.

## Build on Windows x64

```powershell
.\build-windows.ps1 -Flutter "<path-to-flutter.bat>"
```

## Verify

```powershell
cargo test --manifest-path native/Cargo.toml
flutter analyze
flutter test
$env:KAZENLO_TEST_BUNDLE = "$PWD\build\windows\x64\runner\Release"
flutter test test/core_lifecycle_test.dart
```
