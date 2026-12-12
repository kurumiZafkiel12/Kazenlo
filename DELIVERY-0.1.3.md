# Kazenlo 0.1.3 / AvenRoute 0.1.6 Windows x64 交付记录

2026-12-12 JST · Codex · **仅候选，禁止转稳定**。两仓工作分支 `fix/0.1.3-release-gate`。客户端基线 2a358e35，内核基线 6e969c9（随包源码）。审查时 v0.1.2 对应提交没有分支包含，main 落后 18 个提交，0.1.5 仅随客户端分发。本轮保留旧标签，新增分支会使历史提交重新可达。未合并 main。

## 改动索引

以下路径相对各自仓库。回滚前先停代理与 TUN，备份设置和受保护目录。在独立分支用 `git revert <SHA>` 撤销对应单项，依赖项先按表中从上到下的逆时间顺序撤回，再跑完整矩阵。内核和客户端版本、签名、清单、安装目录必须配套重建，切勿单独回退安全检查。不要改旧 Release。发布记录及已分发的文件无法收回，分支保护与本机迁移不随 git revert 撤销。

### Kazenlo

- `.github/workflows/release-integrity.yml` 检查标签所属受保护分支及资产摘要与正文。
- `.gitignore` 排除每次签名后生成的信任常量和清单。
- `CHANGELOG.md` 记录版本变化与修复动机。
- `FIX-PLAN.md` 列出基线调用点、风险与验收命令。
- `README.md` 更新构建与验证步骤。
- `SECURITY.md` 说明信任边界、便携限制和报告渠道。
- `build-windows.ps1` 绑定发布者、文件哈希、可选升级版本并签名。
- `installer/Kazenlo.iss` 安装至 Program Files 并要求管理员权限。
- `lib/app_model.dart` 约束启动路径、恢复代理、扫描残留并合并日志通知。
- `lib/clash_api.dart` 复用并释放控制器客户端，轮询请求显式长连接。
- `lib/core_process.dart` 优雅停机以 stop-file 为准并保留失败详情。
- `lib/main.dart` 仅在日志可见时监听日志更新。
- `lib/overview.dart` 显示零路由警告和恢复操作。
- `lib/proxies_page.dart` 映射细分测速错误与批量超时。
- `lib/windows_guard.dart` 桥接本机完整性校验及 SID 查询。
- `native/Cargo.lock` 同步本地 FFI 包版本。
- `native/Cargo.toml` 标记本地 FFI 0.1.3。
- `native/src/update.rs` 提取后核对预登记摘要并复读落盘内容。
- `pubspec.yaml` 声明客户端 0.1.3。
- `reproduce/http431.py` 重复验证超长头响应完整性。
- `reproduce/idle.dart` 测量隔离控制器空闲连接。
- `reproduce/overlap.py` 复现四类地址冲突。
- `reproduce/smoke.py` 同步实际内核回归脚本。
- `reproduce/verify-anytls.py` 发现 OpenSSL 并报告启动异常。
- `test/core_lifecycle_test.dart` 补充非登记版本回落和日志断言。
- `test/layout_overflow_test.dart` 验证零路由警告与日志通知开销。
- `windows/CMakeLists.txt` 将签名核心及清单放进发行目录。
- `windows/runner/CMakeLists.txt` 链接 Windows 信任校验所需库。
- `windows/runner/Runner.rc` 同步 Windows 文件版本。
- `windows/runner/main.cpp` 初始化 Flutter 前调用安全检查。
- `windows/runner/runner.exe.manifest` 使用 asInvoker 将 UAC 延至检查之后。
- `windows/runner/trust.cpp` 核验 ACL、签名、发布者和 AMD64 文件，初始化受保护目录。

单项撤销索引

