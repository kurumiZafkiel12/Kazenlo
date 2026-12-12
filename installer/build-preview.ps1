param(
[Parameter(Mandatory)][string]$Archive,
[Parameter(Mandatory)][string]$OutputDirectory,
[string]$Compiler = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
[string]$LanguageFile
)
$ErrorActionPreference='Stop'
if ((Get-FileHash -LiteralPath $Archive).Hash -ne 'bc23128704d87868af16088bac32fd9e78e95820e9648351afe21fbbe5f5bc30') {
throw 'Expected the published Kazenlo 0.1.6 portable preview ZIP'
}
$stage=New-Item -ItemType Directory -Path (Join-Path ("$PSScriptRoot\..\build\setup") ([guid]::NewGuid().ToString()))
if (!$LanguageFile) {
  $LanguageFile=Join-Path $stage.FullName 'ChineseSimplified.isl'
  Invoke-WebRequest 'https://raw.githubusercontent.com/jrsoftware/issrc/6ef32198ef1f7b7b375cd4b6b90896c2a58eb4c2/Files/Languages/ChineseSimplified.isl' -OutFile $LanguageFile
}
if ((Get-FileHash -LiteralPath $LanguageFile).Hash -ne 'e0b0b350e2245f3c5e65586dfe43d574f6e7f06f2261149aba284954b3fc9a8d') {
  throw 'Unexpected Chinese language file'
}
$bundle=Join-Path $stage.FullName 'files'
Expand-Archive -LiteralPath $Archive -DestinationPath $bundle
$out=New-Item -ItemType Directory -Path $OutputDirectory -Force
& $Compiler "/O$($out.FullName)" "/DBundlePath=$bundle" "/DLangPath=$((Resolve-Path -LiteralPath $LanguageFile).Path)" "$PSScriptRoot\Preview-zh-CN.iss"
if ($LASTEXITCODE) {throw 'Installer compilation failed'}
