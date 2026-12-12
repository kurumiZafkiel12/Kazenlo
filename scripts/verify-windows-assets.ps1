param([Parameter(Mandatory)][string]$Directory,[string]$PrereleaseTag='')
# Preview exceptions are restricted to the corresponding tag, name and digest.
$previewName='Kazenlo-0.1.6-windows-x64-unsigned-test.zip'
$previewHash='bc23128704d87868af16088bac32fd9e78e95820e9648351afe21fbbe5f5bc30'
$ErrorActionPreference='Stop'
$blocked = @('01C2D721191AF688223D291F59F054D50CA3EE31')
function Test-WindowsImage([IO.FileInfo]$Image,[bool]$Preview) {
  $bytes = [IO.File]::ReadAllBytes($Image.FullName)
  if ($bytes.Length -gt 1 -and [Text.Encoding]::Unicode.GetString($bytes,1,$bytes.Length-1).Contains('DEV TRUST')) {
    throw "Development marker found in $($Image.Name)"
  }
  foreach ($encoding in [Text.Encoding]::ASCII,[Text.Encoding]::Unicode) {
    if ($encoding.GetString($bytes).Contains('DEV TRUST')) {throw "Development marker found in $($Image.Name)"}
  }
  if ($Image.Extension -eq '.so') {return}
  $sig=Get-AuthenticodeSignature -LiteralPath $Image.FullName
  $cert=$sig.SignerCertificate
  if ($cert -and ($cert.Thumbprint -in $blocked -or $cert.Subject -eq $cert.Issuer -or $cert.Subject -match 'Local Verification|Test Certificate')) {
    throw "Test certificate rejected on $($Image.Name)"
  }
  if ($PrereleaseTag -ceq 'v0.1.6-setup.1' -and !$cert -and $sig.Status -eq 'NotSigned' -and
      $Image.Name -ceq 'Kazenlo-0.1.6-windows-x64-setup-zh-CN-unsigned-test.exe' -and
      (Get-FileHash -LiteralPath $Image.FullName -Algorithm SHA256).Hash -eq '6131a68e2a623f90e12882ae00da1a51fcdc44e550cc3031045cdf54689b2708') {
    Write-Warning 'Unsigned Chinese installer preview only, verified by pinned digest'
    return
  }
  if ($Preview -and !$cert -and $sig.Status -eq 'NotSigned' -and
      $Image.Name -cin 'AvenRoute.exe','Kazenlo.exe','kazenlo_native.dll','flutter_windows.dll') {
    Write-Warning "Unsigned standard-user preview only: $($Image.Name)"
    return
  }
  if ($Image.Name -in 'AvenRoute.exe','Kazenlo.exe','kazenlo_native.dll' -and !$sig.TimeStamperCertificate) {throw "Missing timestamp for $($Image.Name)"}
  if ($sig.Status -ne 'Valid') {throw "Invalid Windows signature on $($Image.Name): $($sig.Status)"}
}
function Test-ReleaseTree([string]$Root,[int]$Depth,[bool]$Preview=$false) {
  if ($Depth -gt 3) { throw 'Nested release package limit exceeded' }
  foreach ($item in Get-ChildItem -LiteralPath $Root -Recurse -File) {
    if ($item.Extension -ieq '.zip') {
      $dest = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
      Expand-Archive -LiteralPath $item.FullName -DestinationPath $dest
      $isPreview = $Depth -eq 0 -and $PrereleaseTag -ceq 'v0.1.6' -and $item.Name -ceq $previewName -and
          (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash -eq $previewHash
      Test-ReleaseTree $dest ($Depth+1) $isPreview
    } elseif ($item.Extension -in '.exe','.dll','.so') {
      if ($item.Name -ieq 'AvenRoute.exe' -and $item.Name -cne 'AvenRoute.exe') {throw 'Wrong kernel case'}
      Test-WindowsImage $item $Preview
    }
  }
}
Test-ReleaseTree (Resolve-Path $Directory).Path 0
Write-Output 'PASS: Windows release policy'
