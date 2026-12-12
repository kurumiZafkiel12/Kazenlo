# Kazenlo 0.1.5 / AvenRoute 0.1.8 候选交付

2026-12-12 JST · Codex · 两仓 fix/0.1.5-release-gate。基线 ba9f50cd / a4cc6e44。结论为内部验收，正式发布仍阻断。没有发布新 tag、替换旧资产或合并 main。

## 验收矩阵

Windows x64、Rust MSVC 1.100、Flutter。下表中 CORE 代表内核仓库 target/release/AvenRoute.exe，reproduce 路径相对客户端。记录为实际输出节选。

|#|检查与命令|结果|
|---|---|---|
|1|cargo test --locked -q；cargo build --locked --release|84 passed; 0 failed; 1 ignored · Finished release profile in 1m 24s|
|2|cargo clippy --locked --all-targets -- -D warnings|Finished dev profile in 20.26s，0 warning。协议参数数量和加密状态枚举使用逐项带理由的 expect，保留调用签名与内存布局。|
|3|py tests/smoke.py CORE|PASS [legacy TOML]: 16 checks · PASS [Mihomo YAML + Mixed + UDP + Upstream + Clash API]: all checks passed · PASS [DNS]: UDP/TCP, forwarding, Fake-IP routing and reload|
|4|py tests/windows_tun_startup.py CORE|PASS: missing DLL, unrelated working-directory DLL, invalid app-local DLL, no false readiness, port released|
|5|py tests/windows_recovery.py CORE|0 TUN-RECOVERED 0 / 1 TUN-RECOVERED-FAILED EOF while parsing an object at line 1 column 1 / 0 TUN-RECOVERED 0 / 0 TUN-RECOVERED 0。第二项是损坏 journal 的预期拒绝。|
|6|py reproduce/overlap.py CORE|4/4 均以 1 拒绝，来源为代理服务器 (203.0.113.5/32)、DNS (223.5.5.5/32)、TUN IPv4 (198.18.0.0/15)、DIRECT (10.0.0.0/8)|
|7|py tests/scale.py CORE|1000 RSS MB 10.4 mean CONNECT ms 3.514；10000 RSS MB 14.2 mean CONNECT ms 2.915；100000 RSS MB 49.09 mean CONNECT ms 4.783。每档 100 次未命中，MATCH,REJECT，含本机 TCP 往返。|
|8|cargo test --locked merged_first_match|test route::tests::merged_first_match ... ok。检查双向父子顺序、重复项、连续 1000 条后缀与实际序号。|
|9|py reproduce/rules_matrix.py CORE|PASS: 10/10 · PASS: 9/9 live CONNECT routes。匿名规则配合真实双库得到 declared 371 served 371 active 371 inactive 0。|
|10|scripts/test-migration.ps1|UNVERIFIED。当前 Windows 用户管理员令牌检查为 False，没有可信同发布者的两代正式签名。脚本验证替换、拒绝损坏和宽 ACL，并单独启动受保护路径的进程。|
|11|cargo test --locked geodata_aliases_and_unknown_fields；py reproduce/rules_matrix.py CORE geosite.dat Country.mmdb anonymous.json|test config::tests::geodata_aliases_and_unknown_fields ... ok。三次 declared 4 served 4 active 4 inactive 0。脱敏数据仅本机临时使用。|
|12|cargo test --locked windows_interface_roundtrip -- --nocapture；py reproduce/geo_warning.py CORE|IP_UNICAST_IF=12；Get-NetAdapter 显示 WLAN True 12。IPv4=12 IPv6=12；[warn] 无法静态校验 GEOIP/GEOSITE→DIRECT 与捕获网段的冲突（已启用出站绑定）。隔离目录未放驱动，随后按预期拒绝。实流 UNVERIFIED。|
|13|cargo test --locked --manifest-path native/Cargo.toml -- --nocapture|PASS Ed25519 0.1.8 -> 0.1.9 metadata, 7 mutations, downgrade, min_client。实际受信更新、启动失败回退 UNVERIFIED。|
|14|从 Downloads 实际启动测试包，PrintWindow|readonly015 1740x1140 DPI=144，compact015 790x810 DPI=144。只读概览显示未验证清单，启动、TUN、代理和更新全部禁用。|
|15|flutter analyze --no-pub；flutter test --no-pub --reporter expanded|No issues found! (ran in 2.8s)；+18 ~2: All tests passed! 跳过 Linux 专用测试。|
|16|cargo test --locked --manifest-path native/Cargo.toml|9 passed; 0 failed，含本地真实 ZIP 校验与解压。|
|17|scripts/verify-windows-assets.ps1 -Directory build/windows/x64/runner/Release|正式门禁 BLOCKED。三文件 dev/debug markers=0，测试证书 3 个，status=UnknownError，Test certificate rejected on AvenRoute.exe。未安装信任根。|

