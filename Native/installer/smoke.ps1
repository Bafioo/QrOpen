[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class QrOpenWindows {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    public delegate bool EnumProc(IntPtr hwnd, IntPtr param);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr param);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hwnd, StringBuilder title, int max);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint id);
    public static uint OwningProcess(IntPtr hwnd) {
        uint id;
        GetWindowThreadProcessId(hwnd, out id);
        return id;
    }
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
    public static IntPtr FindExactTitle(string expected) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((hwnd, param) => {
            if (!IsWindowVisible(hwnd)) return true;
            StringBuilder title = new StringBuilder(512);
            GetWindowText(hwnd, title, title.Capacity);
            if (title.ToString() != expected) return true;
            Rect r;
            if (!GetWindowRect(hwnd, out r) || r.Right - r.Left < 160 || r.Bottom - r.Top < 160) return true;
            found = hwnd;
            return false;
        }, IntPtr.Zero);
        return found;
    }
}
'@

function Wait-Window([string]$Title, [Diagnostics.Process]$Process) {
    for ($i = 0; $i -lt 100; $i++) {
        $handle = [QrOpenWindows]::FindExactTitle($Title)
        if ($handle -ne [IntPtr]::Zero) { return $handle }
        if ($Process) {
            $Process.Refresh()
            if ($Process.HasExited) { throw "Process exited while waiting for '$Title': $($Process.ExitCode)." }
        }
        Start-Sleep -Milliseconds 200
    }
    throw "Window '$Title' did not appear."
}

function Save-Window([IntPtr]$Handle, [string]$File) {
    $rect = [QrOpenWindows+Rect]::new()
    if (![QrOpenWindows]::GetWindowRect($Handle, [ref]$rect)) { throw "Cannot measure $File" }
    $width = $rect.Right - $rect.Left
    $height = $rect.Bottom - $rect.Top
    Start-Sleep -Milliseconds 500
    $image = [Drawing.Bitmap]::new($width, $height)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $dc = $graphics.GetHdc()
        try {
            $ok = [QrOpenWindows]::PrintWindow($Handle, $dc, 2)
            if (!$ok) { $ok = [QrOpenWindows]::PrintWindow($Handle, $dc, 0) }
        } finally {
            $graphics.ReleaseHdc($dc)
        }
        $colors = [Collections.Generic.HashSet[int]]::new()
        for ($x = 10; $x -lt $width; $x += 10) {
            for ($y = 10; $y -lt $height; $y += 10) {
                [void]$colors.Add($image.GetPixel($x, $y).ToArgb())
            }
        }
        if (!$ok -or $colors.Count -lt 4) {
            $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $image.Size)
            $colors.Clear()
            for ($x = 10; $x -lt $width; $x += 10) {
                for ($y = 10; $y -lt $height; $y += 10) {
                    [void]$colors.Add($image.GetPixel($x, $y).ToArgb())
                }
            }
        }
        if ($colors.Count -lt 4) { throw "Window capture appears blank: $File" }
        $image.Save($File, [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

$build = (Resolve-Path (Join-Path $PSScriptRoot '..\build')).Path
$setup = Join-Path $build 'installer\QrOpen-Setup-x64.exe'
$preview = Join-Path $build 'review'
$install = Join-Path $env:RUNNER_TEMP 'QrOpen Installed Smoke'
if (Test-Path -LiteralPath $install) { throw 'Smoke destination already exists.' }
New-Item -ItemType Directory -Force -Path $preview | Out-Null
$env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
Remove-Item Env:TCL_LIBRARY,Env:TK_LIBRARY,Env:TCLLIBPATH -ErrorAction SilentlyContinue
$wizard = Start-Process -FilePath $setup -ArgumentList '/SP-' -PassThru
$wizardWindowProcess = $null
try {
    # Inno Setup wraps the wizard in a short-lived launcher and then a child process.
    $window = Wait-Window 'Setup - QrOpen'
    $wizardWindowProcess = Get-Process -Id ([QrOpenWindows]::OwningProcess($window))
    Save-Window $window (Join-Path $preview 'qropen-installer.png')
} finally {
    $wizard.Refresh()
    if (!$wizard.HasExited) {
        & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $wizard.Id /T /F | Out-Null
        $null = $wizard.WaitForExit(5000)
    }
    # Even if the launcher had already exited, close the actual wizard child.
    if ($wizardWindowProcess -and !$wizardWindowProcess.HasExited) {
        Stop-Process -InputObject $wizardWindowProcess -Force
        if (!$wizardWindowProcess.WaitForExit(5000)) { throw 'Setup wizard did not exit after capture.' }
    }
}

$log = Join-Path $build 'install-smoke.log'
$args = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=`"$install`" /LOG=`"$log`""
$run = Start-Process -FilePath $setup -ArgumentList $args -Wait -PassThru
if ($run.ExitCode -ne 0) { throw "Silent installation exited $($run.ExitCode) (see $log)." }
$installed = Join-Path $install 'bin\QrOpen.exe'
$helper = Join-Path $install 'bin\cloudflared.exe'
$runtime = Join-Path $install 'lib\tcl8.6\init.tcl'
$notice = Join-Path $install 'notices\cloudflared-LICENSE.txt'
$uninstall = Join-Path $install 'unins000.exe'
foreach ($file in @($installed, $helper, $runtime, $notice, $uninstall)) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing installed file: $file" }
}
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'QrOpen.lnk'
if (!(Test-Path -LiteralPath $shortcut -PathType Leaf)) { throw 'Start menu shortcut is missing.' }
$link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
if ($link.TargetPath -ne $installed) { throw "Unexpected shortcut target: $($link.TargetPath)" }
$helperInfo = & $helper --version
if ($LASTEXITCODE -ne 0 -or $helperInfo -notmatch 'cloudflared version') {
    throw 'The packaged Cloudflare helper could not report its version.'
}

$app = Start-Process -FilePath $installed -WorkingDirectory $install -PassThru
try {
    $window = Wait-Window 'QrOpen' $app
    Save-Window $window (Join-Path $preview 'qropen-app.png')
} finally {
    $app.Refresh()
    if (!$app.HasExited) {
        $null = $app.CloseMainWindow()
        if (!$app.WaitForExit(5000)) { Stop-Process -Id $app.Id -Force }
    }
}

$run = Start-Process -FilePath $uninstall -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
if ($run.ExitCode -ne 0 -or (Test-Path -LiteralPath $installed) -or (Test-Path -LiteralPath $shortcut)) {
    throw 'Silent uninstall did not remove the application and its shortcut.'
}
Write-Host 'Installer and installed GUI screenshots captured; install, launch and uninstall passed.'
