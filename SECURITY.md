# Windows 安全模型

Windows x64 使用 asInvoker 清单。启动器在请求 UAC 前核对安装目录所有者和 DACL、内嵌 SHA-256、AMD64 PE 头、WinVerifyTrust 和签名链中的发布者证书 SHA-256。提权后及启动子进程前重复校验。签名或摘要不匹配时拒绝运行。

安装器要求管理员权限并默认安装到 Program Files 下的 Kazenlo。便携版需要管理员将完整目录放到 Program Files 的一级子目录并保证其中所有文件仅管理员可写。用户可写目录会提示并拒绝提权。便携解压及人工复制过程无法获得安装器相同的来源保证。Windows 会在进入程序入口前解析静态依赖，请先从可信来源验证整个包，避免直接以管理员身份打开下载目录中的程序。

首次初始化在系统公共应用数据目录建立 Kazenlo/bin，SYSTEM 和 Administrators 可写，Users 可读和执行。修改或损坏的内核会阻止启动。管理员恢复时应先核对安装资产，停止进程，将受保护 bin 目录改名留存，再由可信安装重新初始化。旧用户缓存不再用于加载，请退出旧版后手动归档或删除旧 kernels 文件夹。新内核需要随更新的客户端清单登记。

构建使用当前用户证书存储中的代码签名证书，通过 build-windows.ps1 的 -SigningThumbprint 参数指定。测试证书仅供隔离测试机使用。正式发布必须更换为正式受信任的发布证书并重新生成清单、构建和验证全部签名。禁止提交私钥。

如需报告安全问题，请使用 GitHub 仓库 Security 中的私密漏洞报告渠道，或私下联系仓库所有者。附上版本、文件摘要、操作系统版本和脱敏日志。

构建参数 `-ApprovedUpdates @{'0.1.9'='<签名后 EXE 的 64 位 SHA-256 十六进制串>'}` 仅为用法示例。默认列表为空。仅离线预置通道需在构建时登记，且须同发布者签名。下载包先验证 GitHub 附件摘要，解压后比对内嵌摘要，写入受保护的版本子目录后复读，再核验发布者和架构。切换和恢复已登记版本时重新验证。请勿将测试包用于生产。

## 0.1.4 提权和开发边界

正式链路为 asInvoker → 校验 → runas → 受保护目录。先检查受保护的 Program Files 一级目录、依赖和固定签名，提权后复验，再从 ProgramData 下 Kazenlo/bin 启动 AvenRoute.exe。旧小写文件只有在受保护、发布者和驱动可验证时才迁移，先移到临时名，复制新文件，验证后清理临时名。遇到冲突或失败停止启动。保留故障现场，由管理员核实后归档受保护目录并修复安装。

TokenElevation 判断令牌状态。启动 SID 通过环境变量和 UAC 参数传递，只用于提示和限制自动写入，不用于授权。系统代理跟随当前提权账户，跨账户禁用代理修改与自动恢复。拖放只接受单个本地 YAML/TOML 且需要确认。高权限窗口无法拖放时使用文件选择器。

KAZENLO_DEV_TRUST 默认 OFF，仅通过 build-windows.ps1 -DevTrust 显式开启 Debug。开发版使用应用目录中的 AvenRoute.exe、wintun.dll、kazenlo_native.dll 和 dev-profile，跳过发布签名与哈希验证，不部署到 ProgramData、不自动提权、不在线升级。只在可信开发目录下以普通权限运行。Release 构建强制 OFF。-TestSigning 仅供隔离验收，不能用于发布。发布前对最终目录和压缩包执行 scripts/verify-windows-assets.ps1。线上发布检查是事后复核，不会撤销已发布资产。

--launch-sid 和 KAZENLO_LAUNCH_SID 仅提示跨账户启动，调用方可指定，不参与提权或鉴权。

## 0.1.5 内核更新

生产构建传入 -UpdatePublicKey（32 字节 Ed25519 原始公钥的标准 Base64）、-SigningThumbprint 和 -TimestampServer。私钥保存在独立离线签名设备，不能进入仓库、客户端或日志。轮换时先分发包含新公钥并由原 Authenticode 发布者签名的客户端，再用新密钥签署更新。旧客户端无法验证新清单时应升级客户端。

稳定 Release 附件 update.json 包含 payload、signature 两个 Base64 字段。签名覆盖解码后的原始 UTF-8 JSON 字节。内部字段 version、min_client 是三段数字字符串，channel 为 stable，issued_at 为 Unix 秒，url 为对应标签的 AvenRoute-版本-windows-x86_64.zip 官方下载地址。sha256 为已签名 AvenRoute.exe 摘要，archive_sha256 为最终 ZIP 摘要，均使用小写十六进制。新版本必须高于运行版本与随包版本。缺少清单时仅使用编译期预设，错误签名不会回退。仅在启动新内核成功后保存版本，失败恢复原选择。测试构建不含正式密钥。版本比较依赖当前选择，不提供跨用户设置回滚的硬件单调计数器。

旧版已签名内核和清单在切换前保留备份。检查 ACL、PE、发布者、驱动后迁移，复验失败恢复。异常中断留下 .legacy 或 .previous 时先核实再修复。受保护目录的安装升级不能通过普通用户自行删除文件修复。


## Windows 0.1.6 未签名测试包

仅限普通权限。使用独立数据目录，禁止自动更新和系统代理，强制关闭 TUN，不分发 Wintun。此包不适用正式版的受信发布者保证，不能用于受保护目录内升级。构建时使用 build-windows.ps1 -PortableTest，另提供 0.1.9 内核路径和 SHA-256。默认构建仍要求正式签名，发布检查只接受此预发布的固定 ZIP 摘要。
