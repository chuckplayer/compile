<#
.SYNOPSIS
    Starts or stops a local HTTP server for this project so index.html can
    load cards.json/protocols.json without file:// CORS errors.

.EXAMPLE
    .\serve.ps1
    Starts the server on the default port (8090) and prints the URL to open.

.EXAMPLE
    .\serve.ps1 -Port 5500
    Starts the server on a custom port.

.EXAMPLE
    .\serve.ps1 -Stop
    Stops the running server.
#>
param(
    [int]$Port = 8090,
    [switch]$Stop,
    [switch]$Worker
)

$root = $PSScriptRoot
$pidFile = Join-Path $root ".server.pid"

$mimeTypes = @{
    ".html" = "text/html"
    ".htm"  = "text/html"
    ".css"  = "text/css"
    ".js"   = "application/javascript"
    ".json" = "application/json"
    ".ico"  = "image/x-icon"
    ".png"  = "image/png"
    ".jpg"  = "image/jpeg"
    ".jpeg" = "image/jpeg"
    ".svg"  = "image/svg+xml"
    ".gif"  = "image/gif"
}

# Internal mode: actually run the listener loop. Launched hidden by the
# start path below; not meant to be passed by hand.
if ($Worker) {
    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://localhost:$Port/")
    $listener.Start()

    while ($listener.IsListening) {
        try {
            $context = $listener.GetContext()
        } catch {
            break
        }

        $request = $context.Request
        $response = $context.Response

        $relativePath = [Uri]::UnescapeDataString($request.Url.AbsolutePath.TrimStart('/'))
        if ([string]::IsNullOrEmpty($relativePath)) { $relativePath = "index.html" }

        $filePath = Join-Path $root $relativePath

        if (Test-Path $filePath -PathType Leaf) {
            $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
            $contentType = $mimeTypes[$ext]
            if (-not $contentType) { $contentType = "application/octet-stream" }

            $bytes = [System.IO.File]::ReadAllBytes($filePath)
            $response.ContentType = $contentType
            $response.ContentLength64 = $bytes.Length
            $response.OutputStream.Write($bytes, 0, $bytes.Length)
        } else {
            $response.StatusCode = 404
            $notFoundBytes = [System.Text.Encoding]::UTF8.GetBytes("404 Not Found: $relativePath")
            $response.OutputStream.Write($notFoundBytes, 0, $notFoundBytes.Length)
        }

        $response.OutputStream.Close()
    }
    return
}

if ($Stop) {
    if (Test-Path $pidFile) {
        $serverPid = Get-Content $pidFile
        $proc = Get-Process -Id $serverPid -ErrorAction SilentlyContinue
        if ($proc) {
            Stop-Process -Id $serverPid -Force
            Write-Host "Stopped dev server (PID $serverPid)."
        } else {
            Write-Host "No running server found for PID $serverPid (stale PID file removed)."
        }
        Remove-Item $pidFile -Force
    } else {
        Write-Host "No dev server is currently running."
    }
    return
}

if (Test-Path $pidFile) {
    $existingPid = Get-Content $pidFile
    if (Get-Process -Id $existingPid -ErrorAction SilentlyContinue) {
        Write-Host "Dev server already running (PID $existingPid) at http://localhost:$Port/"
        Write-Host "Run '.\serve.ps1 -Stop' to stop it first if you need a different port."
        return
    } else {
        Remove-Item $pidFile -Force
    }
}

$portInUse = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($portInUse) {
    Write-Host "Port $Port is already in use by another process (PID $($portInUse[0].OwningProcess))."
    Write-Host "Pick a different port: .\serve.ps1 -Port <number>"
    return
}

$proc = Start-Process -FilePath "powershell.exe" `
    -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Worker", "-Port", $Port `
    -WindowStyle Hidden -PassThru

Start-Sleep -Milliseconds 400

if ($proc.HasExited) {
    Write-Host "Server failed to start on port $Port (it may already be in use)."
    Write-Host "Pick a different port: .\serve.ps1 -Port <number>"
    return
}

Set-Content -Path $pidFile -Value $proc.Id

Write-Host "Dev server started at http://localhost:$Port/ (PID $($proc.Id))"
Write-Host "Open http://localhost:$Port/index.html in your browser."
Write-Host "Run '.\serve.ps1 -Stop' to stop it."
