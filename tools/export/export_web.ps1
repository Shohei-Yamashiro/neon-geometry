# Builds the browser version into build\web and zips it the way itch.io wants an HTML5 game
# (index.html and the files beside it at the root of the zip).
# The zip is copied to dist\releases\<version>\ and its SHA256 is printed.
# The build runs without threads, so it needs no special headers from the page that hosts it.
# Needs the Godot 4.7.2 export templates with web_nothreads_release.zip (Editor > Manage Export Templates,
# or extract the .tpz into %APPDATA%\Godot\export_templates\4.7.2.stable).
# Check the result in a browser with tools\serve-web.cmd before uploading: it cannot be opened as a file.
# Usage: tools\export\export_web.cmd [-Godot <console exe>]
param(
    [string]$Godot = "D:\Godot\lib\4.7.2\Godot_v4.7.2-stable_win64_console.exe"
)
$ErrorActionPreference = "Stop"
$project = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$out = Join-Path $project "build\web"

$template = Join-Path $env:APPDATA "Godot\export_templates\4.7.2.stable\web_nothreads_release.zip"
if (-not (Test-Path $template)) {
    throw "Web export template not found: $template (install the 4.7.2 export templates)"
}

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null
# build\ gets a .gdignore so Godot never scans the exported files as project files.
$gdignore = Join-Path $project "build\.gdignore"
if (-not (Test-Path $gdignore)) { New-Item -ItemType File $gdignore | Out-Null }

& $Godot --headless --path $project --export-release "Web" (Join-Path $out "index.html")
foreach ($part in @("index.html", "index.js", "index.wasm", "index.pck")) {
    if (-not (Test-Path (Join-Path $out $part))) { throw "export failed: build\web\$part is missing (exit $LASTEXITCODE)" }
}

$version = (Select-String -Path (Join-Path $project "project.godot") -Pattern '^config/version="(.+)"').Matches[0].Groups[1].Value
$zip = Join-Path $project "build\NEON_GEOMETRY-$version-html5.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $out "*") -DestinationPath $zip
Get-ChildItem $out | Format-Table Name, Length -AutoSize | Out-String | Write-Host

$distRoot = Join-Path $project "dist"
$releaseDir = Join-Path $distRoot "releases\$version"
New-Item -ItemType Directory -Force $releaseDir | Out-Null
$distIgnore = Join-Path $distRoot ".gdignore"
if (-not (Test-Path $distIgnore)) { New-Item -ItemType File $distIgnore | Out-Null }
Copy-Item $zip $releaseDir -Force
$releaseZip = Join-Path $releaseDir (Split-Path $zip -Leaf)
$hash = (Get-FileHash $releaseZip -Algorithm SHA256).Hash
$sizeMb = [math]::Round((Get-Item $releaseZip).Length / 1MB, 1)

Write-Host "WEB $out"
Write-Host "RELEASE $releaseZip"
Write-Host "    $sizeMb MB, SHA256 $hash"
Write-Host "Check it with tools\serve-web.cmd (http://localhost:8060/)"