```text
c9df92c fix(ci): verify published digests outside tracked dist directories
22b990c fix(reproduce): stress the oversized HTTP header response
331575b fix(docs): document update pins and test prerequisites
f83fb76 fix(trust): check nested runtime ACLs before elevation
c554cb1 feat(update): embed approved signed kernel versions at build time
01bbaf3 fix(polling): use package import and stdout in the idle harness
f8f544c fix(tun): reproduce four capture conflicts against the packaged core
83b999c fix(logs): cover hidden and visible log pressure
dc20a76 fix(polling): request persistent connection snapshots
9982407 feat(release): prepare Kazenlo 0.1.3 and pin core 0.1.6
65169d3 fix(recovery): isolate backup by SID and rebind proxy after rollback
b284f0f fix(reproduce): locate OpenSSL and explain execution failures
9cbba95 fix(polling): reuse and dispose controller clients per runtime
1221225 fix(logs): isolate visible log updates and cache immutable snapshots
e30fd90 fix(probes): distinguish connection stages and bound batch duration
7ae02af fix(overview): warn when TUN captures zero networks
300e260 fix(ci): check protected tag ancestry and release digests
7b19a38 fix(tun): scan on startup and request orderly stop before timeout
10a72fe fix(docs): explain protected installation and trust recovery
ec9fdde fix(update): reject unknown kernel releases and verify staged bytes
8fe3bad fix(trust): gate elevation and child launch on pinned signed assets
79e1937 fix(storage): isolate the Windows kernel and ignore unregistered versions
b4a75eb docs: add fix plan for 0.1.3
```

### AvenRoute

- `.github/workflows/build.yml` 标签构建检查已有发布，避免改动现有资产。
- `.github/workflows/release-integrity.yml` 检查标签所属受保护分支及资产摘要与正文。
- `CHANGELOG.md` 记录版本变化与修复动机。
- `Cargo.lock` 同步内核包版本。
- `Cargo.toml` 标记内核 0.1.6。
- `README.md` 更新构建与验证步骤。
- `src/api.rs` 限制控制器长连接范围并逐次鉴权。
- `src/config.rs` 向启动校验提供端点信息。
- `src/dns.rs` 仅对动态端口的 UDP 冲突重试。
- `src/inbound.rs` 限制错误响应尾部读取，降低 Windows 重置概率。
- `src/main.rs` 接入启动冲突检查、恢复命令和控制台结束信号。
- `src/outbound/mod.rs` 记录解析、连接、TLS、鉴权和探测阶段。
- `src/outbound/tls.rs` 错峰并发拨号并约束单地址等待。
- `src/tun.rs` 检查 CIDR 交集并按路由更新恢复记录。
- `src/tun/journal.rs` 持久化路由意图并验证原进程和接口身份。

单项撤销索引

```text
684da8d fix(ci): verify published digests outside tracked dist directories
e19d921 fix(http): flush oversized header errors before bounded shutdown
2fad07d fix(release): preserve published assets on tag builds
7a3668c fix(tun): share recovery journal across approved updates
fefa835 fix(dns): retry dynamic TCP ports when UDP is occupied
10ff813 fix(api): reuse authenticated connection polling sockets
d519944 feat(release): set AvenRoute version to 0.1.6
3d1fb4f fix(probes): stagger upstream dials and track redacted probe phases
aa434bd fix(ci): check protected tag ancestry and release digests
2b4bebe fix(tun): journal owned routes and recover after owner exit
747277e fix(tun): reject conflicting capture networks before adapter creation
```

## 验收矩阵

PowerShell 中客户端目录为工作目录，`$exe = "$env:KAZENLO_TEST_BUNDLE/avenroute.exe"`，见 README 的准备命令。Rust 在 VS x64 开发者环境运行。详细结果取自本机，Windows 受保护目录验收需另行执行。

