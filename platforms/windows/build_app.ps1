param(
    [switch]$DeployOnly,
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $ScriptDir "..\..")).Path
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

# -------------------------------
# 1b. Localization validation + tests
# -------------------------------
if (-not $DeployOnly) {
    Write-Host "=== Localization validation ===" -ForegroundColor Cyan
    $checkI18n = Join-Path $projectRoot "shared\scripts\check_i18n.py"
    if (-not (Test-Path $checkI18n)) {
        throw "Localization validator not found: $checkI18n"
    }
    python $checkI18n --platform windows
    if ($LASTEXITCODE -ne 0) {
        throw "Localization validation failed."
    }

    if ($SkipTests) {
        Write-Host "=== Skipping automated tests (-SkipTests) ===" -ForegroundColor Yellow
    } else {
        Write-Host "=== Running Shared.Tests ===" -ForegroundColor Cyan
        $testProject = Join-Path $ScriptDir "Shared.Tests"
        if (Test-Path $testProject) {
            dotnet test $testProject --nologo -v q
            if ($LASTEXITCODE -ne 0) {
                throw "Shared.Tests failed."
            }
        } else {
            Write-Host "Shared.Tests project not found; skipping." -ForegroundColor Yellow
        }
    }
}

$AppNames = @("ProxyPacUpdater", "ProxyManagerApp")
if (-not $DeployOnly) {
    foreach ($runtime in $Runtimes) {
        $PublishDir = Join-Path $BaseOutputDir "$runtime\publish"
        if (Test-Path $PublishDir) { Remove-Item $PublishDir -Recurse -Force }
        Write-Host "=== Publishing for runtime: $runtime ===" -ForegroundColor Cyan
        foreach ($AppName in $AppNames) {
            Write-Host "`n--- Publishing $AppName for $runtime ---"
            $ProjectPath = Join-Path $ScriptDir "$AppName\$AppName.csproj"
            dotnet publish $ProjectPath `
                -c Release `
                -r $runtime `
                /p:PublishSingleFile=true `
                /p:SelfContained=true `
                /p:PublishTrimmed=false `
                /p:IncludeNativeLibrariesForSelfExtract=true `
                /p:DebugType=None `
                /p:DebugSymbols=false `
                /p:PublishReadyToRun=false `
                /p:Version=$RELEASE_VERSION `
                -o $PublishDir

            if ($LASTEXITCODE -ne 0) {
                throw "Publish failed for $AppName ($runtime)"
            }
        }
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

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdministrator)) {
    Write-Host "`n=== Requesting administrator access for local deployment ===" -ForegroundColor Cyan
    try {
        $powerShellPath = (Get-Process -Id $PID).Path
        $arguments = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", "`"$PSCommandPath`"",
            "-DeployOnly"
        )
        $elevatedProcess = Start-Process -FilePath $powerShellPath -ArgumentList $arguments `
            -WorkingDirectory $ScriptDir -Verb RunAs -PassThru -ErrorAction Stop
        # Start-Process -Wait also waits for descendants, including the app launched after deployment.
        $elevatedProcess.WaitForExit()
    }
    catch {
        throw "Local deployment requires administrator access to stop the running app and update $InstallDir. $($_.Exception.Message)"
    }

    if ($elevatedProcess.ExitCode -ne 0) {
        throw "Elevated local deployment failed with exit code $($elevatedProcess.ExitCode)."
    }
    exit 0
}

Write-Host "`n=== Stopping App ===" -ForegroundColor Cyan
$processNames = @("ProxyManagerApp", "ProxyPacStatusApp", "ProxyPacUpdater")
$runningProcesses = @(Get-Process -Name $processNames -ErrorAction SilentlyContinue)

if ($runningProcesses.Count -gt 0) {
    # Ask the app to shut down normally first so it can flush configuration and logs.
    $exitCommand = Join-Path $InstallDir "ProxyManagerApp.exe"
    if (Test-Path $exitCommand) {
        try {
            Start-Process -FilePath $exitCommand -ArgumentList "/exit" `
                -WorkingDirectory $InstallDir -Wait -ErrorAction Stop
        }
        catch {
            Write-Warning "Graceful app shutdown request failed; will verify and force-stop if needed: $($_.Exception.Message)"
        }
    }

    $stopDeadline = [DateTime]::UtcNow.AddSeconds(10)
    do {
        Start-Sleep -Milliseconds 250
        $runningProcesses = @(Get-Process -Name $processNames -ErrorAction SilentlyContinue)
    } while ($runningProcesses.Count -gt 0 -and [DateTime]::UtcNow -lt $stopDeadline)

    if ($runningProcesses.Count -gt 0) {
        foreach ($process in $runningProcesses) {
            try {
                Stop-Process -Id $process.Id -Force -ErrorAction Stop
            }
            catch {
                if (Get-Process -Id $process.Id -ErrorAction SilentlyContinue) {
                    throw "Could not stop $($process.ProcessName) (PID $($process.Id)). Run this script as an administrator and retry. $($_.Exception.Message)"
                }
            }
        }

        $stopDeadline = [DateTime]::UtcNow.AddSeconds(5)
        do {
            Start-Sleep -Milliseconds 250
            $runningProcesses = @(Get-Process -Name $processNames -ErrorAction SilentlyContinue)
        } while ($runningProcesses.Count -gt 0 -and [DateTime]::UtcNow -lt $stopDeadline)
    }

    if ($runningProcesses.Count -gt 0) {
        $remaining = $runningProcesses | ForEach-Object { "$($_.ProcessName) (PID $($_.Id))" }
        throw "The app is still running and its files cannot be replaced: $($remaining -join ', '). Close it manually and retry."
    }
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
