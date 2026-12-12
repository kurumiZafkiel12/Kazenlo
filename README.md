# Kazenlo

Desktop controller for the **AvenRoute** proxy core.

## Windows x64

Install in Program Files. For a portable build, place the entire folder directly under Program Files with administrator-only write access. See [SECURITY.md](SECURITY.md) for trust requirements. Windows requests administrator approval at startup. The Windows build includes the AvenRoute v0.1.6 candidate and the signed amd64 Wintun DLL. The default visual setting uses the simplified workspace. Import a configuration and start the core from the overview. The system proxy switch controls the Windows proxy settings for the account running Kazenlo.

To capture specific IPv4 or IPv6 destinations, put a `tun` section like this in your YAML profile, replace the documentation ranges with the network ranges for your proxy rules, apply it, and enable **TUN 网卡**:

```yaml
tun:
  enable: false # The overview switch enables the adapter for this session.
  auto-route: true
  route-address:
    - 203.0.113.0/24
    - 2001:db8::/64
```

Use proxy rules for the captured destinations. Keep proxy servers, bootstrap DNS and DIRECT destinations outside the capture ranges so the core can reach them using the physical network. With an empty list, Kazenlo reports adapter readiness. Capture routes are installed in the Windows active store and removed on orderly stop. Default and split-default routes are rejected.

To build the Windows candidate from source, build AvenRoute v0.1.6 for x64 with the MSVC toolchain. Run `build-windows.ps1 -CoreExecutable <path-to-avenroute.exe> -CoreSha256 <sha256> -SigningThumbprint <code-signing-certificate-thumbprint>` from the Kazenlo source tree. The script verifies version and checksum and bundles the official Wintun DLL.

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
.\build-windows.ps1 -Flutter "<path-to-flutter.bat>" -CoreExecutable $exe -CoreSha256 $sha256 -SigningThumbprint $thumbprint
```

## Verify

```powershell
New-Item -ItemType Directory -Force vendor
gh release download v0.1.4 -R kurumiZafkiel12/AvenRoute -p AvenRoute-0.1.4-windows-x86_64.zip -D vendor --skip-existing
cargo test --locked --manifest-path native/Cargo.toml
flutter analyze
flutter test
$env:KAZENLO_TEST_BUNDLE = "$PWD\build\windows\x64\runner\Release"
flutter test
py reproduce/smoke.py "$env:KAZENLO_TEST_BUNDLE/avenroute.exe"
py reproduce/verify-anytls.py "$env:KAZENLO_TEST_BUNDLE/avenroute.exe"
py reproduce/overlap.py "$env:KAZENLO_TEST_BUNDLE/avenroute.exe"
dart reproduce/idle.dart "$env:KAZENLO_TEST_BUNDLE/avenroute.exe"
```
