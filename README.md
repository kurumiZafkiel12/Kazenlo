# Kazenlo 0.0.1

Kazenlo 是 AvenRoute 的 Windows x64 桌面客户端。Flutter 提供界面、配置编辑和进程交互。Rust 模块负责配置校验、内核更新和 Windows 子进程清理。所有流量转发和分流由 avenroute.exe 执行。

## 使用便携版

1. 把 ZIP 完整解压到可写目录，运行 **Kazenlo.exe**。保留同目录的 DLL、data 文件夹、avenroute.exe 和 avenroute.example.toml。
2. 在「概览」点击「启动」。运行中会显示两个实际监听地址。默认示例为 SOCKS5 的 127.0.0.1:1080 和 HTTP CONNECT 的 127.0.0.1:8080。点击「复制地址」即可粘贴到需要使用代理的应用。
3. 在「配置」从示例开始，或导入 UTF-8 TOML。规则按照表格顺序匹配。选中操作按钮后可用 Tab 和 Enter 移动或删除规则。
4. 「保存」将当前草稿保存在桌面端。「校验并应用」验证候选并试启内核，成功后将其设为下次启动配置。应用时内核若原本在运行，会重启。失败时尝试恢复上一份可运行配置并显示原因。带注释或特殊格式的配置可在 TOML 原文视图编辑及导出。
5. 在「日志」搜索、筛选或复制输出。向上滚动会暂停跟随，点击「恢复跟随」回到最新输出。最近 1,500 条日志保留在当前客户端会话，内核退出后仍可查看。
6. 「概览」在启动时及每六小时检查官方 GitHub Releases。匹配的 Windows x64 内核会自动下载并使用 GitHub 发布附件的 SHA-256 校验。点击「安装已下载版本」可试启新版并切换。新版出错时恢复旧版。升级时保持同一份已应用配置。

默认设置写入 Windows 用户的 LocalAppData\Kazenlo。要让设置随便携目录移动，在 Kazenlo.exe 同目录创建空文件 portable.enabled，再启动应用。此模式将设置和更新缓存写入同目录的 data 子目录。若从默认模式切换，需要手动导入先前导出的 TOML。

支持 SOCKS5 TCP CONNECT、HTTP CONNECT、域名和 CIDR 分流。监听限定在本机回环。首版范围为本机代理入口，系统代理、TUN、UDP、订阅和远程节点留待后续。

内核基线为 [AvenRoute v0.0.1](https://github.com/kurumiZafkiel12/avenroute/releases/tag/v0.0.1)。

## 源码构建

需要 Flutter Windows 工具链、带 C++ x64 工作负载和 Windows SDK 的 Visual Studio，以及 Rust MSVC 工具链。已使用 Flutter 3.50.2 构建。

打开 PowerShell，在源码根目录运行：

    .\build-windows.ps1

Release 输出目录为 build\windows\x64\runner\Release。构建脚本按固定 SHA-256 拉取官方基线。已准备本地 SDK、Cargo 缓存和内核时，可使用 `-Offline` 构建。

