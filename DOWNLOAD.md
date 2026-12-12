## Kazenlo 0.1.6 · Windows x64 未签名测试版

仅从 [Kazenlo 发布页](https://github.com/kurumiZafkiel12/Kazenlo/releases/tag/v0.1.6) 下载。此版本没有 Authenticode 发布者签名，Windows 可能提示未知发布者。请用 Get-FileHash 核对 ZIP 与发布页的 SHA-256。不要关闭系统安全防护或安装任何测试证书。

1. 把完整 ZIP 解压到独立目录，以普通用户双击 Kazenlo.exe。不要以管理员身份运行，不要覆盖已安装的正式版。
2. 在「配置」中导入可信配置或订阅并应用。默认示例 MATCH,DIRECT 只用于本地直连测试，不含远程节点。
3. 在「概览」启动内核。把浏览器或应用的 HTTP 或 SOCKS5 代理设置为概览实际显示的监听地址。默认示例使用 127.0.0.1:17890，导入配置后端口可能变化。不要把 Clash Control API 端口当成代理端口。
4. 停止或退出前，恢复应用原先的代理设置。

随包内核为 AvenRoute 0.1.9。此版本拒绝提权，不启用 TUN、系统代理或内核自动更新。配置独立存放在 %LOCALAPPDATA%\Kazenlo-Test。目录内可能包含订阅和凭据，请勿分享。

程序在启动时检查内核、原生库和清单哈希。由于启动程序没有签名，这些检查无法证明整包来源。

## 正式签名版
请从 [Kazenlo Releases](https://github.com/kurumiZafkiel12/Kazenlo/releases) 获取正式签名版本，核对 SHA256SUMS.txt、发布正文摘要和 Windows 数字签名。

便携版必须放在 Program Files 一级子目录且仅管理员可写，例如 `C:\Program Files\Kazenlo`。请解压完整目录，不要只复制客户端。安装版默认使用该位置。内核由程序部署为 `C:\ProgramData\Kazenlo\bin\AvenRoute.exe`。系统代理作用于当前提权账户，跨账户时禁用。高权限拖放失败请使用配置页的本地文件选择器。

Windows 便携包全功能运行要求正式签名、时间戳、仅管理员可写的一级目录 `C:\Program Files\Kazenlo`。普通用户从 Downloads 启动或取消 UAC 时只能查看未验证的随包清单，禁用内核、TUN、系统代理与更新。受保护位置签名异常仍拒绝运行。
