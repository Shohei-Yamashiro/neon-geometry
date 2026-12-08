<#
.SYNOPSIS
    Serves the browser build (build/web, from tools/export/export_web.ps1) on http://localhost:8060/ and
    opens it in the default browser, to check it before it is uploaded anywhere.
.DESCRIPTION
    A Web export cannot be opened as a file (file://): the browser refuses to load the .wasm and .pck that way.
    This serves the folder with the right types (.wasm as application/wasm) using only Windows PowerShell.
    Close the window to stop it. Pass -Root to serve another folder.
.EXAMPLE
    tools\serve-web.cmd
    powershell -ExecutionPolicy Bypass -File tools/serve-web.ps1 -Root build/web -Port 8060
#>
param(
    [string]$Root = (Join-Path (Split-Path -Parent $PSScriptRoot) 'build/web'),
    [int]$Port = 8060,
    [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
if (-not (Test-Path (Join-Path $Root 'index.html'))) {
    Write-Host "ERROR: $Root has no index.html. Run tools\export\export_web.cmd first." -ForegroundColor Red
    exit 1
}
$types = @{
    '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript'; '.wasm' = 'application/wasm'
    '.pck' = 'application/octet-stream'; '.png' = 'image/png'; '.ico' = 'image/x-icon'
    '.json' = 'application/json'; '.svg' = 'image/svg+xml'
}
$prefix = "http://localhost:$Port/"
$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add($prefix)
$listener.Start()
Write-Host "Serving $Root at $prefix (close this window to stop)" -ForegroundColor Cyan
if (-not $NoBrowser) { Start-Process "${prefix}index.html" }
try {
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        $response = $context.Response
        try {
            $relative = [Uri]::UnescapeDataString($context.Request.Url.AbsolutePath.TrimStart('/'))
            if ($relative -eq '') { $relative = 'index.html' }
            $path = [System.IO.Path]::GetFullPath((Join-Path $Root $relative))
            # Only files inside the served folder.
            if (-not $path.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $path -PathType Leaf)) {
                $response.StatusCode = 404
            } else {
                $ext = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
                $response.ContentType = if ($types.ContainsKey($ext)) { $types[$ext] } else { 'application/octet-stream' }
                $response.AddHeader('Cache-Control', 'no-store')
                $bytes = [System.IO.File]::ReadAllBytes($path)
                $response.ContentLength64 = $bytes.Length
                $response.OutputStream.Write($bytes, 0, $bytes.Length)
            }
        } catch {
            $response.StatusCode = 500
        } finally {
            $response.Close()
        }
    }
} finally {
    $listener.Stop()
}
