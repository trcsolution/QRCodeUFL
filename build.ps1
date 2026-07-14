<#
.SYNOPSIS
    Builds the QR Code UFL and packages it into an MSI.

.DESCRIPTION
    Produces  dist\QRCodeUFL-<version>.msi

    Requires:
      - Visual Studio 2022 (for MSBuild) or the .NET Framework 4.x build tools
      - The WiX toolset:  dotnet tool install --global wix --version 5.0.2
        (v6+ requires accepting the paid Open Source Maintenance Fee EULA;
         v5 is the last freely licensed line.)

    This script does NOT need elevation. Installing the resulting MSI does.

.EXAMPLE
    .\build.ps1
    .\build.ps1 -Version 1.1.0
#>
[CmdletBinding()]
param(
    [string]$Version = "1.0.0",
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$binDir = Join-Path $root "bin\$Configuration"
$distDir = Join-Path $root "dist"

function Find-MSBuild {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $p = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild `
                        -find "MSBuild\**\Bin\MSBuild.exe" | Select-Object -First 1
        if ($p) { return $p }
    }
    $fallback = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\MSBuild.exe"
    if (Test-Path $fallback) { return $fallback }
    throw "MSBuild not found. Install Visual Studio 2022 or the Build Tools."
}

if (-not (Get-Command wix -ErrorAction SilentlyContinue)) {
    throw "The WiX toolset is not installed. Run:  dotnet tool install --global wix --version 5.0.2"
}

$msbuild = Find-MSBuild
Write-Host "== Restoring and building ($Configuration) ==" -ForegroundColor Cyan
& $msbuild (Join-Path $root "QRCodeUFL.csproj") /t:Restore /v:minimal /nologo
if ($LASTEXITCODE -ne 0) { throw "Restore failed." }
& $msbuild (Join-Path $root "QRCodeUFL.csproj") /t:Rebuild /p:Configuration=$Configuration /v:minimal /nologo
if ($LASTEXITCODE -ne 0) { throw "Build failed." }

# The .tlb is shipped for COM clients that want early binding. Crystal itself
# does not require it, but the type library registration points at it.
#
# tlbexp, not "regasm /tlb": regasm would also write COM registration into this
# build machine's registry as a side effect. Building must not mutate the machine.
Write-Host "== Exporting type library ==" -ForegroundColor Cyan
$tlbexp = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft SDKs\Windows" -Recurse -Filter TlbExp.exe -ErrorAction SilentlyContinue |
          Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
if (-not $tlbexp) { throw "TlbExp.exe not found. Install the Windows SDK / .NET Framework targeting pack." }

$tlb = Join-Path $binDir "CRUFL_QRCodeUFL.tlb"
& $tlbexp (Join-Path $binDir "CRUFL_QRCodeUFL.dll") /out:$tlb /nologo | Write-Host
if (-not (Test-Path $tlb)) { throw "Type library export failed." }

Write-Host "== Building MSI ==" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $distDir | Out-Null
$msi = Join-Path $distDir "QRCodeUFL-$Version.msi"

wix build (Join-Path $root "installer\QRCodeUFL.wxs") `
    -arch x64 `
    -d BuildVersion=$Version `
    -d BinDir=$binDir `
    -d ResourceDir=$root `
    -o $msi
if ($LASTEXITCODE -ne 0) { throw "WiX build failed." }

Write-Host ""
Write-Host "Built $msi" -ForegroundColor Green
Write-Host "Install with:  msiexec /i `"$msi`"   (elevated)" -ForegroundColor Green
