#Requires -RunAsAdministrator
param([Parameter(Mandatory)]$App,[Parameter(Mandatory)]$OldCore)
$ErrorActionPreference='Stop'
$base=Join-Path $env:ProgramData ("KazenloGate-"+[guid]::NewGuid())
$exe=Join-Path $App Kazenlo.exe
$expected=(Get-FileHash "$App\AvenRoute.exe").Hash
if((Get-FileHash $OldCore).Hash -eq $expected){throw 'Supply an older signed kernel'}
$prior=$env:KAZENLO_PROTECTED_DIR
try {
 foreach($case in 'old','tamper','acl'){
    $dir="$base-$case"
    $env:KAZENLO_PROTECTED_DIR=$dir
    New-Item -ItemType Directory $dir | Out-Null
    icacls $dir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX'
    if($LASTEXITCODE){throw 'ACL setup failed'}
    New-Item -ItemType Directory "$dir\bin" | Out-Null
    $file="$dir\bin\AvenRoute.exe"
    Copy-Item $OldCore $file
    Copy-Item "$App\wintun.dll" "$dir\bin"
    '{}' | Set-Content "$dir\kernel-manifest.json"
    if($case -eq 'tamper'){[IO.File]::WriteAllBytes($file,[byte[]](0,1,2))}
    icacls $dir /setowner '*S-1-5-32-544' /T
    if($LASTEXITCODE){throw 'Owner setup failed'}
    if($case -eq 'acl'){
        icacls "$dir\bin" /grant '*S-1-5-32-545:(OI)(CI)M'
        if($LASTEXITCODE){throw 'ACL fixture failed'}
    }
    $p=Start-Process -FilePath $exe -WindowStyle Hidden -ArgumentList '--test-protected-migration' -PassThru
    if(!$p.WaitForExit(30000)){throw 'Use a signed Debug build without DEV TRUST'}
    if(($p.ExitCode -eq 0) -ne ($case -eq 'old')){throw "$case unexpected exit $($p.ExitCode)"}
    if($case -eq 'old'){
        if((Get-FileHash $file).Hash -ne $expected){throw 'old image retained'}
        'mixed-port: 0' | Set-Content "$dir\test.yaml"
        $child=Start-Process -FilePath $file -ArgumentList "$dir\test.yaml" -WindowStyle Hidden -PassThru
        try {Start-Sleep 1; if($child.Path -ne $file){throw 'wrong path'}; $child.Path}
        finally {if(!$child.HasExited){$child.Kill()}}
    }
    "PASS $case $dir"
 }
} finally {$env:KAZENLO_PROTECTED_DIR=$prior}
