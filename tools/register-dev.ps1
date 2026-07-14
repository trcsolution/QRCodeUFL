<#
.SYNOPSIS
    Registers the QRCodeUFL Crystal Reports COM UFL the way SAP documents it:
    strong-named assembly + GAC + regasm (64-bit AND 32-bit) + typelib.

    Run from an ELEVATED PowerShell prompt after building the Release config:

        .\register-ufl.ps1

.NOTES
    Sources:
      - SAP KBA 1266912 "How to deploy Crystal Reports UFL created in Visual
        Studio .NET" — GAC + regasm are required.
      - SAP KBA 1369950 — functions appear under
        "Functions > Additional Functions > COM and .NET UFLs", including in
        SAP Crystal Reports, developer for Visual Studio (all versions).
#>
[CmdletBinding()]
param(
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "This script must be run from an elevated (Administrator) PowerShell."
}

$here    = Split-Path -Parent $MyInvocation.MyCommand.Path
$binDir  = Join-Path $here "bin\$Configuration"
$uflDll  = Join-Path $binDir "CRUFL_QRCodeUFL.dll"
$qrDll   = Join-Path $binDir "QRCoder.dll"

if (-not (Test-Path $uflDll)) { throw "Not found: $uflDll — build the $Configuration configuration first." }
if (-not (Test-Path $qrDll))  { throw "Not found: $qrDll" }

$gacutil  = "C:\Program Files (x86)\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8 Tools\gacutil.exe"
$regasm64 = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\RegAsm.exe"
$regasm32 = "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\RegAsm.exe"

# ---------------------------------------------------------------------------
Write-Host "== 1. Cleaning up registrations/files from earlier attempts ==" -ForegroundColor Cyan

# Old ProgIDs from the u2lQRCodeUFL/CULQRCode iterations. ProgID keys under
# HKCR are shared between the 32/64-bit registry views; CLSID keys are not.
$staleProgIds = @("CRUFL_QRCodeUFL.CULQRCode", "QRCodeUFL.CULQRCode")
foreach ($progId in $staleProgIds) {
    foreach ($root in @("Registry::HKEY_CLASSES_ROOT\$progId",
                        "Registry::HKEY_CLASSES_ROOT\WOW6432Node\$progId")) {
        if (Test-Path $root) {
            Remove-Item $root -Recurse -Force
            Write-Host "   removed $root"
        }
    }
}

# Old DLL/TLB copies deployed next to the Crystal runtimes and into SysWOW64.
$staleFiles = @(
    "C:\Program Files (x86)\SAP BusinessObjects\Crystal Reports for .NET Framework 4.0\Common\SAP BusinessObjects Enterprise XI 4.0\win64_x64\u2lQRCodeUFL.dll",
    "C:\Program Files (x86)\SAP BusinessObjects\Crystal Reports for .NET Framework 4.0\Common\SAP BusinessObjects Enterprise XI 4.0\win64_x64\u2lQRCodeUFL.tlb",
    "C:\Program Files (x86)\SAP BusinessObjects\Crystal Reports for .NET Framework 4.0\Common\SAP BusinessObjects Enterprise XI 4.0\win64_x64\QRCoder.dll",
    "C:\Program Files (x86)\Business Objects\BusinessObjects Enterprise 12.0\win32_x86\u2lQRCodeUFL.dll",
    "C:\Program Files (x86)\Business Objects\BusinessObjects Enterprise 12.0\win32_x86\u2lQRCodeUFL.tlb",
    "C:\Program Files (x86)\Business Objects\BusinessObjects Enterprise 12.0\win32_x86\QRCoder.dll",
    "C:\Windows\SysWOW64\u2lQRCodeUFL.dll",
    "C:\Windows\SysWOW64\u2lQRCodeUFL.tlb",
    "C:\Windows\SysWOW64\QRCoder.dll"
)
foreach ($f in $staleFiles) {
    if (Test-Path $f) {
        try {
            Remove-Item $f -Force -ErrorAction Stop
            Write-Host "   deleted $f"
        } catch {
            # A DLL mapped into a running process (e.g. devenv.exe) cannot be
            # deleted, but it can be renamed out of the way.
            $stale = "$f.stale"
            if (Test-Path $stale) { Remove-Item $stale -Force -ErrorAction SilentlyContinue }
            Rename-Item $f -NewName (Split-Path -Leaf $stale) -Force
            Write-Host "   in use — renamed to $stale (delete after closing the host process)"
        }
    }
}

# ---------------------------------------------------------------------------
Write-Host "== 2. Installing assemblies into the GAC ==" -ForegroundColor Cyan
& $gacutil /if $qrDll  | Write-Host
& $gacutil /if $uflDll | Write-Host
if ($LASTEXITCODE -ne 0) { throw "gacutil failed." }

# ---------------------------------------------------------------------------
Write-Host "== 3. COM registration (64-bit and 32-bit) with typelib ==" -ForegroundColor Cyan
# No /codebase: the assembly resolves from the GAC, which is the documented
# deployment. 64-bit registration is what the VS2022 (64-bit devenv.exe)
# embedded designer reads; 32-bit covers crw32.exe-style hosts.
& $regasm64 $uflDll /tlb:(Join-Path $binDir "CRUFL_QRCodeUFL.tlb") | Write-Host
if ($LASTEXITCODE -ne 0) { throw "64-bit RegAsm failed." }
& $regasm32 $uflDll /tlb:(Join-Path $binDir "CRUFL_QRCodeUFL.tlb") | Write-Host
if ($LASTEXITCODE -ne 0) { throw "32-bit RegAsm failed." }

# ---------------------------------------------------------------------------
Write-Host "== 4. Verification ==" -ForegroundColor Cyan

foreach ($view in @(
        @{ Name = "64-bit"; Key = "Registry::HKEY_CLASSES_ROOT\CLSID\{F4A9C1D2-3E5B-4A6C-9D8E-1B2C3D4E5F60}\InprocServer32" },
        @{ Name = "32-bit"; Key = "Registry::HKEY_CLASSES_ROOT\WOW6432Node\CLSID\{F4A9C1D2-3E5B-4A6C-9D8E-1B2C3D4E5F60}\InprocServer32" })) {
    $props = Get-ItemProperty $view.Key
    Write-Host ("   {0}: Class={1} Assembly={2}" -f $view.Name, $props.Class, $props.Assembly)
    if ($props.Class -ne "QRCodeUFL.QRFunctions") { throw "$($view.Name) registration points at the wrong class." }
}

$activationTest = {
    try {
        $o = New-Object -ComObject "CRUFL_QRCodeUFL.QRFunctions"
        $path = $o.QRCodeFromText("registration-test")
        if (Test-Path $path) { "OK ($path)" } else { "FAILED: no file at $path" }
    } catch { "FAILED: $($_.Exception.Message)" }
}
$ps64 = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
$ps32 = "$env:WINDIR\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
Write-Host ("   64-bit COM activation: " + (& $ps64 -NoProfile -Command $activationTest))
Write-Host ("   32-bit COM activation: " + (& $ps32 -NoProfile -Command $activationTest))

Write-Host ""
Write-Host "Done. Restart Visual Studio, open the report, open the Formula Workshop and look under:" -ForegroundColor Green
Write-Host "  Functions > Additional Functions > COM and .NET UFLs (u2lcom.dll)" -ForegroundColor Green
