# Changelog

## 0.1.2 Windows candidate

- Request administrator privileges on Windows startup.
- Default to the simplified workspace, reuse theme data, and suspend controller polling when the window or its runtime pages are hidden.
- Use HTTPS for manual latency checks, allow longer round trips and report which probe stage times out.
- Bundle the AvenRoute v0.1.5 candidate for scoped Windows TUN routes and graceful stop. The TUN switch applies to the current profile at runtime and preserves its YAML text.

## 0.1.1 Windows candidate

- Port the Hermes glass workspace to Windows x64.
- Bundle AvenRoute v0.1.4 and official Wintun for Windows.
- Recognize the current AvenRoute release and executable casing in the updater.
