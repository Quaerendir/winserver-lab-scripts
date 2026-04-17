<#
.SYNOPSIS
    Removes AMD driver packages and phantom devices leftover from previous
    hardware (e.g. after transplanting a Windows install between machines).

.DESCRIPTION
    Cleanup tool for the common scenario:
      - You moved a disk from machine A (say, with Cezanne APU) to machine B
        (say, Hawk Point APU)
      - Old AMD drivers from machine A are still registered in DriverStore
      - Windows tries to bind old drivers to new hardware -> error states

    This script:
      1. Lists all AMD-related driver packages (oem*.inf)
      2. Asks for confirmation
      3. Uninstalls them via pnputil
      4. Removes phantom (non-present) AMD devices
      5. Cleans up leftover AMD registry keys under HKLM\SOFTWARE

    After running, reboot and install fresh drivers for the new hardware.

    WARNING: This removes ALL AMD drivers, including working ones. Only run
    if you are going to reinstall AMD drivers fresh afterwards.

.PARAMETER Force
    Skip confirmation prompts.

.PARAMETER DryRun
    Show what would be done without actually doing it.

.EXAMPLE
    .\Remove-AMDDriverCruft.ps1 -DryRun

.EXAMPLE
    .\Remove-AMDDriverCruft.ps1

.NOTES
    Author:   Quaerendir
    License:  MIT
    Requires: PowerShell 5.1+, Administrator privileges
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$DryRun
)

function Write-Step  { param([string]$m) Write-Host "`n==> $m" -ForegroundColor Cyan }
function Write-OK    { param([string]$m) Write-Host "  [OK]   $m" -ForegroundColor Green }
function Write-Warn2 { param([string]$m) Write-Host "  [WARN] $m" -ForegroundColor Yellow }
function Write-Err2  { param([string]$m) Write-Host "  [ERR]  $m" -ForegroundColor Red }
function Write-Info  { param([string]$m) Write-Host "  [INFO] $m" -ForegroundColor Gray }
function Write-Dry   { param([string]$m) Write-Host "  [DRY]  $m" -ForegroundColor Magenta }

if ($DryRun) {
    Write-Host "`n*** DRY RUN MODE -- no changes will be made ***`n" -ForegroundColor Magenta
}

# --- Enumerate AMD packages ---
Write-Step "Enumerating AMD driver packages..."
$allDrivers = pnputil /enum-drivers | Out-String
$blocks = $allDrivers -split "`r?`n`r?`n" | Where-Object {
    $_ -match "AMD|Advanced Micro Devices|ATI"
}

$amdPackages = @()
foreach ($block in $blocks) {
    if ($block -match "Published Name:\s+(oem\d+\.inf)") {
        $oemName = $matches[1]
        $originalName = if ($block -match "Original Name:\s+(\S+)") { $matches[1] } else { "unknown" }
        $provider = if ($block -match "Provider Name:\s+([^\r\n]+)") { $matches[1].Trim() } else { "unknown" }
        $version = if ($block -match "Driver Version:\s+([^\r\n]+)") { $matches[1].Trim() } else { "unknown" }
        $amdPackages += [PSCustomObject]@{
            OEM      = $oemName
            Original = $originalName
            Provider = $provider
            Version  = $version
        }
    }
}

if (-not $amdPackages) {
    Write-OK "No AMD driver packages found. Nothing to clean up."
    exit 0
}

Write-Host "`nFound $($amdPackages.Count) AMD-related package(s):"
$amdPackages | Format-Table -AutoSize

# --- Confirm ---
if (-not $Force -and -not $DryRun) {
    Write-Warn2 "This will REMOVE ALL above packages."
    Write-Warn2 "After reboot you will need to reinstall AMD drivers."
    $confirm = Read-Host "Continue? [y/N]"
    if ($confirm -ne 'y') {
        Write-Info "Cancelled."
        exit 0
    }
}

# --- Remove packages ---
Write-Step "Removing AMD driver packages..."
foreach ($pkg in $amdPackages) {
    if ($DryRun) {
        Write-Dry "Would run: pnputil /delete-driver $($pkg.OEM) /uninstall /force"
    } else {
        Write-Info "Removing $($pkg.OEM) ($($pkg.Original), $($pkg.Provider), $($pkg.Version))..."
        $output = pnputil /delete-driver $pkg.OEM /uninstall /force 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-OK "$($pkg.OEM) removed."
        } else {
            Write-Err2 "$($pkg.OEM) removal failed: $output"
        }
    }
}

# --- Remove phantom devices ---
Write-Step "Removing phantom (non-present) devices..."
$env:DEVMGR_SHOW_NONPRESENT_DEVICES = 1
$phantoms = Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' }

if ($phantoms) {
    Write-Host "  Found $($phantoms.Count) phantom device(s)."
    foreach ($p in $phantoms) {
        if ($DryRun) {
            Write-Dry "Would remove: $($p.FriendlyName) [$($p.InstanceId)]"
        } else {
            Write-Info "Removing phantom: $($p.FriendlyName)"
            pnputil /remove-device $p.InstanceId 2>&1 | Out-Null
        }
    }
} else {
    Write-OK "No phantom devices."
}

# --- Clean leftover registry ---
Write-Step "Cleaning leftover AMD registry keys..."
$regPaths = @(
    'HKLM:\SOFTWARE\AMD',
    'HKLM:\SOFTWARE\ATI Technologies',
    'HKLM:\SOFTWARE\WOW6432Node\AMD',
    'HKLM:\SOFTWARE\WOW6432Node\ATI Technologies'
)
foreach ($path in $regPaths) {
    if (Test-Path $path) {
        if ($DryRun) {
            Write-Dry "Would remove: $path"
        } else {
            Write-Info "Removing $path..."
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path $path)) { Write-OK "$path removed." }
            else { Write-Warn2 "$path partially removed (some keys may be locked)." }
        }
    }
}

# --- Summary ---
Write-Step "Cleanup complete."
if ($DryRun) {
    Write-Host "`nThis was a dry run. No changes made." -ForegroundColor Magenta
    Write-Host "Run without -DryRun to actually perform cleanup." -ForegroundColor Magenta
} else {
    Write-Warn2 "REBOOT RECOMMENDED before installing fresh AMD drivers."
    Write-Info "After reboot: run AMD Auto-Detect Tool or install chipset + Adrenaline manually."
}
