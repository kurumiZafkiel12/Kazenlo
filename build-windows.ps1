param(
  [string]$Flutter = 'flutter',
  [string]$CoreExecutable,
  [string]$CoreSha256,
  [string]$SigningThumbprint,
  [hashtable]$ApprovedUpdates = @{},
  [switch]$PortableTest,
  [switch]$DevTrust,
  [switch]$MigrationDebug,
  [string]$UpdatePublicKey,
  [string]$TimestampServer,
  [switch]$TestSigning,
  [switch]$Offline
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($CoreExecutable) { $CoreExecutable = (Resolve-Path -LiteralPath $CoreExecutable).Path }
if ($PortableTest -and ($DevTrust -or $MigrationDebug -or $TestSigning -or $SigningThumbprint -or $ApprovedUpdates.Count)) {throw 'Portable test requires a separate unsigned build'}
$oldPortable=$env:KAZENLO_PORTABLE_TEST
$env:KAZENLO_PORTABLE_TEST=if($PortableTest){'ON'}else{'OFF'}
$oldDev = $env:KAZENLO_BUILD_DEV_TRUST
$env:KAZENLO_BUILD_DEV_TRUST = if ($DevTrust) { 'ON' } else { 'OFF' }
Push-Location $PSScriptRoot
try {
  $coreVersion = '0.1.9'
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
  foreach ($folder in 'vendor','build/windows/x64/runner/Release','build/windows/x64/runner/Debug') {
    if (!(Test-Path $folder)) {continue}
    $old = @(Get-ChildItem -LiteralPath $folder -File | Where-Object Name -ieq 'AvenRoute.exe')
    if ($old.Count -gt 1) {throw "Conflicting kernel names in $folder"}
    if ($old.Count -eq 1 -and $old[0].Name -cne 'AvenRoute.exe') {
      $tempName = [guid]::NewGuid().ToString()+'.legacy'
      Rename-Item -LiteralPath $old[0].FullName -NewName $tempName
      Rename-Item -LiteralPath (Join-Path $folder $tempName) -NewName 'AvenRoute.exe'
    }
  }
  Copy-Item -LiteralPath $CoreExecutable -Destination 'vendor/AvenRoute.exe' -Force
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
  if ($UpdatePublicKey -and [Convert]::FromBase64String($UpdatePublicKey).Length -ne 32) { throw 'Expected raw Ed25519 public key in base64' }
  if (!$PortableTest -and !$UpdatePublicKey -and !$DevTrust -and !$TestSigning) {throw 'Production requires -UpdatePublicKey'}
  $env:KAZENLO_UPDATE_KEY=$UpdatePublicKey
  $env:KAZENLO_APPROVED = ($ApprovedUpdates.GetEnumerator() | ForEach-Object {
    if ($_.Key -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$' -or [version]$_.Key -le [version]$coreVersion -or $_.Value -notmatch '^[0-9a-fA-F]{64}$') {
      throw 'Invalid approved version or signed file digest.'
    }
    $_.Key + '=' + $_.Value.ToLowerInvariant()
  }) -join ','
  $cargoMode = if ($Offline) { ' --offline' } else { '' }
  $cmd = 'call "%KAZENLO_VS%\VC\Auxiliary\Build\vcvars64.bat" && cargo build --locked --release --target x86_64-pc-windows-msvc --manifest-path native/Cargo.toml' + $cargoMode
  & cmd.exe /d /c $cmd
  if ($LASTEXITCODE -ne 0) { throw "Rust 构建失败（$LASTEXITCODE）。" }

  if ($MigrationDebug -and $DevTrust) {throw 'Migration requires normal trust checks'}
  if ($DevTrust) {
    '{"development":true}' | Set-Content vendor/kernel-manifest.json -Encoding ascii
    $flags = if ($Offline) { @('--offline') } else { @() }
    & $Flutter --no-version-check pub get @flags
    if ($LASTEXITCODE) { throw 'Debug dependencies failed' }
    & $Flutter --no-version-check build windows --debug --no-pub
    if ($LASTEXITCODE) { throw 'Debug build failed' }
    return
  }
  if ($env:KAZENLO_BUILD_DEV_TRUST -ne 'OFF') {throw 'Release requires dev trust OFF'}
  if ($PortableTest) {
    $native = 'native/target/x86_64-pc-windows-msvc/release/kazenlo_native.dll'
    $pins = [ordered]@{
      Core = (Get-FileHash 'vendor/AvenRoute.exe').Hash
      Native = (Get-FileHash $native).Hash
    }
    @{version=$coreVersion; architecture='x64'; portableTest=$true; files=@{
      'AvenRoute.exe'=$pins.Core; 'kazenlo_native.dll'=$pins.Native
    }} | ConvertTo-Json | Set-Content 'vendor/kernel-manifest.json' -Encoding ascii
    $pins.Manifest = (Get-FileHash 'vendor/kernel-manifest.json').Hash
    $pins.GetEnumerator() | ForEach-Object {
      'constexpr wchar_t k' + $_.Key + '[] = L"' + $_.Value + '";'
    } | Set-Content 'windows/runner/trust_pins.h' -Encoding ascii
    $flags = if ($Offline) { @('--offline') } else { @() }
    & $Flutter --no-version-check pub get @flags
    if ($LASTEXITCODE) {throw 'Portable dependencies failed'}
    & $Flutter --no-version-check build windows --release --no-pub
    if ($LASTEXITCODE) {throw 'Portable build failed'}
    return
  }
  $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$SigningThumbprint"
  if (!$cert.HasPrivateKey) { throw 'Supply a code signing certificate thumbprint.' }
  function Sign-KazenloBinary([string]$File) {
    $options=@{}
    if (!$TestSigning) {
      if (!$TimestampServer -or $cert.Subject -match 'Local Verification|Test Certificate') {throw 'Production signing and timestamp required'}
      $options.TimestampServer=$TimestampServer
    }
    $result = Set-AuthenticodeSignature @options -FilePath $File -Certificate $cert -HashAlgorithm SHA256
    if ($result.SignerCertificate.Thumbprint -ne $cert.Thumbprint) { throw "Signing failed: $File" }
  }
  $native = 'native/target/x86_64-pc-windows-msvc/release/kazenlo_native.dll'
  Sign-KazenloBinary $native
  Sign-KazenloBinary 'vendor/AvenRoute.exe'
  $pins = [ordered]@{
    Publisher = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($cert.RawData)).Replace('-', '')
    Core = (Get-FileHash 'vendor/AvenRoute.exe').Hash
    Driver = (Get-FileHash 'vendor/wintun/bin/amd64/wintun.dll').Hash
    Native = (Get-FileHash $native).Hash
  }
  @{version=$coreVersion; architecture='x64'; updates=$ApprovedUpdates; files=@{
    'AvenRoute.exe'=$pins.Core; 'wintun.dll'=$pins.Driver; 'kazenlo_native.dll'=$pins.Native
  }} | ConvertTo-Json | Set-Content 'vendor/kernel-manifest.json' -Encoding ascii
  $pins.Manifest = (Get-FileHash 'vendor/kernel-manifest.json').Hash
  $pins.GetEnumerator() | ForEach-Object {
    'constexpr wchar_t k' + $_.Key + '[] = L"' + $_.Value + '";'
  } | Set-Content 'windows/runner/trust_pins.h' -Encoding ascii

  @(
    'struct UpdatePin { const wchar_t* version; const wchar_t* digest; };'
    'constexpr UpdatePin kUpdates[] = {'
    $ApprovedUpdates.GetEnumerator() | ForEach-Object {
      '  {L"' + $_.Key + '", L"' + $_.Value.ToUpperInvariant() + '"},'
    }
    '  {nullptr, nullptr}};'
  ) | Add-Content 'windows/runner/trust_pins.h' -Encoding ascii

  $pubFlags = if ($Offline) { @('--offline') } else { @() }
  & $Flutter --no-version-check pub get @pubFlags
  if ($LASTEXITCODE -ne 0) { throw "Flutter 依赖准备失败（$LASTEXITCODE）。" }
  if ($MigrationDebug) {
    & $Flutter --no-version-check build windows --debug --no-pub
    if ($LASTEXITCODE) {throw 'Debug migration build failed'}
    Sign-KazenloBinary 'build/windows/x64/runner/Debug/Kazenlo.exe'
    return
  }
  & $Flutter --no-version-check build windows --release --no-pub
  if ($LASTEXITCODE -ne 0) { throw "Flutter Windows 构建失败（$LASTEXITCODE）。" }
  if (!(Select-String -Path 'build/windows/x64/CMakeCache.txt' -Pattern '^KAZENLO_DEV_TRUST:BOOL=OFF$')) {
    throw 'Release requires KAZENLO_DEV_TRUST=OFF'
  }
  $entries = @(Get-ChildItem 'build/windows/x64/runner/Release' -Name | Where-Object { $_ -ieq 'AvenRoute.exe' })
  if ($entries.Count -ne 1 -or $entries[0] -cne 'AvenRoute.exe') { throw 'Expected exactly AvenRoute.exe' }
  Sign-KazenloBinary 'build/windows/x64/runner/Release/Kazenlo.exe'
  if (!$TestSigning) {
    & ./scripts/verify-windows-assets.ps1 -Directory 'build/windows/x64/runner/Release'
  } else {
    Write-Warning 'Local test signing only. Do not publish.'
  }
} finally {
  $env:KAZENLO_PORTABLE_TEST=$oldPortable
  $env:KAZENLO_BUILD_DEV_TRUST = $oldDev
  Pop-Location
}
