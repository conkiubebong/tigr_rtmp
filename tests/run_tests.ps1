# Builds and runs the unit, socket and (when ..\tigr_tls is prepared) rtmps tests.
#   powershell -File tests\run_tests.ps1
# rtmps needs a tigr_tls checkout on which tests\run_tests.ps1 has run once (dependencies
# in work\env\modules and throwaway certificates in work\fixtures).
param([string]$Daomai = 'daomai')
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$parent = Split-Path -Parent $root
$work = Join-Path $root 'work'
New-Item -ItemType Directory -Force $work | Out-Null
$paths = @('--path', $root, '--path', (Join-Path $parent 'tigr_flv'), '--path', (Join-Path $parent 'tigr_net'))
$fail = 0
foreach ($t in 'test_rtmp', 'test_play', 'test_net', 'test_relay') {
    & $Daomai build "$root\tests\$t.tg" @paths -o "$work\$t.exe"
    if ($LASTEXITCODE -ne 0) { $fail++; continue }
    & "$work\$t.exe"; if ($LASTEXITCODE -ne 0) { $fail++ }
}
$tls = Join-Path $parent 'tigr_tls'
if (Test-Path (Join-Path $tls 'work\fixtures\server_p256.pem')) {
    foreach ($m in $tls, "$parent\tigr_x509", "$parent\tigr_rsa", "$parent\tigr_p384", "$parent\tigr_fs") { $paths += @('--path', $m) }
    foreach ($d in Get-ChildItem (Join-Path $tls 'work\env\modules') -Directory | Where-Object { $_.Name -notin 'tigr_x509', 'tigr_net' }) { $paths += @('--path', $d.FullName) }
    & $Daomai build "$root\tests\test_rtmps.tg" @paths --release -o "$work\test_rtmps.exe"
    if ($LASTEXITCODE -ne 0) { $fail++ } else {
        Push-Location $tls
        & "$work\test_rtmps.exe"; if ($LASTEXITCODE -ne 0) { $fail++ }
        Pop-Location
    }
} else { Write-Host 'SKIP test_rtmps: ..\tigr_tls\work\fixtures not found' }
if ($fail -gt 0) { Write-Host "FAILED: $fail"; exit 1 }
Write-Host 'ALL PASSED'
