<#
.SYNOPSIS
    Syncs this repo to the work in progress, then launches the game.

.DESCRIPTION
    1. Runs play.ps1: switches to the pinned branch (.git\play-pins, added with
       play.cmd <task> -Pin; a numbered menu when 2+ are pinned), else main. Never guesses.
       If that fails (uncommitted changes, offline, ...), it shows why, waits for Enter, then launches
       what is on disk. Every sync is recorded in .git\play-sync.log (result and the commit launched).
    2. If HEAD differs from the last import (stamp in .godot\last_import_head), re-imports the
       project (--headless --import) so new assets and class_name entries load. This also covers
       pulls or branch switches made outside this script.
    3. Starts the game (or the editor with -Editor) and returns, so the console closes.

    Godot is looked up in this order: -Godot, $env:GODOT, godot on PATH, then
    D:\Godot\lib and %LOCALAPPDATA%\Godot (GUI exe preferred over *_console.exe).

.EXAMPLE
    tools\run.bat                 # full version
    tools\run-demo.bat            # demo (passes -- --demo)
    powershell -ExecutionPolicy Bypass -File tools\run.ps1 -Editor
#>
param(
    [switch]$Demo,
    [switch]$Editor,
    [switch]$NoSync,
    [string]$Godot = $env:GODOT
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot

# Read git's UTF-8 output as UTF-8 (Windows PowerShell 5.1 uses the console code page otherwise,
# which garbles Japanese commit subjects on screen and in play-sync.log).
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

function Resolve-Godot {
    if ($Godot) {
        if (-not (Test-Path $Godot -PathType Leaf)) {
            throw "Godot not found: $Godot"
        }
        return (Resolve-Path $Godot).Path
    }
    foreach ($name in @('godot', 'godot.exe')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    $libRoots = @('D:\Godot\lib', (Join-Path $env:LOCALAPPDATA 'Godot'))
    $found = @()
    foreach ($lib in $libRoots) {
        if (-not (Test-Path $lib)) { continue }
        $found += Get-ChildItem -Path $lib -Filter 'Godot_v*_win64.exe' -File -Recurse -ErrorAction SilentlyContinue
    }
    $gui = $found | Where-Object { $_.Name -notmatch 'console' } | Sort-Object Name -Descending | Select-Object -First 1
    if ($gui) { return $gui.FullName }
    $console = $found | Where-Object { $_.Name -match 'console' } | Sort-Object Name -Descending | Select-Object -First 1
    if ($console) { return $console.FullName }
    throw @"
Godot not found.
Set `$env:GODOT to the editor exe, pass -Godot <path>, or put Godot on PATH.
(Also checks D:\Godot\lib\ and %LOCALAPPDATA%\Godot\)
"@
}

function Get-Head {
    $sha = git -C $Root rev-parse HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { return '' }
    return $sha
}

try {
    $GodotExe = Resolve-Godot

    if (-not $NoSync) {
        $synced = $false
        $syncError = ''
        try {
            & (Join-Path $PSScriptRoot 'play.ps1')
            $synced = ($LASTEXITCODE -eq 0)
            if (-not $synced) { $syncError = "play.ps1 exited with code $LASTEXITCODE" }
        } catch {
            $syncError = $_.Exception.Message
            Write-Host $syncError -ForegroundColor Yellow
        }
        # Every sync is recorded, so "was it launched, and did it sync" can be answered afterwards.
        $syncLog = git -C $Root rev-parse --git-path play-sync.log 2>$null
        if ($syncLog) {
            if (-not [IO.Path]::IsPathRooted($syncLog)) { $syncLog = Join-Path $Root $syncLog }
            $result = if ($synced) { 'OK' } else { 'FAILED' }
            $entry = @("[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] sync $result, HEAD $(git -C $Root log -1 --format='%h %s' 2>$null)")
            if (-not $synced) { $entry += @($syncError -split "\r?\n" | ForEach-Object { "    $_" }) }
            Add-Content -Path $syncLog -Value $entry -Encoding UTF8 -ErrorAction SilentlyContinue
        }
        if (-not $synced) {
            # Never fall back to the old version silently: say so and wait, so the owner knows what is about to run.
            Write-Host ''
            Write-Host 'Could not sync to the latest version (reason above).' -ForegroundColor Red
            Write-Host "On disk: $(git -C $Root log -1 --format='%h %cd %s' --date=format:'%m-%d %H:%M' 2>$null)" -ForegroundColor Yellow
            Write-Host 'This is NOT the latest. Please tell Claude that the sync failed.' -ForegroundColor Yellow
            if (-not [Console]::IsInputRedirected) {
                Read-Host 'Press Enter to start the version on disk anyway (or close this window)' | Out-Null
            }
        }
    }

    $head = Get-Head
    $stamp = Join-Path $Root '.godot\last_import_head'
    $lastImport = ''
    if (Test-Path $stamp) { $lastImport = (Get-Content $stamp -Raw).Trim() }
    if ((-not $head) -or ($head -ne $lastImport)) {
        Write-Host 'Importing changed files...' -ForegroundColor Cyan
        $import = Start-Process -FilePath $GodotExe -Wait -PassThru -WindowStyle Hidden `
            -ArgumentList @('--headless', '--path', "`"$Root`"", '--import')
        if ($import.ExitCode -eq 0) {
            if ($head) { Set-Content -Path $stamp -Value $head -NoNewline }
        } else {
            Write-Host "Import exited with code $($import.ExitCode); launching anyway." -ForegroundColor Yellow
        }
    }

    $launchArgs = @('--path', "`"$Root`"")
    if ($Editor) { $launchArgs = @('-e') + $launchArgs }
    if ($Demo -and -not $Editor) { $launchArgs += @('--', '--demo') }
    $label = if ($Editor) { 'editor' } elseif ($Demo) { 'demo' } else { 'full' }
    Write-Host "Starting $(Split-Path $Root -Leaf) ($label)" -ForegroundColor Cyan
    Start-Process -FilePath $GodotExe -ArgumentList $launchArgs | Out-Null
    exit 0
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
