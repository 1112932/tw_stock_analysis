param(
    [int]$Port = 5000,
    [string]$PagesUrl = "https://1112932.github.io/tw_stock_analysis/"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$cloudflaredCmd = Get-Command cloudflared -ErrorAction SilentlyContinue
$cloudflaredExe = if ($cloudflaredCmd) {
    $cloudflaredCmd.Source
} else {
    @(
        "C:\Program Files (x86)\cloudflared\cloudflared.exe",
        "C:\Program Files\cloudflared\cloudflared.exe",
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\cloudflared.exe")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $cloudflaredExe) {
    Write-Host "cloudflared not found. Install it first:" -ForegroundColor Yellow
    Write-Host "  winget install --id Cloudflare.cloudflared -e" -ForegroundColor Cyan
    exit 1
}

$env:TWSTOCK_APP_MODE = "web"
$env:TWSTOCK_DATA_ROOT = $RepoRoot
$env:TWSTOCK_ANALYSES_PER_HOUR = "60"
$env:TWSTOCK_SEARCHES_PER_MINUTE = "120"
$env:PORT = "$Port"

$pythonCandidates = @(
    (Join-Path $RepoRoot ".venv\Scripts\python.exe"),
    (Get-Command python -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source),
    (Join-Path $env:LOCALAPPDATA "Programs\Python\Python311\python.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Python\Python312\python.exe")
) | Where-Object { $_ -and (Test-Path $_) }

$pythonExe = $null
$prevErrorAction = $ErrorActionPreference
$ErrorActionPreference = "Continue"
foreach ($candidate in $pythonCandidates) {
    & $candidate -c "import flask, waitress" *> $null
    if ($LASTEXITCODE -eq 0) {
        $pythonExe = $candidate
        break
    }
}
$ErrorActionPreference = $prevErrorAction
if (-not $pythonExe) {
    Write-Host "No Python environment with flask and waitress found. Run:" -ForegroundColor Yellow
    Write-Host "  pip install -r requirements.txt" -ForegroundColor Cyan
    exit 1
}

Write-Host "Starting local backend (http://127.0.0.1:$Port) using $pythonExe ..." -ForegroundColor Cyan
$backend = Start-Process -FilePath $pythonExe -ArgumentList "webui.py" -WorkingDirectory $RepoRoot -PassThru -NoNewWindow
$tunnel = $null

try {
    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/healthz" -UseBasicParsing -TimeoutSec 2
            if ($resp.StatusCode -eq 200) {
                $ready = $true
                break
            }
        } catch {
            # Wait for Flask/Waitress startup.
        }
    }
    if (-not $ready) {
        throw "Local backend startup timed out. Check if python webui.py runs cleanly."
    }

    Write-Host "Backend ready. Starting Cloudflare Tunnel..." -ForegroundColor Green
    $logFile = Join-Path $env:TEMP "twstock-cloudflared.log"
    if (Test-Path $logFile) { Remove-Item $logFile -Force }

    $tunnel = Start-Process -FilePath $cloudflaredExe -ArgumentList @("tunnel", "--url", "http://127.0.0.1:$Port", "--logfile", $logFile) -PassThru -NoNewWindow

    $tunnelUrl = $null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-Path $logFile) {
            $content = Get-Content $logFile -Raw -ErrorAction SilentlyContinue
            if ($content -match "https://[a-zA-Z0-9-]+\.trycloudflare\.com") {
                $tunnelUrl = $Matches[0]
                break
            }
        }
    }

    if ($tunnelUrl) {
        $fullUrl = "${PagesUrl}?api=$tunnelUrl"
        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Green
        Write-Host "Cloudflare Tunnel is ready! Open this URL in your browser:" -ForegroundColor Green
        Write-Host "  $fullUrl" -ForegroundColor White
        Write-Host "Backend API URL: $tunnelUrl" -ForegroundColor Cyan
        Write-Host "Press Ctrl+C to stop both Tunnel and local backend." -ForegroundColor DarkGray
        Write-Host "============================================================" -ForegroundColor Green
        Write-Host ""
        try { Set-Clipboard -Value $fullUrl } catch {}
    } else {
        Write-Host "Tunnel started. Check log for trycloudflare.com URL: $logFile" -ForegroundColor Yellow
    }

    Wait-Process -Id $tunnel.Id
} finally {
    if ($tunnel -and -not $tunnel.HasExited) {
        Stop-Process -Id $tunnel.Id -Force -ErrorAction SilentlyContinue
    }
    if ($backend -and -not $backend.HasExited) {
        Stop-Process -Id $backend.Id -Force -ErrorAction SilentlyContinue
    }
}
