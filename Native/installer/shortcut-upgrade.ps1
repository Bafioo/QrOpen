[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$previous = Join-Path $build 'QrOpen-Setup-v1.2.0.exe'
$current = Join-Path $build 'installer\QrOpen-Setup-x64.exe'
$install = Join-Path $build 'shortcut-upgrade'
$exe = Join-Path $install 'bin\QrOpen.exe'
$icon = Join-Path $install 'icons\QrOpen-folder-v2.ico'
$sourceIcon = Join-Path (Split-Path $root -Parent) 'images\file-folder.ico'
$desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'QrOpen.lnk'
$start = Join-Path ([Environment]::GetFolderPath('Programs')) 'QrOpen.lnk'
$oldHash = '6F4B56DAB573CBEA48EBCF594AABF1253A0920E99C8557BCF54F1C1735F84983'

Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/Bafioo/QrOpen/releases/download/v1.2.0/QrOpen-Setup-x64.exe' -OutFile $previous
if ((Get-FileHash -LiteralPath $previous).Hash -ne $oldHash) {
    throw 'The v1.2.0 installer does not match the published digest.'
}

function Install-QrOpen([string]$Setup, [string]$Log, [switch]$DesktopShortcut) {
    $flags = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART',
        ('/DIR="' + $install + '"'), ('/LOG="' + (Join-Path $build $Log) + '"'))
    if ($DesktopShortcut) { $flags += '/TASKS=desktopicon' }
    $process = Start-Process -FilePath $Setup -ArgumentList $flags -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Setup failed ($($process.ExitCode)); see $Log." }
}

$shell = New-Object -ComObject WScript.Shell
function Assert-Shortcut([string]$Link, [string]$ExpectedIcon) {
    if (!(Test-Path -LiteralPath $Link -PathType Leaf)) { throw "Missing shortcut: $Link" }
    $shortcut = $shell.CreateShortcut($Link)
    if ($shortcut.TargetPath -ne $exe) {
        throw "Unexpected target for $Link : $($shortcut.TargetPath)"
    }
    $location, $index = $shortcut.IconLocation -split ',(?=[^,]*$)', 2
    if ($location.Trim().Trim('"') -ne $ExpectedIcon -or $index.Trim() -ne '0') {
        throw "Unexpected icon for $Link : $($shortcut.IconLocation)"
    }
}

Install-QrOpen -Setup $previous -Log 'shortcut-v1.2.0.log' -DesktopShortcut
Assert-Shortcut $desktop $exe
Assert-Shortcut $start $exe

# Do not pass /TASKS to the upgrade: Setup must remember the existing desktop preference.
Install-QrOpen -Setup $current -Log 'shortcut-upgrade.log'
Assert-Shortcut $desktop $icon
Assert-Shortcut $start $icon
if ((Get-FileHash -LiteralPath $icon).Hash -ne (Get-FileHash -LiteralPath $sourceIcon).Hash) {
    throw 'The installed shortcut icon differs from the checked-in artwork.'
}

$remove = Start-Process -FilePath (Join-Path $install 'unins000.exe') -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait -PassThru
if ($remove.ExitCode -ne 0 -or (Test-Path -LiteralPath $desktop) -or
    (Test-Path -LiteralPath $start) -or (Test-Path -LiteralPath $icon)) {
    throw 'Uninstall failed to remove the icon or its shortcuts.'
}
Write-Host 'v1.2.0 upgrade replaced both shortcut icons and preserved the desktop shortcut preference.'
