[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Folder,
    [Parameter(Mandatory)] [int] $X,
    [Parameter(Mandatory)] [int] $Y,
    [Parameter(Mandatory)] [int] $Width,
    [Parameter(Mandatory)] [int] $Height
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$frames = [Collections.Generic.List[double]]::new()
$clock = [Diagnostics.Stopwatch]::StartNew()
$bitmap = [Drawing.Bitmap]::new($Width, $Height)
$graphics = [Drawing.Graphics]::FromImage($bitmap)
try {
    while (!(Test-Path -LiteralPath (Join-Path $Folder 'stop')) -and $clock.Elapsed.TotalSeconds -lt 16) {
        $frames.Add($clock.Elapsed.TotalSeconds)
        $graphics.CopyFromScreen($X, $Y, 0, 0, $bitmap.Size)
        $bitmap.Save((Join-Path $Folder ('frame{0:0000}.png' -f ($frames.Count - 1))), [Drawing.Imaging.ImageFormat]::Png)
        if ($frames.Count -eq 1) { New-Item -ItemType File -Path (Join-Path $Folder 'ready') | Out-Null }
        $sleep = 40 - ($clock.Elapsed.TotalMilliseconds - $frames[$frames.Count - 1] * 1000)
        if ($sleep -gt 1) { Start-Sleep -Milliseconds ([int]$sleep) }
    }
} finally {
    $graphics.Dispose()
    $bitmap.Dispose()
}
if ($frames.Count -lt 8) { throw 'Too few actual screen frames were recorded.' }
$manifest = [Collections.Generic.List[string]]::new()
$manifest.Add('ffconcat version 1.0')
for ($i = 0; $i -lt $frames.Count; $i++) {
    $manifest.Add(("file 'frame{0:0000}.png'" -f $i))
    if ($i + 1 -lt $frames.Count) {
        $duration = ($frames[$i + 1] - $frames[$i]).ToString('0.000000', [Globalization.CultureInfo]::InvariantCulture)
        $manifest.Add("duration $duration")
    }
}
$manifest | Set-Content -LiteralPath (Join-Path $Folder 'startup.ffconcat') -Encoding ascii
