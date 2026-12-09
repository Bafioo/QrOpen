param(
    [Parameter(Mandatory)] [string] $Installed,
    [Parameter(Mandatory)] [string] $Build,
    [Parameter(Mandatory)] [string] $Review
)
# Invoked from smoke.ps1 after defining QrOpenWindows and its screenshot helpers.
$ErrorActionPreference = 'Stop'
$fixture = Join-Path $Build 'cloudflared.exe'
$baselineDir = Join-Path $Build 'baseline'
$baseline = Join-Path $baselineDir 'QrOpen.exe'
$installedBin = Split-Path -Parent $Installed
$installedHelper = Join-Path $installedBin 'cloudflared.exe'
$realHelper = Join-Path $installedBin 'cloudflared-real.exe'
$fixtureHome = Join-Path $env:RUNNER_TEMP 'QrOpen Synthetic Benchmark Home'
$frames = Join-Path $Build 'startup-frames'
$launcher = (Get-Process -Id $PID).Path
$trials = 12

# Restrict both versions to the fixture. The workspace holds only synthetic demo data.
New-Item -ItemType Directory -Force -Path (Join-Path $fixtureHome 'Desktop'),$frames | Out-Null
"QrOpen local CI fixture; no files are shared on the internet." |
    Set-Content -LiteralPath (Join-Path $fixtureHome 'Desktop\demo.txt') -Encoding ascii
Copy-Item -LiteralPath $fixture -Destination (Join-Path $baselineDir 'cloudflared.exe')

function Wait-Ready([Diagnostics.Process] $Process, [string] $Title = "QR-OPEN") {
    for ($i = 0; $i -lt 1000; $i++) {
        $window = [QrOpenWindows]::FindExactTitle($Title)
        if ($window -ne [IntPtr]::Zero) {
            $r = [QrOpenWindows+Rect]::new()
            if ([QrOpenWindows]::GetWindowRect($window, [ref]$r) -and
                ($r.Right - $r.Left) -ge 300 -and ($r.Bottom - $r.Top) -ge 420 -and
                [QrOpenWindows]::HasPaintedQr($r)) {
                return $window
            }
        }
        $Process.Refresh()
        if ($Process.HasExited) { throw "QrOpen exited before ready: $($Process.ExitCode)" }
        Start-Sleep -Milliseconds 10
    }
    throw 'QrOpen did not display a ready QR code.'
}

function Run-Trial([string] $Exe, [string] $Screenshot) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $startTicks = [Diagnostics.Stopwatch]::GetTimestamp()
    $process = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
    try {
        $title = if ($Exe -eq $baseline) { "QrOpen" } else { "QR-OPEN" }
        $window = Wait-Ready $process $title
        $ready = $clock.Elapsed.TotalMilliseconds
        $rect = [QrOpenWindows]::PaintedBounds($window)
        if ($rect.Right -le $rect.Left) { throw 'Unable to measure the ready QrOpen window.' }
        if ($Screenshot) { Save-Window $window $Screenshot }
        return [pscustomobject]@{ Elapsed = $ready; StartTicks = $startTicks; Bounds = $rect; Process = $process; Window = $window }
    } catch {
        if (!$process.HasExited) { Stop-Process -InputObject $process -Force }
        throw
    }
}

