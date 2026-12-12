<div align="center">
<img src="assets/app_icon.png" width="96" alt="Kazenlo icon">

# Kazenlo

**AvenRoute 纯 Rust 代理内核的 Windows 桌面客户端**

[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE) ![Flutter](https://img.shields.io/badge/Flutter-02569B) [![Release](https://img.shields.io/github/v/release/kurumiZafkiel12/Kazenlo)](https://github.com/kurumiZafkiel12/Kazenlo/releases)
</div>

Windows x64 desktop controller for the pure-Rust **AvenRoute** proxy core.

## What's New in v0.0.2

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

## License

GPL-3.0. See [LICENSE](LICENSE).
