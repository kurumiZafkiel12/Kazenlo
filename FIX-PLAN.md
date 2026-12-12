# Windows 0.1.3 修复计划

依据 AI-Workspace bf303d5 的 Hermes 全文，基线客户端 2a358e35，内核 6e969c9。以下行号指基线。每阶段运行 cargo test --locked、客户端 cargo test --locked --manifest-path native/Cargo.toml、flutter analyze、flutter test、py reproduce/smoke.py <exe>。任何失败先修复。

|项|入口与影响面|改动和风险|专项验收|
|---|---|---|---|
|P0 存储|installer/Kazenlo.iss 16,19，lib/app_model.dart 175,305,1370，native/src/update.rs 147|Program Files 和 ProgramData 受限 ACL，固定路径，旧缓存隔离。防止重解析点和用户自选内核|icacls，版本注入回归|
|P0 信任|windows/runner/runner.exe.manifest 11，main.cpp 8，lib/native.dart 20，core_process.dart 106，build-windows.ps1 17|取消加载 Flutter 前自动提权，校验签名、固定指纹和清单，拒绝可写路径提权，损坏阻断。测试证书需独立信任|signtool verify /pa /all，替换文件、Downloads 与 Program Files|
|P0 更新|app_model.dart 1518,1542，update.rs 55,159|限定清单与受保护目录，核对落盘内容，防止竞态及降级|cargo test --manifest-path native/Cargo.toml|
|P1-2|src/main.rs 69,165,202，src/tun.rs 332，src/config.rs 44|启动前校验 DNS、代理、监听、DIRECT 和自身范围，解析失败警告。注意域名多地址|cargo test windows_route|
|P1-1|src/tun.rs 262,400，src/main.rs 304，lib/core_process.dart 289|持久化路由归属、清理和关闭事件，避免误删其他接口。stop-file 不依赖 stdout|强杀后 netsh interface ipv4 show route 和 Get-NetAdapter|
|P1-3|app_model.dart 140，overview.dart 441|零路由警告，避免误判|flutter test|
|P1-4|两库 .github/workflows|保护分支祖先与发布摘要检查。旧 tag 不动|gh api 核对标签、分支保护、资产|
|P2-1|src/outbound/tls.rs 25，mod.rs 414,492,733，lib/clash_api.dart 90，proxies_page.dart 332，app_model.dart 895|错峰连接，分阶段诊断，12 并发、5 秒预算，避免泄露地址|cargo test stagger，py reproduce/verify-anytls.py <exe>|
|P2-2/3|app_model.dart 126,171,589,1237，logs_page.dart 101，main.dart 247，clash_api.dart 141|可见时合并日志、缓存快照，释放旧 HTTP 客户端，防止刷新过期状态|flutter test，DevTools 和 netstat|
|P2 补充|native/src/sysproxy.rs 57，core_process.dart 133,319，app_model.dart 1393,1486|代理备份防篡改，重试删除快照，恢复代理、延长 TUN 预算。作业对象失败保持阻断|32 前缀、代理恢复和生命周期测试|
|交付|Runner.rc 63，pubspec.yaml，Cargo.toml，CHANGELOG.md|版本 0.1.3/0.1.6，README、SECURITY、验收矩阵和回滚|Get-FileHash、两库状态|

实测三个程序均 No signature found。旧版 version 已限制三段数字，但仍信任用户目录里的高版本。/proxies 仅代理列表为空时额外轮询。Runner.rc 由 Flutter 宏提供版本号。普通权限无法直接替换受保护文件，损坏测试需管理员在独立环境布置。