function Close-Trial([object] $Trial) {
    # WM_CLOSE targets the painted Tk window even when a PyInstaller launcher owns the parent PID.
    [void][QrOpenWindows]::PostMessage($Trial.Window, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
    if (!$Trial.Process.WaitForExit(6000)) {
        & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $Trial.Process.Id /T /F | Out-Null
        throw 'A benchmark process did not close normally.'
    }
}

function Run-DelayedStartup {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = Start-Process -FilePath $Installed -WorkingDirectory $installedBin -PassThru
    try {
        $window = [IntPtr]::Zero
        while ($window -eq [IntPtr]::Zero -and $clock.ElapsedMilliseconds -lt 2500) {
            $candidate = [QrOpenWindows]::FindExactTitle('QR-OPEN')
            if ($candidate -ne [IntPtr]::Zero -and [QrOpenWindows]::OwningProcess($candidate) -eq $process.Id) {
                $window = $candidate
                break
            }
            if ($process.HasExited) { throw 'QrOpen exited before opening its window.' }
            Start-Sleep -Milliseconds 10
        }
        if ($window -eq [IntPtr]::Zero) { throw 'QrOpen did not open its window independently of the delayed helper.' }
        $first = $clock.Elapsed.TotalMilliseconds
        $ready = Wait-Ready $process
        $qr = $clock.Elapsed.TotalMilliseconds
        if ($window -ne $ready -or ($qr - $first) -lt 1500) {
            throw 'The ready QR did not arrive later in the same window.'
        }
        return [ordered]@{
            helper_delay_ms = 3500
            first_visible_window_ms = [Math]::Round($first, 1)
            painted_qr_ms = [Math]::Round($qr, 1)
        }
    } finally {
        if ($window -ne [IntPtr]::Zero) {
            Close-Trial ([pscustomobject]@{ Window = $window; Process = $process })
        } elseif (!$process.HasExited) {
            & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $process.Id /T /F | Out-Null
        }
    }
}

function Test-TunnelRecovery {
    # The first subprocess exits with a QUIC error. Only HTTP/2 succeeds.
    $env:QROPEN_FIXTURE_FAILURE = 'quic'
    try {
        $recovered = Run-Trial $Installed
        Close-Trial $recovered
        return [Math]::Round($recovered.Elapsed, 1)
    } finally {
        Remove-Item Env:QROPEN_FIXTURE_FAILURE -ErrorAction SilentlyContinue
    }
}

function Summary([double[]] $Values) {
    $sorted = @($Values | Sort-Object)
    $middle = [int][Math]::Floor($sorted.Count / 2)
    if (($sorted.Count % 2) -eq 0) { $median = ($sorted[$middle - 1] + $sorted[$middle]) / 2 }
    else { $median = $sorted[$middle] }
    $p95 = $sorted[[int][Math]::Ceiling(0.95 * $sorted.Count) - 1]
    return @{ median_ms = [Math]::Round($median, 1); p95_ms = [Math]::Round($p95, 1); samples_ms = @($Values | ForEach-Object { [Math]::Round($_, 1) }) }
}

$oldPath = $env:PATH
$oldUserProfile = $env:USERPROFILE
$oldHome = $env:HOME
Move-Item -LiteralPath $installedHelper -Destination $realHelper
try {
    Copy-Item -LiteralPath $fixture -Destination $installedHelper
    $env:USERPROFILE = $fixtureHome
    $env:HOME = $fixtureHome
    $env:PATH = "$baselineDir;$env:SystemRoot\System32;$env:SystemRoot"
    $warmup = Run-Trial $baseline (Join-Path $Review 'qropen-original.png')
    Close-Trial $warmup
    $warmup = Run-Trial $Installed (Join-Path $Review 'qropen-app.png')
    $bounds = $warmup.Bounds
    Close-Trial $warmup
    $samples = @{ native = [Collections.Generic.List[double]]::new(); original = [Collections.Generic.List[double]]::new() }
    for ($i = 0; $i -lt $trials; $i++) {
        $order = if (($i % 2) -eq 0) { @('original', 'native') } else { @('native', 'original') }
        foreach ($target in $order) {
            $exe = if ($target -eq 'native') { $Installed } else { $baseline }
            $trial = Run-Trial $exe
            $samples[$target].Add($trial.Elapsed)
            Close-Trial $trial
        }
    }
    $env:QROPEN_FIXTURE_DELAY_MS = '3500'
    try { $delayed = Run-DelayedStartup }
    finally { Remove-Item Env:QROPEN_FIXTURE_DELAY_MS -ErrorAction SilentlyContinue }
    $recovery = Test-TunnelRecovery
    $report = [ordered]@{
        platform = (Get-CimInstance Win32_OperatingSystem).Caption
        cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
        baseline = 'Published Windows QrOpen.exe v1.1.0 (Python/PyInstaller)'
        candidate = 'Installed native Windows preview'
        endpoint = 'Windows process launch to the original-sized GUI with a visibly painted QR region'
        condition = 'Identical local fake tunnel process; no network tunnel or real files. Warm-cache AB/BA launches, one warmup per version. Nearest-rank p95.'
        original = (Summary $samples.original.ToArray())
        native = (Summary $samples.native.ToArray())
        delayed_tunnel = $delayed
        recovered_after_quic_exit_ms = $recovery
    }
    $report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $Review 'startup-benchmark.json') -Encoding utf8
    $report | ConvertTo-Json -Depth 4 | Write-Host

    $w = $bounds.Right - $bounds.Left
    $h = $bounds.Bottom - $bounds.Top
    $recorderArguments = '-NoProfile -File "{0}" -Folder "{1}" -X {2} -Y {3} -Width {4} -Height {5}' -f (Join-Path $PSScriptRoot 'record.ps1'),$frames,$bounds.Left,$bounds.Top,$w,$h
    $recorder = Start-Process -FilePath $launcher -ArgumentList $recorderArguments -WindowStyle Hidden -PassThru
    $actual = $null
    try {
        for ($i = 0; $i -lt 100 -and !(Test-Path -LiteralPath (Join-Path $frames 'ready')); $i++) {
            if ($recorder.HasExited) { throw 'Recording process exited before first frame.' }
            Start-Sleep -Milliseconds 100
        }
        if (!(Test-Path -LiteralPath (Join-Path $frames 'ready'))) { throw 'Recording did not start.' }
        Start-Sleep -Milliseconds 250
        $actual = Run-Trial $Installed
        Start-Sleep -Milliseconds 1600
    } finally {
        New-Item -ItemType File -Force -Path (Join-Path $frames 'stop') | Out-Null
        if (!$recorder.WaitForExit(18000)) { Stop-Process -InputObject $recorder -Force; throw 'Recording did not end.' }
        if ($actual) { Close-Trial $actual }
    }
    if ($recorder.ExitCode -ne 0 -or !(Test-Path -LiteralPath (Join-Path $frames 'startup.ffconcat'))) {
        throw 'Recording frames or timing manifest are missing.'
    }
    $report['recorded_launch_ms'] = [Math]::Round($actual.Elapsed, 1)
    $startOfVideo = [long](Get-Content -LiteralPath (Join-Path $frames 'ticks-start.txt'))
    $report['launch_offset_in_video_ms'] = [Math]::Round(($actual.StartTicks - $startOfVideo) * 1000 / [Diagnostics.Stopwatch]::Frequency, 1)
    $report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $Review 'startup-benchmark.json') -Encoding utf8
    Write-Host ('Recorded startup to ready: {0} ms' -f $report['recorded_launch_ms'])
} finally {
    $env:PATH = $oldPath
    $env:USERPROFILE = $oldUserProfile
    $env:HOME = $oldHome
    if (Test-Path -LiteralPath $installedHelper) { Remove-Item -LiteralPath $installedHelper -Force }
    Move-Item -LiteralPath $realHelper -Destination $installedHelper
}
