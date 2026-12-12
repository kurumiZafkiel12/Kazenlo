# Kazenlo 0.1.4 + AvenRoute 0.1.7 · Windows x64 验收

2026-12-12 JST · Codex。客户端基线 6263481，内核基线 e19d921 并保留后续 684da8d 的 CI 修复。两仓工作分支均为 `fix/0.1.4-release-gate`。仅交付本地候选，未修改旧标签、资产和产品 main。

## 变更入口

- A · build-windows.ps1、windows/CMakeLists.txt、installer/Kazenlo.iss、runner/trust.cpp、lib/app_model.dart、native/src/update.rs 和相关测试统一使用 AvenRoute.exe。Cargo 仍是一个同名 bin，package 保持 avenroute。迁移通过目录枚举判断真实大小写，旧名经中间名过渡，校验失败阻断。安装器覆盖旧文件。清单位于安装目录以及受保护的 Kazenlo 根目录。
- B · src/config.rs、dns/domain_set.rs、route.rs、route/predicate.rs、api.rs、main.rs、inbound.rs、tun.rs 接通 GEOSITE、嵌套逻辑、UDP 标志、逐条状态和同一匹配引擎的诊断。lib/clash_api.dart、app_model.dart、main.dart、config_page.dart 显示规则数、跳转日志及诊断。未配置控制器的 Windows YAML 使用带会话密钥的临时回环端口。
- C/D · runner 的 CMake、main.cpp、trust.cpp 与 lib/windows_guard.dart 分离显式 Debug 和 Release，使用 TokenElevation 检查令牌。跨账户时禁止自动恢复和系统代理修改。开发构建使用应用目录的 dev-profile。
- E/F · src/tun/journal.rs、tun.rs、main.rs 与 Flutter 概览识别存活、已退出和损坏记录。损坏时强制操作只隔离元数据。win32_window.cpp 和 flutter_window.cpp 投递单个本地配置文件，Flutter 确认后导入。保留原文件选择器。
- G · 两仓 release-integrity.yml、scripts/verify-windows-assets.ps1 与 .gitattributes 实施标签祖先、摘要、签名及开发标记检查，源代码归档排除历史二进制。客户端默认 Release 构建也执行本地策略。GitHub 发布事件检查发生在上传之后，正式上传前必须先对待上传资产本地执行。既有发行页面没有改写。

## 实测矩阵

使用 VS 2026 x64 命令环境、Rust MSVC、Flutter Windows。内核命令从内核目录执行。客户端命令从客户端目录执行。将 KAZENLO_TEST_BUNDLE 设为 build/windows/x64/runner/Release 的绝对路径，以下 $exe 是该目录内 AvenRoute.exe，$dll 为 kazenlo_native.dll。基线 79/0/1、FFI 7/0、Flutter 14 通过 2 跳过，三组冒烟和 TUN 启动失败测试均 PASS。

|#|命令 / 操作|关键输出|
|---|---|---|
|1|cargo test --locked -q|80 passed; 0 failed; 1 ignored|
|2|cargo build --locked --release|Finished `release` profile [optimized] target(s) in 1m 03s。目录枚举 AvenRoute.exe，版本 AvenRoute 0.1.7|
|3|py tests/smoke.py $exe|PASS [legacy TOML]: 16 checks · PASS [Mihomo YAML + Mixed + UDP + Upstream + Clash API]: all checks passed · PASS [DNS]: UDP/TCP, forwarding, Fake-IP routing and reload|
|4|py tests/windows_tun_startup.py $exe|PASS: missing DLL, unrelated working-directory DLL, invalid app-local DLL, no false readiness, port released|
|5|py -B reproduce/rules_matrix.py $exe|PASS: 10/10 · PASS: 9/9 live CONNECT routes。另测本地 provider 和非法 DST-PORT 子规则。|
|6|py -B reproduce/rules_matrix.py $exe geosite.dat Country.mmdb anonymous.json|真实库 PASS: 4/4，分别验证 cn、private、geolocation-!cn 命中和 category-ads-all 加载。两种显式路径与本地 provider 优先级通过。371 条详见下表。|
|7|cargo test --locked --manifest-path native/Cargo.toml -q|8 passed; 0 failed; 0 ignored|
|8|flutter analyze --no-pub|No issues found! (ran in 6.7s)|
|9|flutter test --no-pub --reporter expanded|00:14 +18 ~2: All tests passed!（两项 Linux 专用跳过）。含实际内核应用、诊断、复制日志来源、提示跳转、选择器按钮与存活/死亡/损坏记录状态。|
|10|py tests/windows_recovery.py $exe|0 TUN-RECOVERED 0 · 1 TUN-RECOVERED-FAILED EOF while parsing an object at line 1 column 1 · 隔离和再次执行均 0 TUN-RECOVERED 0|
|11|py reproduce/picker.py $dll|PASS: native Windows picker opened and cancelled {'value': {'path': None}}|
|12|build-windows.ps1 加 -DevTrust|Built build/windows/x64/runner/Debug/Kazenlo.exe。实际标题 Kazenlo · DEV TRUST — 未校验来源，144 DPI 宽 1740×1140 和紧凑 790×810。向测试窗口投递 WM_DROPFILES，出现文件路径及确认框。|
|13|build-windows.ps1 加 -SigningThumbprint 和 -TestSigning|Built build/windows/x64/runner/Release/Kazenlo.exe。缓存 KAZENLO_DEV_TRUST:BOOL=OFF。扫描 ASCII 和 UTF-16LE，PASS: 0 DEV TRUST markers in Release。实际启动提示文件被修改或来源不可信，要求移到 Program Files。|
|14|scripts/verify-windows-assets.ps1 -Directory $dir|负例 Development marker found in Kazenlo.exe、Test certificate rejected on AvenRoute.exe。去除历史包后的源码目录 PASS: Windows release policy。|
|15|枚举 target/release、vendor、Debug、Release 和 ZIP 条目|四处均为 AvenRoute.exe；PASS manifest 0.1.7；PASS: exactly AvenRoute.exe in ZIP|
|16|py reproduce/verify-anytls.py $exe|local-anytls {'delay': 6}，local-anytls {'delay': 0}，stop marker clean exit, local backend: independent TLS wire fixture|

