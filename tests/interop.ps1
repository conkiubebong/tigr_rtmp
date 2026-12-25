# RTMP interop with ffmpeg on localhost, both directions:
#   publish: tigr_rtmp Publisher -> `ffmpeg -listen 1`
#   ingest:  ffmpeg publisher    -> tigr_rtmp IngestServer
#   play:    `ffmpeg -listen 1`    -> tigr_rtmp Player
#   relay:   ffmpeg publisher    -> tigr_rtmp Relay -> ffmpeg and tigr_rtmp players
#   MediaMTX (-MediaMtx PATH): ffmpeg -> MediaMTX -> Player, and Publisher -> MediaMTX -> Player
# ffmpeg must decode identical frames from the source and from what arrived.
# Sibling checkouts tigr_flv, tigr_net, tigr_fs and tigr_win32 are expected next to this repo.
#   powershell -File tests\interop.ps1 -Ffmpeg PATH
param(
    [string]$Ffmpeg = $(if ($env:FFMPEG) { $env:FFMPEG } else { 'ffmpeg' }),
    [string]$Daomai = 'daomai',
    [string]$MediaMtx = $env:MEDIAMTX
)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$parent = Split-Path -Parent $root
$work = Join-Path $root 'work\interop'
New-Item -ItemType Directory -Force $work | Out-Null
$paths = @('--path', $root)
foreach ($m in 'tigr_flv', 'tigr_net', 'tigr_fs', 'tigr_win32') { $paths += @('--path', (Join-Path $parent $m)) }
foreach ($t in 'rtmp_push', 'rtmp_ingest', 'rtmp_pull', 'rtmp_relay') {
    & $Daomai build "$root\tests\$t.tg" @paths -o "$work\$t.exe"
    if ($LASTEXITCODE -ne 0) { exit 1 }
}
$log = @('-hide_banner', '-nostdin', '-loglevel', 'error', '-y')

function Get-Frames([string]$file) {
    # stream index and hash of every decoded frame, per stream (timestamps are compared separately)
    (& $Ffmpeg @log -i $file -f framemd5 -) | Where-Object { $_ -notmatch '^#' } |
        ForEach-Object { $c = $_ -split ','; '{0} {1}' -f $c[0].Trim(), $c[5].Trim() } | Sort-Object
}
function Get-Times([string]$file) {
    # packet timestamps relative to the first packet
    $rows = (& $Ffmpeg @log -copyts -i $file -c copy -f framemd5 -) | Where-Object { $_ -notmatch '^#' }
    $base = $null
    foreach ($r in $rows) { $c = $r -split ','; if ($null -eq $base) { $base = [long]$c[1] }; '{0} {1}' -f $c[0].Trim(), ([long]$c[1] - $base) }
}
function Test-Same([string]$label, [string]$src, [string]$got) {
    $a = @(Get-Frames $src); $b = @(Get-Frames $got)
    $ta = (Get-Times $src | Sort-Object) -join ';'; $tb = (Get-Times $got | Sort-Object) -join ';'
    if ($a.Count -gt 100 -and ($a -join ';') -eq ($b -join ';') -and $ta -eq $tb) { Write-Host "OK   $label ($($a.Count) identical frames and packet times)"; return $true }
    Write-Host "FAIL $label (frames $($a.Count) vs $($b.Count), times equal: $($ta -eq $tb))"
    return $false
}

