param([Parameter(Mandatory)] [string] $Helper)

# Probe the verified, installed binary against Cloudflare without ever pointing
# the public tunnel at QrOpen, a filesystem directory, or a user service.
# Network reachability is intentionally not an installer build requirement.
$probe = Join-Path $env:RUNNER_TEMP ('QrOpenTunnelProbe-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $probe | Out-Null
$stdout = Join-Path $probe 'stdout.txt'
$stderr = Join-Path $probe 'stderr.txt'
$previousHome = $env:HOME
$previousProfile = $env:USERPROFILE
$env:HOME = $probe
$env:USERPROFILE = $probe
$child = $null
$result = 'Cloudflare was not reachable from this runner.'
try {
    $child = Start-Process -FilePath $Helper -ArgumentList @('tunnel','--no-autoupdate','--protocol','auto','--hello-world') -WorkingDirectory $probe -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt 25) {
        $log = (Get-Content -LiteralPath $stdout,$stderr -Raw -ErrorAction SilentlyContinue) -join "`n"
        if ($log -match 'Registered tunnel connection' -and
            $log -match 'https://[a-z0-9-]+\.trycloudflare\.com\b') {
            # Do not log the generated hostname or Cloudflare's output.
            $address = $Matches[0]
            try {
                $page = Invoke-WebRequest -UseBasicParsing -Uri $address -TimeoutSec 4 -MaximumRedirection 0 -ErrorAction Stop
                if ($page.StatusCode -eq 200) { $result = 'Cloudflare registered and served its synthetic Hello World page.'; break }
            } catch {}
        }
        if ($child.HasExited) {
            $result = switch -Regex ($log) {
                'lookup|resolve' { 'Cloudflare DNS lookup failed on the runner.'; break }
                'quick tunnel provisioning failed with status (\d{3})' { 'Cloudflare rejected provisioning from the runner (HTTP ' + $Matches[1] + ').'; break }
                'x509|certificate' { 'Cloudflare TLS validation failed on the runner.'; break }
                'failed to request quick tunnel' { 'Cloudflare Quick Tunnel provisioning was unreachable from the runner.'; break }
                default { 'The Cloudflare helper exited before a public response was verified.' }
            }
            break
        }
        Start-Sleep -Milliseconds 500
    }
} finally {
    if ($child -and !$child.HasExited) {
        Stop-Process -InputObject $child -Force -ErrorAction SilentlyContinue
        [void]$child.WaitForExit(3000)
    }
    $env:HOME = $previousHome
    $env:USERPROFILE = $previousProfile
    Remove-Item -LiteralPath $probe -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Output $result