## OpenWrt

[Actions 日志](https://github.com/kurumiZafkiel12/AvenRoute/actions/runs/48939231982) 实测 Linux 主机 3 passed，PASS Linux TCP REDIRECT + SO_ORIGINAL_DST and direct-listener guard，PASS node exemption, no OUTPUT hook, restart and cleanup。QEMU 报 AvenRoute 0.1.8 和 PASS MIPS CONNECT relay。ELF 32-bit LSB MIPS32 rel2，musl 硬件目标 mipsel_24kc，二进制 855984 字节。OpenWrt 构建排除 ring、quinn、rustls、reqwest、maxminddb、smoltcp。只支持数字 IP 节点，透明入口仅 IPv4 TCP。没有使用私有节点或修改本机策略。归档取自 1dca2d9，随后 308902b 只更新 README 和 CHANGELOG。

## 复验和未验证项

1. 在隔离 Windows x64 管理员机准备受信同发布者证书和旧内核。运行下列命令，将签名 Debug 完整目录部署到仅管理员能写的 Program Files 一级目录后再执行测试。不要在用户目录提升权限。

```powershell
$core=(Resolve-Path ..\AvenRoute\target\release\AvenRoute.exe).Path
.\build-windows.ps1 -MigrationDebug -TestSigning -SigningThumbprint $thumb -CoreExecutable $core -CoreSha256 (Get-FileHash $core).Hash
.\scripts\test-migration.ps1 -App 'C:\Program Files\Kazenlo' -OldCore 'C:\Fixtures\0.1.7\AvenRoute.exe'
```

2. 正式构建改用 README 的公钥、生产证书、时间戳参数，执行 `./scripts/verify-windows-assets.ps1 -Directory build/windows/x64/runner/Release`。从 Program Files 启动检查 UAC、运行状态和系统代理。按 SECURITY.md 在受控发布环境提供真实的后续版本与 update.json，更新前后执行 `Get-Process AvenRoute | Select-Object Path`。再用通过签名但无法就绪的隔离测试构建检查旧版本复启和 settings.json。没有发布测试资产。
3. 管理员虚拟机开启 `tun: {enable: true, auto-route: true, route-address: [10.2.0.0/16]}` 与 `rules: ['GEOIP,CN,DIRECT','MATCH,DIRECT']`。确认告警、路由和自有测试服务器抓包出口。仅在隔离机执行 `Stop-Process -Name AvenRoute -Force`，重开后运行 `Get-NetRoute -DestinationPrefix 10.2.0.0/16` 和 `Get-NetAdapter` 核实残留，再停用 TUN。网络切换需重启。系统 DNS 使用指定接口的 DnsQueryEx，DoH 通过绑定的 TLS 连接发 HTTP/1.1，网络兼容性仍需实测。
4. OpenWrt 按 OPENWRT.md 首装，替换示例节点，在 LAN 端测试 SS 和 SS2022 真实出口，重启设备后用 `logread -e avenroute` 和 `iptables -t nat -nvL AVENROUTE` 核实 procd、节点豁免及计数，停服检查残留。尚未验证实体路由器、fw4 兼容层和真实上游。

## 兼容性、偏差与回滚

受保护目录迁移检查签名者、PE 和 ACL。旧内核和清单由运行器成对备份，复验成功再清理。安装器没有无条件删除 ProgramData 两个文件，提前删除会丢失签名证据并阻止失败回滚。版本设置只接受内置或通过复验的槽位。更新单调检查基于当前选择和随包版本，不能防止用户恢复整份旧设置。只读模式仅供查看清单。有效规则不再提供 raw，未生效规则保留原文和原因。IDN 采用 Punycode 提示，没有改变域名编码规则。

每个提交可用下表的命令在对应仓库回退。存在依赖时按表内从上到下逆时间顺序操作，跨仓库同步回退版本和门禁。回退前停止服务、备份受保护目录及用户设置。代码回退不会撤销系统路由、安装文件、已清理的旧内核或外部发布。不要回退单独的验证步骤后继续提权。

## 提交回滚命令

### AvenRoute

- `git revert 308902b` · document router and physical egress boundaries
- `git revert 1dca2d9` · run the MIPS binary through an actual CONNECT relay
- `git revert fe6c129` · skip virtual adapters and bind system DNS and HTTPS resolution
- `git revert 7114224` · describe OpenWrt installation and rollback
- `git revert 97081a0` · measure resident memory and real CONNECT misses
- `git revert bf142be` · explain ASCII Punycode requirements
- `git revert 8b885e3` · parse escaped parentheses and character classes in logical rules
- `git revert d42886e` · share compiled selectors within one config
- `git revert af1f9c3` · use the standard AvenRoute name and verify LAN lifecycle
- `git revert 1808466` · select pre-capture egress for TCP UDP and QUIC sockets
- `git revert 39048c5` · enforce warnings as errors for all Windows targets
- `git revert 2cea225` · accept geodata aliases and surface unknown fields
- `git revert d52f021` · merge indexed rules and preserve first match
- `git revert 34f2f1f` · cross compile and package OpenWrt mipsel with nightly build-std
- `git revert fbf606a` · supervise LAN redirection and exclude configured SS hosts
- `git revert e4c6360` · route Linux IPv4 TCP via the original destination
- `git revert a5bfa4f` · isolate the router dependency graph in 0.1.8

### Kazenlo

- `git revert ff037b3` · distinguish production signing inputs from offline pins
- `git revert 33ac256` · reproduce geographic warning before loading a driver
- `git revert 2dffb3a` · define signing and upgrade compatibility
- `git revert bccbc41` · build a signed debug runner with normal trust checks
- `git revert d53f192` · format the read-only overview for review
- `git revert 9bd2c0b` · specify DIRECT validation limits
- `git revert bbbf382` · authenticate future kernel manifests and recheck receipts before launch
- `git revert 16b2776` · pair Kazenlo 0.1.5 with AvenRoute 0.1.8
- `git revert 6fb5717` · permit an unprivileged manifest view and require production timestamps
- `git revert 1a0bd17` · redeploy trusted stale kernels with rollback
- `git revert fa51d8e` · clarify launch SID scope
- `git revert 51d90c8` · distinguish direct and global routing
- `git revert 9d17cec` · verify four selectors under all path aliases
- `git revert dd8e0ee` · verify compact summaries and inactive originals

## 逐文件改动

### AvenRoute

- `.github/workflows/build.yml` 接入 MIPS 归档、校验和与发布任务。
- `.github/workflows/openwrt.yml` 交叉编译并用隔离网络和 QEMU 验收。
- `CHANGELOG.md` 记录 0.1.8 行为变化。
- `Cargo.lock` 引用已锁定的 Windows 和 HTTP 组件。
- `Cargo.toml` 声明平台特性和路由器优化参数。
- `OPENWRT.md` 列出 ABI、安装、节点与清理步骤。
- `README.md` 增加路由器入口与静态检查边界。
- `openwrt/etc/avenroute.yaml` 提供必须修改的 SS 示例。
- `openwrt/etc/config/avenroute` 配置 LAN 接口。
- `openwrt/etc/init.d/avenroute` 管理 procd 自启及退出。
- `openwrt/usr/libexec/avenroute-lan` 维护 NAT 专用链和节点排除。
- `src/config.rs` 增加 DNS 别名、未知字段与 redir 端口。
- `src/dns.rs` 将系统 DNS 和各传输接入所选出口。
- `src/dns/bound.rs` 在指定接口上传输 DoH。
- `src/dns/transport.rs` 绑定 DoT 和 DoQ 套接字。
- `src/egress.rs` 按物理接口度量选路并设置套接字。
- `src/full.rs` 保留桌面入口并接入透明监听与地理冲突告警。
- `src/inbound.rs` 处理原目标转发及连接记录。
- `src/main.rs` 按构建特性选择单一入口。
- `src/openwrt.rs` 编译基础策略和常驻 TCP 监听。
- `src/outbound/direct.rs` 直连套接字使用统一出口。
- `src/outbound/grpc.rs` 应用 Clippy 建议。
- `src/outbound/http.rs` 保留协议接口并说明参数数目。
- `src/outbound/hysteria2.rs` 绑定 QUIC 端点。
- `src/outbound/mod.rs` 记录协议枚举布局理由。
- `src/outbound/reality.rs` 说明内联加密状态。
- `src/outbound/shadowsocks.rs` 复用 SS 与 SS2022 出站。
- `src/outbound/socks5.rs` 抽取共用地址编码。
- `src/outbound/tls.rs` 错峰连接使用绑定套接字。
- `src/outbound/trojan.rs` 记录适配器参数设计。
- `src/outbound/tuic.rs` 记录 QUIC 适配器参数设计。
- `src/outbound/udp.rs` 绑定 UDP 中继。
- `src/outbound/vless.rs` 记录既有接口约束。
- `src/outbound/vmess.rs` 记录内联枚举布局。
- `src/outbound/wireguard.rs` 绑定隧道对端网络接口。
- `src/redir.rs` 读取 Linux 原始 IPv4 目的地址。
- `src/route.rs` 恢复规则合并与真实索引。
- `src/route/predicate.rs` 缓存分类并识别正则字符边界。
- `src/target.rs` 共享目标解析与 SOCKS 地址编码。
- `src/tun.rs` 应用 Clippy 建议。
- `src/tun/udp_flow.rs` 绑定 TUN UDP 回程套接字。
- `tests/openwrt.sh` 验证节点旁路和重复启停。
- `tests/redir.sh` 隔离测试真实 REDIRECT。
- `tests/router_relay.py` 在模拟器内双向传输。
- `tests/scale.py` 测量 Windows 工作集与 CONNECT 时延。

### Kazenlo

- `CHANGELOG.md` 记录客户端变化。
- `DOWNLOAD.md` 解释普通权限启动限制。
- `README.md` 更新安装与构建参数。
- `SECURITY.md` 定义更新清单、密钥轮换和提示边界。
- `build-windows.ps1` 加入生产签名及调试迁移选项。
- `installer/Kazenlo.iss` 更新版本并明确迁移责任。
- `lib/app_model.dart` 修正诊断模式与静态检查说明。
- `lib/main.dart` 添加只读概览。
- `native/Cargo.lock` 锁定 Ed25519 校验依赖。
- `native/Cargo.toml` 引入 Windows 签名验证库。
- `native/src/update.rs` 优先读取签名更新清单。
- `native/src/update/signed.rs` 验证签名、版本、渠道和已安装凭据。
- `pubspec.yaml` 递增客户端与构建版本。
- `reproduce/geo_warning.py` 测试地理冲突提示。
- `reproduce/rules_matrix.py` 按字段核对生效规则并测路径别名。
- `scripts/test-migration.ps1` 准备三种受保护迁移用例。
- `scripts/verify-windows-assets.ps1` 强制生产时间戳。
- `windows/runner/Runner.rc` 同步 Windows 版本资源。
- `windows/runner/main.cpp` 传递只读状态和调试测试入口。
- `windows/runner/trust.cpp` 区分完整性与版本并复验安装槽位。
- `DELIVERY-0.1.5.md` 汇总验收证据、偏差及后续步骤。