$fail = 0
$port = 19350
$cases = @(
    @{ Name = 'av'; Args = @('-t', '3', '-s', '320x240', '-b:v', '600k'); Offset = 0 },
    @{ Name = 'large'; Args = @('-t', '4', '-s', '1280x720', '-b:v', '8000k'); Offset = 0 },
    # timestamps above 0xFFFFFF ms use the extended timestamp field
    @{ Name = 'extended-ts'; Args = @('-t', '3', '-s', '320x240', '-b:v', '600k'); Offset = 16780000 }
)
foreach ($case in $cases) {
    $name = $case.Name; $src = "$work\$name.flv"
    $enc = $case.Args
    & $Ffmpeg @log -f lavfi -i testsrc2=rate=30 -f lavfi -i sine=sample_rate=48000 @enc -c:v libopenh264 -g 30 -c:a aac -ac 2 $src

    # publish direction
    $port++
    $url = "rtmp://127.0.0.1:$port/live/streamkey"
    $got = "$work\$name.published.flv"
    Remove-Item $got -ErrorAction SilentlyContinue
    $srv = Start-Process $Ffmpeg -PassThru -WindowStyle Hidden -RedirectStandardError "$work\ffmpeg-server.log" -ArgumentList (($log + @('-listen', '1', '-timeout', '20', '-copyts', '-i', $url, '-c', 'copy', '-f', 'flv', "`"$got`"")) -join ' ')
    Start-Sleep -Milliseconds 1500
    $out = & "$work\rtmp_push.exe" $src $url $case.Offset
    Write-Host "     $out"
    if (-not $srv.WaitForExit(20000)) { $srv | Stop-Process -Force; Write-Host 'FAIL ffmpeg server did not exit'; $fail++ }
    if (-not (Test-Same "publish $name" $src $got)) { $fail++ }

    # ingest direction
    $port++
    $url = "rtmp://127.0.0.1:$port/live/streamkey"
    $got = "$work\$name.ingested.flv"
    Remove-Item $got -ErrorAction SilentlyContinue
    $srv = Start-Process "$work\rtmp_ingest.exe" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\ingest.log" -ArgumentList "$port `"$got`""
    Start-Sleep -Milliseconds 500
    $offset = @(); if ($case.Offset) { $offset = @('-output_ts_offset', ($case.Offset / 1000)) }
    & $Ffmpeg @log -i $src -c copy @offset -f flv $url
    if ($LASTEXITCODE -ne 0) { Write-Host "FAIL ffmpeg publisher exit $LASTEXITCODE"; $fail++ }
    if (-not $srv.WaitForExit(20000)) { $srv | Stop-Process -Force; Write-Host 'FAIL ingest did not exit'; $fail++ }
    Get-Content "$work\ingest.log" | ForEach-Object { Write-Host "     $_" }
    if (-not (Test-Same "ingest $name" $src $got)) { $fail++ }
}
# play direction against ffmpeg as the server
foreach ($case in $cases) {
    $name = $case.Name; $src = "$work\$name.flv"
    $port++
    $url = "rtmp://127.0.0.1:$port/live/streamkey"
    $got = "$work\$name.played.flv"
    Remove-Item $got -ErrorAction SilentlyContinue
    $offset = ''; if ($case.Offset) { $offset = "-output_ts_offset $($case.Offset / 1000)" }
    $srv = Start-Process $Ffmpeg -PassThru -WindowStyle Hidden -RedirectStandardError "$work\ffmpeg-play.log" -ArgumentList "$($log -join ' ') -re -i `"$src`" -c copy $offset -f flv -listen 1 $url"
    Start-Sleep -Milliseconds 1000
    $out = & "$work\rtmp_pull.exe" $url $got
    Write-Host "     $out"
    if (-not $srv.WaitForExit(10000)) { $srv | Stop-Process -Force }
    if (-not (Test-Same "play $name" $src $got)) { $fail++ }
}

# through the Tigr relay: both players wait for the stream, so each gets all of it
$src = "$work\av.flv"
$port++
$url = "rtmp://127.0.0.1:$port/live/streamkey"
$got = "$work\relay.ffmpeg.flv"; $got2 = "$work\relay.tigr.flv"
Remove-Item $got, $got2 -ErrorAction SilentlyContinue
$srv = Start-Process "$work\rtmp_relay.exe" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\relay.log" -ArgumentList "$port"
Start-Sleep -Milliseconds 500
$p1 = Start-Process $Ffmpeg -PassThru -WindowStyle Hidden -RedirectStandardError "$work\ffmpeg-relay.log" -ArgumentList "$($log -join ' ') -copyts -i $url -c copy -f flv `"$got`""
$p2 = Start-Process "$work\rtmp_pull.exe" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\pull-relay.log" -ArgumentList "$url `"$got2`""
Start-Sleep -Milliseconds 1000
& $Ffmpeg @log -re -i $src -c copy -f flv $url
if ($LASTEXITCODE -ne 0) { Write-Host "FAIL ffmpeg publisher exit $LASTEXITCODE"; $fail++ }
foreach ($p in $p1, $p2, $srv) { if (-not $p.WaitForExit(15000)) { $p | Stop-Process -Force; Write-Host 'FAIL relay case did not finish'; $fail++ } }
Get-Content "$work\relay.log", "$work\pull-relay.log" | ForEach-Object { Write-Host "     $_" }
if (-not (Test-Same 'relay -> ffmpeg player' $src $got)) { $fail++ }
if (-not (Test-Same 'relay -> tigr player' $src $got2)) { $fail++ }

# through MediaMTX: the player joins a running stream, so what it gets is a suffix of the source
if ($MediaMtx) {
    $config = "$work\mediamtx.yml"
    Set-Content $config -Encoding ascii @"
rtsp: false
hls: false
webrtc: false
srt: false
moq: false
rtmp: true
rtmpAddress: 127.0.0.1:19437
paths:
  all_others:
"@
    $mtx = Start-Process $MediaMtx -PassThru -WindowStyle Hidden -WorkingDirectory $work -RedirectStandardOutput "$work\mediamtx.log" -ArgumentList "`"$config`""
    try {
        Start-Sleep -Milliseconds 1500
        $src = "$work\live.flv"
        & $Ffmpeg @log -f lavfi -i testsrc2=rate=30 -f lavfi -i sine=sample_rate=48000 -t 10 -s 320x240 -c:v libopenh264 -g 30 -b:v 600k -c:a aac -ac 2 $src
        $all = @{}; foreach ($f in Get-Frames $src) { $all[$f] = $true }
        foreach ($who in 'ffmpeg', 'tigr') {
            $url = "rtmp://127.0.0.1:19437/live/$who"
            if ($who -eq 'ffmpeg') { $pub = Start-Process $Ffmpeg -PassThru -WindowStyle Hidden -ArgumentList "$($log -join ' ') -re -i `"$src`" -c copy -f flv $url" }
            else {
                # "realtime" paces the tags by their timestamps
                $pub = Start-Process "$work\rtmp_push.exe" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\push-mtx.log" -ArgumentList "`"$src`" $url 0 realtime"
            }
            Start-Sleep -Milliseconds 4500
            $got = "$work\mtx-$who.flv"
            Remove-Item $got -ErrorAction SilentlyContinue
            $out = & "$work\rtmp_pull.exe" $url $got
            Write-Host "     $out"
            if (-not $pub.WaitForExit(15000)) { $pub | Stop-Process -Force }
            $frames = @(Get-Frames $got)
            $video = @($frames | Where-Object { $_ -like '0 *' })
            $unknown = @($video | Where-Object { -not $all.ContainsKey($_) })
            if ($video.Count -ge 60 -and $unknown.Count -eq 0) { Write-Host "OK   mediamtx, $who publisher ($($video.Count) video frames, all from the source)" }
            else { Write-Host "FAIL mediamtx, $who publisher ($($video.Count) video frames, $($unknown.Count) unknown)"; $fail++ }
        }
        $out = & "$work\rtmp_pull.exe" rtmp://127.0.0.1:19437/live/nobody "$work\nobody.flv"
        if ($LASTEXITCODE -ne 0) { Write-Host "OK   mediamtx, missing stream refused: $out" } else { Write-Host 'FAIL missing stream accepted'; $fail++ }
    } finally { $mtx | Stop-Process -Force }
} else { Write-Host 'SKIP MediaMTX cases (-MediaMtx not given)' }
if ($fail -gt 0) { Write-Host "FAILED: $fail"; exit 1 }
Write-Host 'ALL PASSED'
