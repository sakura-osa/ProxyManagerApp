$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ChangelogPath = Join-Path $ScriptDir "..\..\CHANGELOG.md"
$TargetFramework = "net10.0-windows"
$BaseOutputDir = Join-Path $PSScriptRoot "Release\$TargetFramework"
$Runtimes = @(
    "win-x64"
    "win-arm64"
)

# -------------------------------
# 1. Read the product version
# -------------------------------
$VersionPath = Join-Path $ScriptDir "..\..\VERSION"

if (-not (Test-Path $VersionPath)) {
    throw "VERSION file not found: $VersionPath"
}

if (-not (Test-Path $ChangelogPath)) {
    throw "Root CHANGELOG.md not found: $ChangelogPath"
}

$RELEASE_VERSION = (Get-Content $VersionPath -Raw).Trim()

if ($RELEASE_VERSION -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
    throw "Invalid version in VERSION file: '$RELEASE_VERSION'"
}


$AppNames = @("ProxyPacUpdater", "ProxyManagerApp")
foreach ($runtime in $Runtimes) {
    $PublishDir = Join-Path $BaseOutputDir "$runtime\publish"
    if (Test-Path $PublishDir) { Remove-Item $PublishDir -Recurse -Force }
    Write-Host "=== Publishing for runtime: $runtime ===" -ForegroundColor Cyan
    foreach ($AppName in $AppNames) {
        Write-Host "`n--- Publishing $AppName for $runtime ---"
        & "$ScriptDir\publish.ps1" -ProjectPath "$ScriptDir\$AppName\$AppName.csproj" -Version $RELEASE_VERSION -Runtime $runtime
    }
}



$osArch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture

switch ($osArch) {
    "X64" { $CurrentRuntime = "win-x64" }
    "Arm64" { $CurrentRuntime = "win-arm64" }
    default {
        Write-Error "Unsupported OS architecture: $osArch"
        exit 1
    }
}

Write-Host "Current OS architecture: $osArch → $CurrentRuntime"


$InstallDir = "C:\\Auto_Tasks"

Write-Host "`n=== Stopping App ===" -ForegroundColor Cyan
try {
    # Prefer taskkill so we don't trip Get-Process + net10 type load issues
    & taskkill.exe /IM ProxyManagerApp.exe /F 2>$null | Out-Null
    & taskkill.exe /IM ProxyPacStatusApp.exe /F 2>$null | Out-Null
    & taskkill.exe /IM ProxyPacUpdater.exe /F 2>$null | Out-Null
    Start-Sleep -Seconds 1
}
catch {
    Write-Warning "Stop step failed (continuing deploy): $($_.Exception.Message)"
}


Write-Host "`n=== Deploy to local ===" -ForegroundColor Cyan
foreach ($AppName in $AppNames) {
    # $BaseOutputDir = Join-Path $PSScriptRoot $AppName
    $PublishDir = Join-Path $BaseOutputDir "$CurrentRuntime\publish"
    $AliasSource = Join-Path $PublishDir "$AppName.exe"
    $AliasTarget = Join-Path $InstallDir "$AppName.exe"
    $DocTarget = Join-Path $InstallDir "CHANGELOG.md"
    Copy-Item $AliasSource -Destination $AliasTarget -Force
    Copy-Item $ChangelogPath -Destination $DocTarget -Force
    Write-Host "Deployed: $AliasTarget"
}

$NewApp = Join-Path $InstallDir "ProxyManagerApp.exe"
$LegacyAlias = Join-Path $InstallDir "ProxyPacStatusApp.exe"
Copy-Item $NewApp -Destination $LegacyAlias -Force

Write-Host "Deployment completed."


$AppName = "$($AppNames[1])"
$AliasTarget = Join-Path $InstallDir "$AppName.exe"
Write-Host "`n=== Start up application ===" -ForegroundColor Cyan

Start-Process -FilePath $AliasTarget -WorkingDirectory $InstallDir

Write-Host "=== All publish steps completed ==="
