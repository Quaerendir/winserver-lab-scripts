<#
.SYNOPSIS
    Diagnostic dump of AMD-related drivers, devices, and services.

.DESCRIPTION
    Produces a structured report of:
      - Display adapters and their driver versions
      - PnP devices with errors or unknown class
      - Phantom (non-present) devices still registered
      - Installed AMD driver packages in DriverStore
      - AMD services and their state
      - System product info (useful for Server vs Client checks)

    Useful when diagnosing driver issues after:
      - Transplanting a Windows install between machines
      - Failed driver updates
      - Server SKU driver conflicts

.EXAMPLE
    .\Get-AMDDiagnostics.ps1

.EXAMPLE
    .\Get-AMDDiagnostics.ps1 | Tee-Object -FilePath C:\amd-diag.txt

.NOTES
    Author:   Quaerendir
    License:  MIT
    Requires: PowerShell 5.1+, Administrator privileges
#>

#Requires -RunAsAdministrator

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor Cyan
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host ("=" * 70) -ForegroundColor Cyan
}

# --- System info ---
Write-Section "SYSTEM INFO"
$os = Get-CimInstance Win32_OperatingSystem
[PSCustomObject]@{
    Caption      = $os.Caption
    Version      = $os.Version
    BuildNumber  = $os.BuildNumber
    ProductType  = switch ($os.ProductType) { 1 {'Workstation'}; 2 {'DomainController'}; 3 {'Server'} }
    Architecture = $os.OSArchitecture
} | Format-List

Write-Host "Registry ProductType/EditionID/InstallationType:" -ForegroundColor Gray
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ProductOptions' |
    Select-Object ProductType, ProductSuite | Format-List
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' |
    Select-Object ProductName, EditionID, InstallationType | Format-List

# --- Display adapters ---
Write-Section "DISPLAY ADAPTERS"
Get-CimInstance Win32_VideoController |
    Select-Object Name, DriverVersion, DriverDate, VideoProcessor, AdapterRAM, Status |
    Format-List

# --- PnP devices with errors ---
Write-Section "PNP DEVICES WITH ERRORS"
$errDevices = Get-PnpDevice | Where-Object {
    $_.Status -eq 'Error' -or ($_.Problem -ne 0 -and $_.Problem -ne $null)
}
if ($errDevices) {
    $errDevices | Format-List FriendlyName, InstanceId, Status, Problem, ProblemDescription, Class
} else {
    Write-Host "  No devices in error state." -ForegroundColor Green
}

# --- Unknown devices ---
Write-Section "UNKNOWN / UNCLASSIFIED DEVICES"
$unknown = Get-PnpDevice | Where-Object {
    [string]::IsNullOrEmpty($_.Class) -or $_.ProblemDescription -like "*not installed*"
}
if ($unknown) {
    $unknown | ForEach-Object {
        $hwid = ($_ | Get-PnpDeviceProperty -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction SilentlyContinue).Data
        [PSCustomObject]@{
            Name     = $_.FriendlyName
            Instance = $_.InstanceId
            HWID     = ($hwid | Select-Object -First 1)
        }
    } | Format-List
} else {
    Write-Host "  No unknown devices." -ForegroundColor Green
}

# --- Phantom devices ---
Write-Section "PHANTOM (NON-PRESENT) DEVICES"
$env:DEVMGR_SHOW_NONPRESENT_DEVICES = 1
$phantoms = Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' }
if ($phantoms) {
    Write-Host "  Found $($phantoms.Count) phantom device(s). These are registered but not physically present." -ForegroundColor Yellow
    Write-Host "  To remove them: Get-PnpDevice | Where-Object {`$_.Status -eq 'Unknown'} | ForEach-Object { pnputil /remove-device `$_.InstanceId }" -ForegroundColor Gray
    $phantoms | Select-Object FriendlyName, InstanceId, Class | Format-Table -AutoSize
} else {
    Write-Host "  No phantom devices." -ForegroundColor Green
}

# --- AMD driver packages in DriverStore ---
Write-Section "AMD DRIVER PACKAGES IN DRIVERSTORE"
$amdDrivers = pnputil /enum-drivers | Out-String
$blocks = $amdDrivers -split "`r?`n`r?`n" | Where-Object {
    $_ -match "AMD|Advanced Micro Devices|ATI"
}
if ($blocks) {
    Write-Host "  Found $($blocks.Count) AMD-related driver package(s):" -ForegroundColor Yellow
    $blocks | ForEach-Object { Write-Host $_ }
} else {
    Write-Host "  No AMD driver packages found." -ForegroundColor Gray
}

# --- AMD services ---
Write-Section "AMD SERVICES"
$amdServices = Get-Service | Where-Object { $_.Name -match "^amd" -or $_.Name -match "AMD" }
if ($amdServices) {
    $amdServices | Format-Table Name, Status, StartType, DisplayName -AutoSize
} else {
    Write-Host "  No AMD services registered." -ForegroundColor Gray
}

# --- Summary ---
Write-Section "SUMMARY"
$displayOK = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like "*AMD*Radeon*" -or $_.Name -like "*Radeon*Graphics*" }).Count -gt 0
$errCount = ($errDevices | Measure-Object).Count
$unknownCount = ($unknown | Measure-Object).Count
$phantomCount = ($phantoms | Measure-Object).Count

Write-Host "  AMD display driver active:  " -NoNewline
if ($displayOK) { Write-Host "YES" -ForegroundColor Green } else { Write-Host "NO (Microsoft Basic or none)" -ForegroundColor Yellow }
Write-Host "  Devices in error state:     $errCount" -ForegroundColor $(if ($errCount -eq 0) {'Green'} else {'Yellow'})
Write-Host "  Unknown devices:            $unknownCount" -ForegroundColor $(if ($unknownCount -eq 0) {'Green'} else {'Yellow'})
Write-Host "  Phantom devices:            $phantomCount" -ForegroundColor $(if ($phantomCount -eq 0) {'Green'} else {'Yellow'})
Write-Host ""