|#|命令或操作|关键输出与结论|
|---|---|---|
|1|内核目录 `cargo test --locked -q`|test result: ok. 79 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 1.41s|
|2|`py reproduce/smoke.py $exe`|PASS [legacy TOML]: 16 checks · PASS [Mihomo YAML + Mixed + UDP + Upstream + Clash API]: all checks passed · PASS [DNS]: UDP/TCP, forwarding, Fake-IP routing and reload|
|3|`cargo test --locked -q --manifest-path native/Cargo.toml`|test result: ok. 7 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.72s|
|4|`flutter analyze --no-pub`|No issues found! (ran in 5.7s)|
|5|`flutter test --no-pub --reporter expanded`|00:15 +14 ~2: All tests passed!（两项 Linux 专用跳过）|
|6|受保护目录替换后重启|UNVERIFIED，当前令牌未提权，未部署 ProgramData 实例。|
|7|`flutter test test/core_lifecycle_test.dart`|00:15 +14 ~2: All tests passed!（全套含生命周期用例）。%TEMP%\\x、%TEMP%\\evil、99.0.0 回落随包版本并断言日志。真实提权进程路径 UNVERIFIED。|
|8|`icacls C:\ProgramData\Kazenlo\bin`|The system cannot find the path specified. Successfully processed 0 files; Failed processing 1 files。UNVERIFIED|
|9|`signtool verify /pa /all` 逐个检查三文件|三次 Number of errors: 1，certificate which is not trusted by the trust provider. 测试证书未被本机信任。正式信任 UNVERIFIED。|
|10|`py tests/windows_tun_startup.py $exe`（内核目录）|PASS: missing DLL, unrelated working-directory DLL, invalid app-local DLL, no false readiness, port released。强杀后实时清理 UNVERIFIED。|
|11|`py reproduce/overlap.py $exe`|四次退出 1，分别为 203.0.113.0/24 与 代理服务器 (203.0.113.5/32)、223.5.5.0/24 与 DNS (223.5.5.5/32)、198.18.0.0/15 与 TUN IPv4、10.2.0.0/16 与 DIRECT (10.0.0.0/8) 重叠。|
|12|`flutter test test/layout_overflow_test.dart`|zero capture routes display a warning 通过，断言「未接管任何网段」。|
|13|内核 `cargo test --locked stagger -- --nocapture`|stagger success in 257.5603ms。首个连接用挂起 future 模拟，第二个使用本地 TCP。|
|14|`flutter test test/layout_overflow_test.dart`|100 lines/s: visible=6, hidden=0, root=0。计数为通知次数，真实 GPU 帧时间 UNVERIFIED。|
|15|`dart reproduce/idle.dart $exe`|基线 seconds=605, polls=150, TIME_WAIT=28。修复后 seconds=602, polls=150, TIME_WAIT=0（在 journal 目录与 431 收尾修复前测得，轮询代码未变）。隔离控制器，4 秒间隔，未叠加其他 UI 负载。|

`py reproduce/verify-anytls.py $exe` 实测 local-anytls {'delay': 9} / local-anytls {'delay': 2}，stop marker clean exit, local backend: independent TLS wire fixture。未访问私人订阅，无法据此保证远程入口可达。

## 兼容性和手动验收

仅在一次性 Windows x64 虚拟机快照中使用测试包。核对独立取得的测试证书指纹和包摘要，使用隔离测试信任链或正式证书重新构建。本机没有添加根信任。无信任时会阻止启动。测试版请勿部署到生产。

1. 在普通账户从 Downloads 打开便携目录，确认风险提示、无提权。管理员安装到 Program Files，普通方式启动，验证签名成功后 UAC、首次初始化及无风险提示。便携版要求完整文件放在 Program Files 一级子目录且目录和文件仅管理员可写。不能从用户目录直接提权。原安装目录不会被自动删除。
2. 管理员 PowerShell 运行下列检查。确认 SYSTEM、Administrators 完全控制，Users 只读执行。普通权限尝试覆盖应先被 ACL 拒绝。另在快照中由管理员备份并修改受保护副本一个字节，再以普通权限启动，应提示文件被修改或来源不可信并且没有 UAC。恢复快照后继续。

```powershell
$bin = "$env:ProgramData\Kazenlo\bin"
icacls $bin
Set-Location "$env:ProgramFiles\Kazenlo"
'Kazenlo.exe','avenroute.exe','kazenlo_native.dll' | ForEach-Object { signtool verify /pa /all $_ }
```

3. 退出后备份用户 settings.json，仅将 version 分别改为字符串 `%TEMP%\x`、`%TEMP%\evil`，在后者目录放无害测试副本。开机后查看忽略记录并在管理员 PowerShell 用 `Get-Process avenroute | Select-Object Path` 核实 ProgramData 路径。旧 kernels 尝试改名为 kernels.retired，失败时仍忽略。确认无旧版依赖后手动归档。原用户可写的代理备份不再自动恢复。受保护备份按 Windows 用户 SID 隔离。
4. 仅在隔离网卡上用 `tun: {enable: true, auto-route: true, route-address: [203.0.113.0/24]}` 和无重叠配置。启动后分别在两次试验中用任务管理器结束 avenroute.exe、Kazenlo.exe。每次立即执行下列命令，再启动检查残留提示、一键恢复或下次 TUN 启动的 TUN-RECOVERED 计数、重建及正常退出。强杀不会执行析构，当前没有常驻外部看护进程。若系统未即时回收，必须记录即时验收失败。没有可信 journal 的路由不自动删除。

