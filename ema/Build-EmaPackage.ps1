<#
.SYNOPSIS
    Builds RevitAddinManager for every Revit version and packages it as ONE
    .addin file and ONE RevitAddinManager folder for the EMA Addin Launcher.

.DESCRIPTION
    Output, in output\EmaPackage:

        RevitAddinManager.addin             points to RevitAddinManager\RevitAddinManager.Loader.dll
        RevitAddinManager\
            RevitAddinManager.Loader.dll    one loader for every Revit version
            2019\ 2020\ ... 2027\           that Revit year's build and its dependencies

    When Revit starts, the loader reads the running Revit version and loads the
    build from the folder with that year's name.

    The Revit years are read from AddInManager.sln: every 'Release Rxx'
    solution configuration is one year (Release R27 -> 2027). When the
    original project adds Revit 2028 ('Release R28'), sync the fork, merge
    into this branch and run the script again; 2028 is picked up on its own.
    The loader and the .addin file do not change.

    This script only writes inside this repository. It never copies anything
    to a network drive or the add-in registry; you copy the package there yourself.

.EXAMPLE
    .\ema\Build-EmaPackage.ps1
    Build every Revit year the solution supports and package them in output\EmaPackage.

.EXAMPLE
    .\ema\Build-EmaPackage.ps1 -AddinVersion 2
    Same, and write <AddinVersion>2</AddinVersion> into the .addin.

.EXAMPLE
    .\ema\Build-EmaPackage.ps1 -Years 2024,2025
    Build only some years (quick test builds).
