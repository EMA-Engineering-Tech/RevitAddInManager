<#
.SYNOPSIS
    Installs the package from output\EmaPackage into YOUR OWN Revit add-ins
    folder, so you can test it in each Revit version before it goes on the
    add-in registry.

.DESCRIPTION
    For each Revit year it replaces
        %AppData%\Autodesk\Revit\Addins\<year>\RevitAddinManager.addin
        %AppData%\Autodesk\Revit\Addins\<year>\RevitAddinManager\
    with the package, after backing up what is there to
    output\LocalBackup\<timestamp>\<year>\.

    Only your local add-ins folder is changed. Network drives are refused.
    Close Revit before running it.

.EXAMPLE
    .\ema\Install-Local.ps1
    Install for every Revit version installed on this PC.

.EXAMPLE
    .\ema\Install-Local.ps1 -Years 2024,2025
#>
[CmdletBinding()]
param(
    # Revit years to install for. Default: every Revit installed on this PC.
    [int[]]$Years,

    [string]$AddinsRoot = (Join-Path $env:APPDATA 'Autodesk\Revit\Addins')
)

$ErrorActionPreference = 'Stop'
$Name = 'RevitAddinManager'
$RepoRoot = Split-Path $PSScriptRoot -Parent
$Package = Join-Path $RepoRoot 'output\EmaPackage'

if (-not (Test-Path (Join-Path $Package "$Name.addin"))) { throw "No package in $Package. Run .\ema\Build-EmaPackage.ps1 first." }
$root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($AddinsRoot))
if ($root -like '\\*' -or [IO.DriveInfo]::new($root).DriveType -eq [IO.DriveType]::Network) {
    throw "Refusing to install into '$AddinsRoot': it is on a network drive. This script only installs into a local add-ins folder."
}
if (Get-Process Revit -ErrorAction SilentlyContinue) { throw 'Close Revit before installing.' }

if (-not $Years) {
    $Years = Get-ChildItem 'C:\Program Files\Autodesk' -Directory -Filter 'Revit 20*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'Revit.exe') } |
        ForEach-Object { [int]($_.Name -replace '\D', '') }
}
if (-not $Years) { throw 'No Revit installation found. Pass -Years.' }

$backupRoot = Join-Path $RepoRoot ('output\LocalBackup\{0:yyyyMMdd-HHmmss}' -f (Get-Date))
foreach ($year in $Years) {
    $yearDir = Join-Path $AddinsRoot $year
    $packaged = Join-Path $Package "$Name\$year"
    if (-not (Test-Path $packaged)) { Write-Warning "Revit ${year}: no build in the package, skipped."; continue }
    New-Item -ItemType Directory -Path $yearDir -Force | Out-Null

    $existing = @(Join-Path $yearDir "$Name.addin"; Join-Path $yearDir $Name) | Where-Object { Test-Path $_ }
    if ($existing) {
        $backup = Join-Path $backupRoot $year
        New-Item -ItemType Directory -Path $backup -Force | Out-Null
        $existing | Copy-Item -Destination $backup -Recurse
        $existing | Remove-Item -Recurse -Force
    }
    Copy-Item (Join-Path $Package "$Name.addin") -Destination $yearDir
    Copy-Item (Join-Path $Package $Name) -Destination $yearDir -Recurse
    Write-Host "Revit ${year}: installed to $yearDir" -ForegroundColor Green
}
if (Test-Path $backupRoot) { Write-Host "Previous files backed up to $backupRoot" -ForegroundColor DarkGray }
Write-Host "Start Revit and look for 'Add-in Manager' under Add-Ins > External Tools. Loader log: $env:LOCALAPPDATA\EMA\RevitAddinManager\loader.log"
