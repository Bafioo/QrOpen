$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\build')).Path
$folder = Join-Path $root 'baseline'
New-Item -ItemType Directory -Force -Path $folder | Out-Null
$exe = Join-Path $folder 'QrOpen.exe'
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/Bafioo/QrOpen/releases/download/v1.1.0/QrOpen.exe' -OutFile $exe
$expected = '15F193D97D7AEF7115C3416B862946D00481EEC38A00A676881D3FBDF34E5343'
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $expected) {
    Remove-Item -LiteralPath $exe -Force
    throw 'The downloaded QrOpen v1.1.0 executable did not match the published digest.'
}
Write-Host 'Published Python v1.1.0 Windows executable downloaded and SHA-256 verified.'
