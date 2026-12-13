

param(
    [string]$ProjectPath = ".\ProxyPacStatusApp.csproj",
    [string]$DeployDir = "..\Release",
    [string]$Runtime = "win-x64",
    [string]$Version = "1.0.0"
)

# -------------------------------
# Publish each Runtime
# -------------------------------

$TargetFramework = "net10.0-windows"
$BaseOutputDir = Join-Path $PSScriptRoot "Release\$TargetFramework"
$PublishDir = Join-Path $BaseOutputDir "$Runtime\publish"

$Configuration = "Release"

Write-Host "`n=== Publishing for $Runtime ===" -ForegroundColor Cyan

# dotnet publish
dotnet publish $ProjectPath `
    -c $Configuration `
    -r $Runtime `
    /p:PublishSingleFile=true `
    /p:SelfContained=true `
    /p:PublishTrimmed=false `
    /p:IncludeNativeLibrariesForSelfExtract=true `
    /p:DebugType=None `
    /p:DebugSymbols=false `
    /p:PublishReadyToRun=false `
    /p:Version=$Version `
    -o $PublishDir

if ($LASTEXITCODE -ne 0) {
    Write-Error "Publish failed for $Runtime"
    exit $LASTEXITCODE
}