#>
[CmdletBinding()]
param(
    # Revit years to build and package. Default: every 'Release Rxx'
    # configuration in AddInManager.sln.
    [int[]]$Years,

    # Optional value written as <AddinVersion> in the .addin file. The EMA Addin
    # Launcher and admin dashboard show it as the add-in version (default "0").
    [string]$AddinVersion,

    # Package the existing build output instead of rebuilding.
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
$Name = 'RevitAddinManager'
$RepoRoot = Split-Path $PSScriptRoot -Parent
$Solution = Join-Path $RepoRoot 'AddInManager.sln'
$ProjectDir = Join-Path $RepoRoot 'AddInManager'
$LoaderProject = Join-Path $PSScriptRoot 'Loader\RevitAddinManager.Loader.csproj'
$LoaderDll = Join-Path $PSScriptRoot 'Loader\bin\Release\netstandard2.0\RevitAddinManager.Loader.dll'
$AddinTemplate = Join-Path $PSScriptRoot "$Name.addin"
$Package = Join-Path $RepoRoot 'output\EmaPackage'

function Get-ConfigName([int]$Year) { 'Release R{0:D2}' -f ($Year - 2000) }

function Get-YearOutputDir([int]$Year) {
    # Filled by the CopyFiles target in AddInManager\RevitAddinManager.csproj
    Join-Path $ProjectDir ('bin\AddIn {0} {1}\{2}' -f $Year, (Get-ConfigName $Year), $Name)
}

function Get-SolutionYears {
    # Lines like "Release R27|Any CPU = Release R27|Any CPU" in the
    # SolutionConfigurationPlatforms section, one per Revit version.
    $years = Select-String -Path $Solution -Pattern '^\s*Release R(\d{2})\|' |
        ForEach-Object { 2000 + [int]$_.Matches[0].Groups[1].Value } |
        Sort-Object -Unique
    if (-not $years) { throw "No 'Release Rxx' configurations found in $Solution." }
    $years
}

function Get-MSBuild {
    # Newest Visual Studio by version: Revit 2027 (.NET 10) needs VS 2026 or later.
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { throw 'Visual Studio is not installed (vswhere.exe not found).' }
    $json = (& $vswhere -all -prerelease -requires Microsoft.Component.MSBuild -format json) -join "`n"
    $instances = $json | ConvertFrom-Json   # assign first: PowerShell 5.1 emits the array as one object
    $vs = $instances | Sort-Object { [version]$_.installationVersion } -Descending | Select-Object -First 1
    if (-not $vs) { throw 'No Visual Studio with MSBuild found. Install Visual Studio 2026 with the .NET desktop workload.' }
    $msbuild = Join-Path $vs.installationPath 'MSBuild\Current\Bin\MSBuild.exe'
    if (-not (Test-Path $msbuild)) { throw "MSBuild.exe not found in $($vs.installationPath)" }
    Write-Host "Using $($vs.displayName) ($($vs.installationVersion))" -ForegroundColor DarkGray
    $msbuild
}

function Invoke-MSBuild([string]$MSBuild, [string]$Target, [string]$Configuration) {
    & $MSBuild $Target /t:Rebuild /restore "/p:Configuration=$Configuration" /v:m /nologo /m /nr:false
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $Target [$Configuration] (exit code $LASTEXITCODE)." }
}

if (-not $Years) {
    $Years = Get-SolutionYears
    Write-Host "Revit years from AddInManager.sln: $($Years -join ', ')" -ForegroundColor DarkGray
}

# ------------------------------------------------------------------ 1. Build
if (-not $SkipBuild) {
    # A bin folder deleted while Revit/VS still had files open stays locked
    # ("Access is denied") until those programs close or the PC restarts.
    try { [void][IO.Directory]::CreateDirectory((Join-Path $ProjectDir 'bin')) }
    catch { throw "Cannot write to $ProjectDir\bin ($($_.Exception.Message)). Close Revit and Visual Studio, or restart the PC, then try again." }

    $msbuild = Get-MSBuild

    # Remove old packaged output so files from earlier builds cannot linger.
    Get-ChildItem (Join-Path $ProjectDir 'bin') -Directory |
        Where-Object { $_.Name -like 'AddIn * Release R*' -or $_.Name -like 'Release R*' } |
        Remove-Item -Recurse -Force

    Write-Host "`n=== Building loader ===" -ForegroundColor Cyan
    Invoke-MSBuild $msbuild $LoaderProject 'Release'

    foreach ($year in $Years) {
        $config = Get-ConfigName $year
        Write-Host "`n=== Building $config (Revit $year) ===" -ForegroundColor Cyan
        Invoke-MSBuild $msbuild $Solution $config
    }
}

# ---------------------------------------------------------------- 2. Package
Write-Host "`n=== Packaging into $Package ===" -ForegroundColor Cyan
if (-not (Test-Path $LoaderDll)) { throw "Loader not built: $LoaderDll. Run without -SkipBuild." }
if (Test-Path $Package) { Remove-Item $Package -Recurse -Force }
$addinFolder = Join-Path $Package $Name
New-Item -ItemType Directory -Path $addinFolder | Out-Null

# .addin manifest, optionally stamped with <AddinVersion>
[xml]$xml = Get-Content $AddinTemplate -Raw
if ($AddinVersion) {
    $addinNode = $xml.RevitAddIns.AddIn
    $node = $addinNode.SelectSingleNode('AddinVersion')
    if (-not $node) { $node = $addinNode.AppendChild($xml.CreateElement('AddinVersion')) }
    $node.InnerText = $AddinVersion
}
$xml.Save((Join-Path $Package "$Name.addin"))

Copy-Item $LoaderDll -Destination $addinFolder

$summary = foreach ($year in $Years) {
    $source = Get-YearOutputDir $year
    $files = Get-ChildItem $source -File -Filter '*.dll' -ErrorAction SilentlyContinue
    if (-not $files) { throw "No build output for Revit $year in '$source'. Run without -SkipBuild." }
    $target = Join-Path $addinFolder $year
    New-Item -ItemType Directory -Path $target | Out-Null
    $files | Copy-Item -Destination $target

    $dll = $files | Where-Object Name -eq "$Name.dll"
    $tfm = (Select-String -Path $dll.FullName -Encoding Default -Pattern '\.NET(Framework|CoreApp),Version=v[\d.]+' |
            Select-Object -First 1).Matches.Value
    [pscustomobject]@{
        Revit     = $year
        Version   = $dll.VersionInfo.FileVersion
        Framework = $tfm
        Files     = ($files.Name | Sort-Object) -join ', '
    }
}
$summary | Format-Table -AutoSize -Wrap

Write-Host 'Package contents:' -ForegroundColor Cyan
Get-ChildItem $Package -Recurse | ForEach-Object {
    $rel = $_.FullName.Substring($Package.Length + 1)
    if ($_.PSIsContainer) { "  $rel\" } else { '  {0,-60} {1,9:N0} bytes' -f $rel, $_.Length }
}

Write-Host "`nDone. Package: $Package" -ForegroundColor Green
Write-Host 'Nothing was copied to the add-in registry. Copy RevitAddinManager.addin and the RevitAddinManager folder to the registry yourself.' -ForegroundColor Yellow
