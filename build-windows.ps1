param(
  [string]$Flutter = 'flutter',
  [switch]$Offline
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Push-Location $PSScriptRoot
try {
  $coreVersion = '0.1.4'
  $sha = '12236FF149E9F0CB327D1C1EC8C82C8B68ECA4D03CBA9DFA476700F5B6104050'
  $asset = "AvenRoute-$coreVersion-windows-x86_64.zip"
  New-Item -ItemType Directory -Force vendor | Out-Null
  $zipPath = Join-Path $PSScriptRoot "vendor/$asset"
  if (!(Test-Path -LiteralPath $zipPath)) {
    Invoke-WebRequest "https://github.com/kurumiZafkiel12/AvenRoute/releases/download/v$coreVersion/$asset" -OutFile $zipPath
  }
  if ((Get-FileHash -LiteralPath $zipPath).Hash -ne $sha) { throw 'AvenRoute archive SHA-256 mismatch.' }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
  try {
    $entry = $archive.GetEntry('AvenRoute.exe')
    if (!$entry) { throw 'The pinned archive does not contain AvenRoute.exe.' }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $PSScriptRoot 'vendor/avenroute.exe'), $true)
  } finally {
    $archive.Dispose()
  }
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
