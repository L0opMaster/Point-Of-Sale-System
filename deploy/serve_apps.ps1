# Serves any number of Flutter web builds locally, one port each, from a
# single PowerShell process — for Windows. Uses only System.Net.HttpListener
# (built into Windows/.NET), so nothing needs to be installed.
#
# Reads apps.json (same folder as this script) for the list of apps:
#   [{"name": "...", "port": 1234, "path": "relative/or/absolute/path"}, ...]
# Add or remove apps by editing that file — no script changes needed.
#
# Every app gets the same SPA fallback every Flutter web app needs for
# client-side routing to work: an unknown path (e.g. /table/<token>) still
# serves index.html instead of 404ing.

$ErrorActionPreference = "Stop"
$Host.UI.RawUI.WindowTitle = "KAKNNEA - local web apps"

$configPath = Join-Path $PSScriptRoot "apps.json"
if (-not (Test-Path $configPath)) {
    Write-Host "ERROR: apps.json not found next to this script." -ForegroundColor Red
    exit 1
}
$apps = Get-Content $configPath -Raw | ConvertFrom-Json

$mimeMap = @{
    ".html" = "text/html"; ".htm" = "text/html"
    ".js" = "application/javascript"; ".mjs" = "application/javascript"
    ".json" = "application/json"; ".css" = "text/css"
    ".png" = "image/png"; ".jpg" = "image/jpeg"; ".jpeg" = "image/jpeg"
    ".gif" = "image/gif"; ".ico" = "image/x-icon"; ".svg" = "image/svg+xml"
    ".wasm" = "application/wasm"
    ".otf" = "font/otf"; ".ttf" = "font/ttf"; ".woff" = "font/woff"; ".woff2" = "font/woff2"
    ".webmanifest" = "application/manifest+json"
    ".map" = "application/json"; ".txt" = "text/plain"
}

# port -> resolved root directory, so the request loop can route by port.
$roots = @{}
$listener = New-Object System.Net.HttpListener
foreach ($app in $apps) {
    $root = Join-Path $PSScriptRoot $app.path
    if (-not (Test-Path $root)) {
        Write-Host "[$($app.name)] SKIPPED - build output not found at $root" -ForegroundColor Yellow
        Write-Host "[$($app.name)] Run 'flutter build web --release --dart-define=API_BASE_URL=...' for it first."
        continue
    }
    $roots[[int]$app.port] = (Resolve-Path $root).Path
    $listener.Prefixes.Add("http://+:$($app.port)/")
    Write-Host "[$($app.name)] serving $root"
    Write-Host "[$($app.name)]   -> http://+:$($app.port)/"
}

if ($roots.Count -eq 0) {
    Write-Host "No apps have a build to serve — nothing started." -ForegroundColor Red
    exit 1
}

function Start-Listening {
    $listener.Start()
}

try {
    Start-Listening
} catch [System.Net.HttpListenerException] {
    $accessDenied = $_.Exception.ErrorCode -eq 5
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = ([Security.Principal.WindowsPrincipal]$currentUser).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($accessDenied -and -not $isAdmin) {
        Write-Host "Requesting administrator permission to open these ports (one-time UAC prompt)..."
        Start-Process powershell -Verb RunAs -ArgumentList @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`""
        ) -Wait
        exit 0
    }
    Write-Host "ERROR: could not open one of the configured ports. Details:" -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}

Write-Host ""
Write-Host "$($roots.Count) app(s) running. Keep this window open. Press Ctrl+C to stop."
Write-Host ""

while ($listener.IsListening) {
    try {
        $context = $listener.GetContext()
    } catch {
        break
    }
    $request = $context.Request
    $response = $context.Response
    try {
        $root = $roots[$request.Url.Port]
        $localPath = $request.Url.LocalPath
        if ($localPath -eq "/") { $localPath = "/index.html" }
        $relative = $localPath.TrimStart('/') -replace '/', [System.IO.Path]::DirectorySeparatorChar
        $filePath = Join-Path $root $relative

        if (-not (Test-Path $filePath -PathType Leaf)) {
            $filePath = Join-Path $root "index.html"
        }

        $ext = [System.IO.Path]::GetExtension($filePath)
        $contentType = $mimeMap[$ext]
        if (-not $contentType) { $contentType = "application/octet-stream" }

        $bytes = [System.IO.File]::ReadAllBytes($filePath)
        $response.ContentType = $contentType
        $response.ContentLength64 = $bytes.Length
        $response.OutputStream.Write($bytes, 0, $bytes.Length)
    } catch {
        try { $response.StatusCode = 500 } catch {}
    } finally {
        $response.OutputStream.Close()
    }
}

$listener.Stop()
