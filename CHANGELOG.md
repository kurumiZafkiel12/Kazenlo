# Changelog

## 0.1.6

提供普通权限运行的未签名 Windows x64 便携测试包。随包 AvenRoute 0.1.9 支持 MRS，独立配置目录，默认 Mixed 端口 17890。此包禁用管理员功能、系统代理和自动更新。

## 0.1.5

保留可信旧内核以便迁移失败回滚。便携只读模式可查看清单。为未来更新加入 Ed25519 验签，生产包要求时间戳。说明 Global、Direct 短路和 TUN 静态检查边界。

## 0.1.4 Windows candidate

- Preserve AvenRoute.exe case through build, migration, manifest and update.
- Show inactive rules with raw log entries and live domain/IP diagnostics.
- Isolate Debug trust, check token elevation and prevent cross-account automatic proxy writes.
- Check journal ownership and expose corruption. Confirm dropped files and retain the file picker.
- Check published hashes, signatures and development markers.


## 0.1.3 Windows release gate

- Verify publisher, AMD64 images, hashes and ACLs before UAC and kernel execution. Use Program Files and protected ProgramData storage to isolate trusted code from user profiles.
- Ignore unregistered releases, archive the retired cache and isolate system proxy backups by SID. Rebind after rollback to avoid a stale proxy port.
- Surface zero-route TUN and recovery actions. Allow more startup time and request orderly shutdown during startup races.
- Distinguish probe phases with a five-second budget and groups of twelve. Batch visible log updates and reuse HTTP clients to reduce redundant work.
- Check release ancestry and checksums. Report OpenSSL discovery errors in the loopback fixture.

## 0.1.2 Windows candidate

- Request administrator privileges on Windows startup.
- Default to the simplified workspace, reuse theme data, and suspend controller polling when the window or its runtime pages are hidden.
- Use HTTPS for manual latency checks, allow longer round trips and report which probe stage times out.
- Bundle the AvenRoute v0.1.5 candidate for scoped Windows TUN routes and graceful stop. The TUN switch applies to the current profile at runtime and preserves its YAML text.

## 0.1.1 Windows candidate

- Port the Hermes glass workspace to Windows x64.
- Bundle AvenRoute v0.1.4 and official Wintun for Windows.
- Recognize the current AvenRoute release and executable casing in the updater.
