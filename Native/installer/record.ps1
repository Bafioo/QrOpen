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
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class QrOpenCapture {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string kind, string title);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("dwmapi.dll")] private static extern uint DwmGetWindowAttribute(IntPtr hwnd, uint attr, out Rect rect, int size);
    public static Rect CurrentWindow() {
        IntPtr hwnd = FindWindow(null, "QR-OPEN");
        Rect bounds;
        if (hwnd != IntPtr.Zero && IsWindowVisible(hwnd)
            && DwmGetWindowAttribute(hwnd, 9, out bounds, Marshal.SizeOf(typeof(Rect))) == 0) return bounds;
        return new Rect();
    }
}
'@
$frames = [Collections.Generic.List[double]]::new()
$firstTicks = [Diagnostics.Stopwatch]::GetTimestamp()
$clock = [Diagnostics.Stopwatch]::StartNew()
$firstTicks | Set-Content -LiteralPath (Join-Path $Folder 'ticks-start.txt') -Encoding ascii
$bitmap = [Drawing.Bitmap]::new($Width, $Height)
$graphics = [Drawing.Graphics]::FromImage($bitmap)
try {
    while (!(Test-Path -LiteralPath (Join-Path $Folder 'stop')) -and $clock.Elapsed.TotalSeconds -lt 16) {
        $frames.Add($clock.Elapsed.TotalSeconds)
        # Never include unrelated runner windows during the real pre-launch delay
        # or outside the current painted bounds, even if the new window moved a pixel.
        $graphics.Clear([Drawing.Color]::FromArgb(242, 242, 242))
        $bounds = [QrOpenCapture]::CurrentWindow()
        $left = [Math]::Max($X, $bounds.Left)
        $top = [Math]::Max($Y, $bounds.Top)
        $w = [Math]::Min($X + $Width, $bounds.Right) - $left
        $h = [Math]::Min($Y + $Height, $bounds.Bottom) - $top
        if ($w -gt 0 -and $h -gt 0) {
            $graphics.CopyFromScreen($left, $top, ($left - $X), ($top - $Y), [Drawing.Size]::new($w, $h))
        }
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
