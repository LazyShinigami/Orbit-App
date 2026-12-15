# Orbit release preparation
#
# This script does NOT publish a release. It updates the single version source,
# builds a signed release APK, computes its SHA-256 and writes the live update
# manifest. Upload the APK to the matching GitHub Release afterwards.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tool/prepare_release.ps1 `
#     -Version 1.0.1 -Build 2 -ReleaseNotes "Bug fixes and faster widget sync."
#
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][int]$Build,
    [string]$ReleaseNotes = "",
    [switch]$Mandatory
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if ($Version -notmatch '^\d+\.\d+\.\d+$') {
    throw "Version must look like 1.0.1 (no leading v, no +build component)."
}
if ($Build -lt 1) { throw "Build must be a positive integer." }

$pubspec = Join-Path $root "pubspec.yaml"
$lines = Get-Content $pubspec
$updated = $false
$lines = $lines | ForEach-Object {
    if ($_ -match '^version:') {
        $updated = $true
        "version: $Version+$Build"
    } else {
        $_
    }
}
if (-not $updated) { throw "pubspec.yaml has no version: line." }
Set-Content -Path $pubspec -Value $lines -Encoding UTF8

Write-Host "Building Orbit $Version+$Build ..."
flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw "The release build failed." }

$apk = Join-Path $root "build\app\outputs\flutter-apk\app-release.apk"
if (-not (Test-Path $apk)) { throw "Release APK not found at $apk." }

$hash = (Get-FileHash $apk -Algorithm SHA256).Hash.ToLowerInvariant()
$assetName = "orbit-vault-$Version.apk"
$apkUrl = "https://github.com/LazyShinigami/Orbit-App/releases/download/v$Version/$assetName"

$manifest = [ordered]@{
    versionCode   = $Build
    versionName   = $Version
    apkUrl        = $apkUrl
    sha256        = $hash
    releaseNotes  = $ReleaseNotes
    publishedAt   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    mandatory     = [bool]$Mandatory
}
$manifestPath = Join-Path $root "updates\manifest.json"
$manifestJson = $manifest | ConvertTo-Json
# Dart decodes the manifest as plain UTF-8, so never write a BOM.
[System.IO.File]::WriteAllText(
    $manifestPath,
    $manifestJson,
    (New-Object System.Text.UTF8Encoding($false))
)

Write-Host ""
Write-Host "Prepared updates/manifest.json:"
Write-Host "  versionCode : $Build"
Write-Host "  versionName : $Version"
Write-Host "  sha256      : $hash"
Write-Host ""
Write-Host "Next steps (manual, after reviewing the APK):"
Write-Host "  1. Rename app-release.apk to $assetName."
Write-Host "  2. Create GitHub Release tag v$Version and upload $assetName."
Write-Host "  3. Commit pubspec.yaml and updates/manifest.json."
Write-Host "  4. Push the commit; installed builds check the committed manifest."
Write-Host ""
Write-Host "The release must be signed with the same key as the installed build."
Write-Host "Orbit never installs silently; Android always shows the install prompt."