首次 Debug 构建在 cmake_install.cmake:418 报 Expected one AvenRoute.exe。生成脚本中的安装前缀为未展开的生成器表达式，改用实际目标目录后两种构建均通过。首次窗口检查发现开发模式仍有在线更新文案，已修正并重新截图。

## 371 条订阅规则

只在本机提取已保存订阅的规则行，替换自定义节点目标为 DIRECT，保留顺序和匹配条件。测试使用临时目录和随机本地端口，未使用订阅凭据或探测远程节点。未随包分发私人规则或第三方数据库。数据取自 MetaCubeX/meta-rules-dat，geosite.dat SHA-256 为 b4a0b15a3f66de28a7f8f6c7bc58e2009c2497b324e6ab853483613b286ce2b8，Country.mmdb 为 507da9bf6396e9f88458bf8cd1d87bfba9bc34c10e50095ed82e46f493bb095a。

|可用数据|真实输出|
|---|---|
|均无|declared 371 served 371 active 367 inactive 4|
|只有 Country.mmdb|declared 371 served 371 active 368 inactive 3|
|只有 geosite.dat|declared 371 served 371 active 370 inactive 1|
|两库|declared 371 served 371 active 371 inactive 0|

仅给 geosite.dat 时未达到 371 生效。真实 AND 包含 NOT(GEOIP,CN,no-resolve)，国家库缺失时禁用整个条件并告警，避免把缺失数据按否定条件判为命中。普通 GEOIP 延续原有尽力查询，统计按是否已编译，不能证明每个目的地址的出口或国家库可用。规则诊断使用当前运行内核，未运行时显示最近应用的摘要。

## UNVERIFIED 和手动步骤

1. 正式签名和安装升级。在隔离 Windows x64 机器用正式受信任的同发布者签名重建，先安装旧版再覆盖安装，普通权限启动，执行以下 PowerShell。确认两目录仅一个精确大写文件，manifest 同名，进程来自受保护目录。不同发布者、未受信任或损坏旧副本应阻断，需管理员备份并修复。无正式证书，未发布客户端或内核二进制。
2. UAC。普通启动并取消一次应有提示。分别用同账户和另一管理员凭据启动。对比两次 `Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select-Object ProxyEnable,ProxyServer`，跨账户提示出现且不自动更改代理。再从普通 Explorer 拖放无敏感 YAML 到提权窗口，检查确认或回退提示并通过选择器导入。当前仅实测同级窗口消息和原生对话框打开取消。
3. TUN。隔离网卡上启用 203.0.113.0/24，分别正常退出和强杀内核，重启客户端检查有无提示、计数和一键恢复。用 `netsh interface ipv4 show route` 与 `Get-NetAdapter -IncludeHidden` 核对。没有可信记录时须人工核实路由，强制隔离不删除未知接口。
4. 正式在线升级和远端发布 CI。以登记过的正式签名包做更新演练，校验归档、文件名、签名、重启和回滚。合并到受保护分支后才可在批准时创建新标签。未运行新标签和发布事件。未覆盖完整浅色、RTL、无障碍及 Linux 实机矩阵。

```powershell
foreach ($dir in "$env:ProgramFiles\Kazenlo","$env:ProgramData\Kazenlo\bin") {
  $names = @(Get-ChildItem -LiteralPath $dir -Name | Where-Object { $_ -ieq 'AvenRoute.exe' })
  if ($names.Count -ne 1 -or $names[0] -cne 'AvenRoute.exe') { throw 'case mismatch' }
}
Get-Process AvenRoute | Select-Object Path
Get-Content "$env:ProgramData\Kazenlo\kernel-manifest.json"
icacls "$env:ProgramData\Kazenlo\bin"
```
