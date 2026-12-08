[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$portable = Join-Path $build 'QrOpen-native-win64.zip'
$tmp = Join-Path $build 'installer-extracted'
$payload = Join-Path $build 'installer-payload'
$out = Join-Path $build 'installer'
$exe = Join-Path $payload 'bin\cloudflared.exe'
$release = '2026.12.0'
$sha256 = 'D0E5EA55D46D0D28E5B55029F5A960B08751594634EB75E43652AEEB0082BCBA'
$upstream = "https://github.com/cloudflare/cloudflared/releases/download/$release/cloudflared-windows-amd64.exe"

foreach ($path in @($tmp, $payload)) {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
}
Expand-Archive -LiteralPath $portable -DestinationPath $tmp
Move-Item -LiteralPath (Join-Path $tmp 'QrOpen') -Destination $payload
Remove-Item -LiteralPath $tmp
New-Item -ItemType Directory -Force -Path $out | Out-Null
Remove-Item -LiteralPath (Join-Path $out 'QrOpen-Setup-x64.exe') -ErrorAction SilentlyContinue
Invoke-WebRequest -UseBasicParsing -Uri $upstream -OutFile $exe
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $sha256) {
    Remove-Item -LiteralPath $exe -Force
    throw "cloudflared $release did not match the pinned upstream SHA-256."
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'cloudflared-LICENSE.txt') -Destination (Join-Path $payload 'notices')
@"
cloudflared $release (Cloudflare)
Unmodified upstream Windows x64 executable.
Source: https://github.com/cloudflare/cloudflared/tree/$release
Release asset: $upstream
SHA-256: $sha256
License: Apache License, Version 2.0 (cloudflared-LICENSE.txt).
"@ | Set-Content -LiteralPath (Join-Path $payload 'notices\cloudflared-NOTICE.txt') -Encoding utf8

$iscc = (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source
if (!$iscc) {
    $iscc = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
}
if (!(Test-Path -LiteralPath $iscc -PathType Leaf)) { throw 'Inno Setup 6 is required to build the installer.' }
& $iscc "/O$out" (Join-Path $PSScriptRoot 'QrOpen.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC exited with code $LASTEXITCODE." }
$setup = Join-Path $out 'QrOpen-Setup-x64.exe'
if (!(Test-Path -LiteralPath $setup -PathType Leaf)) { throw 'Expected installer is missing.' }
Get-FileHash -LiteralPath $setup -Algorithm SHA256
