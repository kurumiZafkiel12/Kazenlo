<div align="center">
<img src="assets/app_icon.png" width="96" alt="Kazenlo icon">

# Kazenlo

**AvenRoute 纯 Rust 代理内核的 Windows 桌面客户端**

[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE) ![Flutter](https://img.shields.io/badge/Flutter-02569B) [![Release](https://img.shields.io/github/v/release/kurumiZafkiel12/Kazenlo)](https://github.com/kurumiZafkiel12/Kazenlo/releases)
</div>

Kazenlo 是 [AvenRoute](https://github.com/kurumiZafkiel12/AvenRoute) 纯 Rust 代理内核的 Windows x64 桌面客户端（Flutter 界面）。它负责导入订阅与配置、管理代理组和节点、启停内核，并把内核的运行状态、流量与连接情况展示出来；真正的协议与分流由内置的 AvenRoute 内核完成，不依赖外部代理程序。

## 当前状态

最新版本为 **0.1.6**，内置 AvenRoute 0.1.9 内核，支持 MRS v1 域名和 IP 规则集。0.1.6 提供两种 Windows x64 包，**都是未签名测试版**：

- **简体中文安装版**（`setup-zh-CN`）：安装与卸载向导均为简体中文，安装到当前用户的 `%LOCALAPPDATA%\Programs\Kazenlo-Preview`，可选择桌面快捷方式，通过开始菜单的「Kazenlo 测试版」打开。
- **便携版**（`unsigned-test.zip`）：完整解压到独立目录后双击 `Kazenlo.exe`，无需安装。

> **未签名警告**：测试版没有 Authenticode 发布者签名，Windows 可能提示未知发布者。下载后请先核对 `SHA256SUMS.txt` 中的 SHA-256，以普通用户身份运行；不要以管理员身份运行、不要安装测试证书，也不要关闭安全防护。程序自带的文件哈希检查无法替代正式发布者签名。

测试版的限制（与正式版不同，请先看清）：

- 不启用提权、系统代理、TUN 和在线内核更新，也不包含 Wintun；需要手动把浏览器或应用的代理指向界面显示的监听地址。
- 配置存放在 `%LOCALAPPDATA%\Kazenlo-Test`，与正式版分开；安装版与便携版共用这份配置，**请勿同时运行**。
- 卸载安装版会保留 `%LOCALAPPDATA%\Kazenlo-Test` 中的配置。

## 下载

在 [Releases 页面](https://github.com/kurumiZafkiel12/Kazenlo/releases)下载对应版本，并用随附的 `SHA256SUMS.txt` 核对文件：

| 文件 | 说明 |
| --- | --- |
| `Kazenlo-<version>-windows-x64-setup-zh-CN-unsigned-test.exe` | 简体中文安装版（未签名测试版） |
| `Kazenlo-<version>-windows-x64-unsigned-test.zip` | 便携版（未签名测试版），解压即用 |
| `Kazenlo-<version>-windows-x64-setup.exe` | 早期版本的安装包（简体中文 / English 双语向导） |
| `Kazenlo-<version>-windows-x64-portable.zip` | 早期版本的便携包 |
| `Kazenlo-<version>-source.zip` | 客户端源码包，供构建与审查 |

默认示例配置仅直连，不包含任何远程节点；使用前需要导入自己的订阅或配置。

## 快速开始（0.1.6 测试版）

1. 安装或解压后打开 Kazenlo，在「配置」页导入可信的配置或订阅并应用。
2. 在「概览」页点击「启动内核」。
3. 把浏览器或应用的 HTTP / SOCKS5 代理设为概览显示的实际监听地址（默认示例为 `127.0.0.1:17890`，导入配置后以界面显示为准）。
4. 退出前恢复应用原来的代理设置。

## 功能

- **配置与订阅导入**：远程 Clash/Mihomo YAML 与 Base64 订阅链接、粘贴多行分享链接（`vless://`、`vmess://`、`trojan://`、`ss://`、`hysteria2://`、`tuic://`、`socks5://`）、本地 `.yaml` / `.yml` / `.toml` 文件导入，节点自动合并进 `Proxy` / `Auto` 组；多配置以卡片形式管理，节点选择会持久化。
- **代理组与节点**：可视化代理组与节点切换、一键组内测速（并发受限，失败原因分类显示，如超时 / 认证失败 / 握手失败 / DNS 失败 / 连接拒绝），`rule` / `global` / `direct` 模式切换。
- **运行状态**：实时上传下载流量与活跃连接统计；统计轮询只在概览或代理页面位于前台时运行。日志页可查看并一键复制最近 50 行诊断日志。
- **协议支持**（由内置 AvenRoute 内核提供）：Mihomo YAML 原生导入（`mixed-port`、`allow-lan`、`mode`、`external-controller`、`dns`、`proxy-providers`、`rule-providers`、`rules`），出站协议包括 SOCKS5、HTTP/HTTPS、Shadowsocks（AEAD 与 2022）、VMess AEAD、Trojan、VLESS（XTLS Reality）、AnyTLS、Hysteria2、TUIC v5、WireGuard，以及 WS、gRPC、HTTPUpgrade、XHTTP 传输。
- **系统代理**（正式版）：一键开关 Windows 系统代理，开启前备份原注册表值，关闭或异常退出后精确恢复原设置。0.1.6 未签名测试版禁用此功能。
- **TUN**（实验，正式版）：通过 Wintun 接管流量，需要管理员权限；开关会明确标注能力边界。0.1.6 未签名测试版禁用此功能且不包含 Wintun。
- **内核更新与回滚**：更新清单经 Ed25519 校验，内核迁移失败时保留上一份受信版本便于回滚。0.1.6 未签名测试版禁用在线更新，也不要用未签名测试包替换受信内核。
- **兼容旧配置**：保留早期 AvenRoute TOML 配置编辑与事务性回滚；切换配置失败不会让界面选中态与实际运行配置不一致。

## 构建与验证

Windows x64 构建需要 Flutter、Rust MSVC 与 Visual Studio C++：

```powershell
.\build-windows.ps1 -Flutter "<path-to-flutter.bat>"
```

验证：

```powershell
cargo test --manifest-path native/Cargo.toml
flutter analyze
flutter test
$env:KAZENLO_TEST_BUNDLE = "$PWD\build\windows\x64\runner\Release"
flutter test test/core_lifecycle_test.dart
```

## 说明

Kazenlo 仍在快速迭代，版本号为 0.1.x。每个 Release 的说明都会写清该版本实际验证过什么、还有什么未验证（例如管理员 TUN 实流、真实订阅节点连通性），下载前请先读对应版本的说明并核对 SHA-256。内核本身的问题与协议细节见 [AvenRoute](https://github.com/kurumiZafkiel12/AvenRoute)。

## 许可证

GPL-3.0，见 [LICENSE](LICENSE)。
