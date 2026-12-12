# Windows x64 下载说明

请从 [Kazenlo Releases](https://github.com/kurumiZafkiel12/Kazenlo/releases) 获取正式签名版本，核对 SHA256SUMS.txt、发布正文摘要和 Windows 数字签名。0.1.5 当前仅供开发验收。

便携版必须放在 Program Files 一级子目录且仅管理员可写，例如 `C:\Program Files\Kazenlo`。请解压完整目录，不要只复制客户端。安装版默认使用该位置。内核由程序部署为 `C:\ProgramData\Kazenlo\bin\AvenRoute.exe`。系统代理作用于当前提权账户，跨账户时禁用。高权限拖放失败请使用配置页的本地文件选择器。

Windows 便携包全功能运行要求正式签名、时间戳、仅管理员可写的一级目录 `C:\Program Files\Kazenlo`。普通用户从 Downloads 启动或取消 UAC 时只能查看未验证的随包清单，禁用内核、TUN、系统代理与更新。受保护位置签名异常仍拒绝运行。
