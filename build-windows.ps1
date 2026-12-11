param(
  [string]$Flutter = 'flutter',
  [string]$CoreExecutable,
  [string]$CoreSha256,
  [switch]$Offline
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($CoreExecutable) { $CoreExecutable = (Resolve-Path -LiteralPath $CoreExecutable).Path }
Push-Location $PSScriptRoot
try {
  $coreVersion = '0.1.5'
  if (!$CoreExecutable -or $CoreSha256 -notmatch '^[a-fA-F0-9]{64}$') {
    throw "Provide the Windows x64 AvenRoute $coreVersion candidate via -CoreExecutable and -CoreSha256."
  }
  if ((Get-FileHash -LiteralPath $CoreExecutable).Hash -ne $CoreSha256) {
    throw 'AvenRoute executable SHA-256 mismatch.'
  }
  $versionOutput = & $CoreExecutable --version
  if ($LASTEXITCODE -ne 0 -or $versionOutput -ne "AvenRoute $coreVersion") {
    throw "Expected AvenRoute $coreVersion."
  }
  New-Item -ItemType Directory -Force vendor | Out-Null
  Copy-Item -LiteralPath $CoreExecutable -Destination 'vendor/avenroute.exe' -Force
  $driver = Join-Path $PSScriptRoot 'vendor/wintun-0.14.1.zip'
  if (!(Test-Path -LiteralPath $driver)) {
    Invoke-WebRequest 'https://www.wintun.net/builds/wintun-0.14.1.zip' -OutFile $driver
  }
  if ((Get-FileHash -LiteralPath $driver).Hash -ne '07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51') {
    throw 'Wintun archive SHA-256 mismatch.'
  }
  Expand-Archive -LiteralPath $driver -DestinationPath vendor -Force

  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
  $env:KAZENLO_VS = & $vswhere -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -latest -property installationPath
  if (!$env:KAZENLO_VS) { throw '缺少 Visual Studio C++ x64 工具链。' }
  $cargoMode = if ($Offline) { ' --offline' } else { '' }
  $cmd = 'call "%KAZENLO_VS%\VC\Auxiliary\Build\vcvars64.bat" && cargo build --locked --release --target x86_64-pc-windows-msvc --manifest-path native/Cargo.toml' + $cargoMode
  & cmd.exe /d /c $cmd
  if ($LASTEXITCODE -ne 0) { throw "Rust 构建失败（$LASTEXITCODE）。" }

  $pubFlags = if ($Offline) { @('--offline') } else { @() }
  & $Flutter --no-version-check pub get @pubFlags
  if ($LASTEXITCODE -ne 0) { throw "Flutter 依赖准备失败（$LASTEXITCODE）。" }
  & $Flutter --no-version-check build windows --release --no-pub
  if ($LASTEXITCODE -ne 0) { throw "Flutter Windows 构建失败（$LASTEXITCODE）。" }
} finally {
  Pop-Location
}