```powershell
netsh interface ipv4 show route | Select-String '203.0.113.0'
netsh interface ipv6 show route | Select-String AvenRoute
Get-NetAdapter -IncludeHidden | Where-Object Name -Match AvenRoute
Get-Content "$env:ProgramData\Kazenlo\tun-routes.json" -ErrorAction SilentlyContinue
```

5. 在签名测试机用已登记的更高版本执行检查、下载、应用、重启和篡改拒绝。当前没有登记后续正式资产，端到端升级 UNVERIFIED。用 Flutter profile 和 DevTools Performance 录制每秒 100 行、切换页面 60 秒，检查连续长帧。用资源监视器复核完整客户端空闲十分钟的控制器连接。
6. TUN 仅接管显式 CIDR。启动时验证静态 DIRECT 网段、DNS、代理和监听端点。无法解析的域名告警，后续网络变化需重启复查。TUN 强杀、重启与关闭会话仍需管理员实测。未改节点协议、视觉或依赖版本。

## 失败及复验记录

- 首次并行测试复用运行中 exe，Copy-Item 报文件占用。隔离每个测试副本后复跑。
- Windows 动态 TCP 范围 1024–15000，UDP 5050 已被占用，本机独立复现 TCP bind 成功、同端口 UDP bind 返回 10013。首次 DNS 冒烟未打印失败的具体端口。改为仅端口 0 有限重试，保留固定端口失败。
- 超长请求头出现 HTTP headers too large 后 WinError 10054。错误回复后半关闭写端并有界读取尾部，保留原 431 断言。签名版 py -B reproduce/http431.py $exe 实测 PASS: 100/100 HTTP 431 responses。
- 测试签名链未受信任，未绕过验证。正式签名、实际管理员网络验收和完整 UI 性能数据是稳定发布前置条件。GitHub 如需发布客户端，正文必须包含随包 SHA256SUMS.txt 中每条校验行。


## 发布状态和校验补充

- 内核 [v0.1.6 预发布](https://github.com/kurumiZafkiel12/AvenRoute/releases/tag/v0.1.6) 源码 e19d921。源码 SHA-256 为 `4a24e1e2418b88c60260717de214002d725aa7669402fefbaf7f11bbd8e7e1d4`。首次发布校验在 mkdir dist 时因仓库已有目录而失败。后续仅修改 CI，用独立临时目录并规范 CRLF，保留原标签和资产。[对已发布资产复验通过](https://github.com/kurumiZafkiel12/AvenRoute/actions/runs/48922721987)。
- 本机从 Downloads 打开本轮便携版，通过 Windows UI Automation 实际读取到「文件被修改或来源不可信。请使用受信任的安装包并移到 Program Files。用户可写目录无法安全提权。」未进入主界面。Program Files 正向路径仍待验证。
- 本报告及下方发布说明模板由交付文档提交新增。撤销文档只影响验收记录。自动生成的清单及哈希仅适用于本地测试签名产物，正式构建后重新生成。

## 客户端 Release 说明模板

Kazenlo 0.1.3 Windows x64 搭配 AvenRoute 0.1.6。增加启动前可信来源校验、受保护的内核目录、路由日志和捕获冲突检查，改善测速诊断与空闲连接复用。

已知限制包括便携版必须使用受保护的 Program Files 子目录，TUN 仅接管显式 CIDR。管理员强杀、正式签名、真实更新及完整桌面性能尚未验收。仅候选测试。以下测试摘要正式发布前必须替换为最终包对应的校验行。

```text
73d8ff201191c31d960dbabbfe047787d5fecae7fb4780fe6b5e750a20788a45  Kazenlo-0.1.3-windows-x64-portable.zip
caf21d3725c58433e008f7e07c553757d5069979aa0f679799d28c7d797f29b0  Kazenlo-0.1.3-windows-x64-setup.exe
1ed1dd290b23422815cf4cd5f83d5d3a40c6739d1839202fb785e55f5b8bfa12  kernel-manifest.json
87d7763f65435217e1a170f455e10ee898210da9ddf07881cf26543d467016cf  signature.txt
368caac6b1c629f47d97ecad24e761a57a332bc000b3f55d187fe95fe8661d61  TEST-ONLY.cer

```
