$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$TargetFramework = "net10.0-windows"
$BaseOutputDir = Join-Path $PSScriptRoot "Release\$TargetFramework"
$Runtimes = @(
    "win-x64"
    "win-arm64" # Local 暂时不发布 ARM64 版本
)

# -------------------------------
# 1. Read the product version
# -------------------------------
$VersionPath = Join-Path $ScriptDir "..\..\VERSION"

if (-not (Test-Path $VersionPath)) {
    throw "VERSION file not found: $VersionPath"
}

$RELEASE_VERSION = (Get-Content $VersionPath -Raw).Trim()

if ($RELEASE_VERSION -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
    throw "Invalid version in VERSION file: '$RELEASE_VERSION'"
}

# -------------------------------
# 2️⃣ 发布各架构版本  
# -------------------------------
$AppNames = @("ProxyPacUpdater", "ProxyPacStatusApp")
foreach ($runtime in $Runtimes) {
    $PublishDir = Join-Path $BaseOutputDir "$runtime\publish"
    if (Test-Path $PublishDir) { Remove-Item $PublishDir -Recurse -Force }
    Write-Host "=== Publishing for runtime: $runtime ===" -ForegroundColor Cyan
    foreach ($AppName in $AppNames) {
        Write-Host "`n--- Publishing $AppName for $runtime ---" 
        & "$ScriptDir\publish.ps1" -ProjectPath "$ScriptDir\$AppName\$AppName.csproj" -Version $RELEASE_VERSION -Runtime $runtime
    }
}

# -------------------------------
# 5️⃣ 停止正在运行的应用程序  
# -------------------------------
# Start-Process -FilePath "c:\\Auto_Tasks\\ProxyPacStatusApp.exe" -ArgumentList "/exit" -Wait

# foreach ($AppName in $AppNames) {
#     $running = Get-Process -Name $AppName -ErrorAction SilentlyContinue
#     if ($running) {
#         Write-Host "$AppName - Stopping..."
#         # Stop-Process -Name $AppName -Force
#         Get-Process -Name $AppName | Stop-Process # -Force
#         Start-Sleep -Seconds 1
#     }
#     else {
#         Write-Host "$AppName is not running."
#     }
# }


# -------------------------------
# 4️⃣ 判断当前 OS 架构
# -------------------------------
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

# -------------------------------
# 5️⃣ 停止正在运行的应用程序  
# -------------------------------
Write-Host "`n=== Stopping App ===" -ForegroundColor Cyan
$AppPath = Join-Path $InstallDir "$($AppNames[1]).exe"  # ProxyPacStatusApp.exe
# Start-Process -FilePath $AppPath -ArgumentList "/exit" -Wait

$proc = Get-Process -Name ProxyPacStatusApp -ErrorAction SilentlyContinue

if ($proc) {
    # 获取 exe 路径
    $procExe = (Get-CimInstance Win32_Process -Filter "ProcessId=$($proc.Id)").ExecutablePath

    if ($procExe) {
        Write-Host "Stopping tray app via /exit..."
        Start-Process -FilePath $procExe -ArgumentList "/exit"

        if (-not ($proc | Wait-Process -Timeout 10)) {
            Write-Warning "Graceful exit timed out, forcing termination"
            $proc | Stop-Process -Force
        }
    }
    else {
        Write-Warning "Cannot get executable path for running process. Force kill."
        $proc | Stop-Process -Force
    }
}

# -------------------------------
# 5.1️⃣ 生成 alias exe 指向当前系统架构
# -------------------------------
Write-Host "`n=== Deploy to local ===" -ForegroundColor Cyan
foreach ($AppName in $AppNames) {
    # $BaseOutputDir = Join-Path $PSScriptRoot $AppName 
    $PublishDir = Join-Path $BaseOutputDir "$CurrentRuntime\publish"
    $AliasSource = Join-Path $PublishDir "$AppName.exe"
    $AliasTarget = Join-Path $InstallDir "$AppName.exe"
    $DocSource = "CHANGELOG.md"
    $DocTarget = Join-Path $InstallDir "CHANGELOG.md"
    Copy-Item $AliasSource -Destination $AliasTarget -Force
    Copy-Item $DocSource -Destination $DocTarget -Force
    Write-Host "Deployed: $AliasTarget"
}

Write-Host "Deployment completed."

# -------------------------------
# 6️⃣ 启动
# -------------------------------
$AppName = "$($AppNames[1])"  # 启动 ProxyPacStatusApp
$AliasTarget = Join-Path $InstallDir "$AppName.exe"
Write-Host "`n=== Start up application ===" -ForegroundColor Cyan

Start-Process -FilePath $AliasTarget -WorkingDirectory $InstallDir

Write-Host "=== All publish steps completed ==="
