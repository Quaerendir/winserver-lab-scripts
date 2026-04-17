<#
.SYNOPSIS
    Temporarily spoofs Windows Server as a Client OS to install drivers or
    applications that refuse to run on Server SKUs.

.DESCRIPTION
    Modifies registry values (ProductType, ProductSuite, InstallationType,
    EditionID, ProductName) to make Windows Server look like Windows 11 Pro
    to installer-side OS checks.

    Workflow:
      1. Reads current values and saves them to a JSON backup.
      2. Overwrites them with Client-equivalent values.
      3. Pauses so you can run your installer(s).
      4. On ENTER, restores original values.
      5. On ESC, leaves values in Client state and keeps backup for later.

    Crash recovery: if the script is killed mid-run, next invocation detects
    the backup and offers to restore.

    WARNING: Do NOT reboot while values are in Client state. Registry changes
    only fool user-mode installers — the kernel still reports Server. Drivers
    with kernel-mode OS checks (e.g. AMD display driver amdkmdag.sys) may not
    be deceived by this method alone.

.PARAMETER BackupPath
    Path to the JSON backup file. Defaults to %ProgramData%.

.EXAMPLE
    .\Invoke-ServerAsClient.ps1

.EXAMPLE
    .\Invoke-ServerAsClient.ps1 -BackupPath "D:\backup.json"

.NOTES
    Author:   Quaerendir
    License:  MIT
    Requires: PowerShell 5.1+, Administrator privileges
    Tested:   Windows Server 2025
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$BackupPath = "$env:ProgramData\ServerAsClient-backup.json"
)

# ===== Output helpers =====

function Write-Step {
    param([string]$Message, [string]$Color = 'Cyan')
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor $Color
}

function Write-OK    { param([string]$m) Write-Host "  [OK]   $m" -ForegroundColor Green }
function Write-Warn2 { param([string]$m) Write-Host "  [WARN] $m" -ForegroundColor Yellow }
function Write-Err2  { param([string]$m) Write-Host "  [ERR]  $m" -ForegroundColor Red }
function Write-Info  { param([string]$m) Write-Host "  [INFO] $m" -ForegroundColor Gray }

# ===== Constants =====

$RegKeys = @(
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\ProductOptions'; Name = 'ProductType' }
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\ProductOptions'; Name = 'ProductSuite' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion';     Name = 'InstallationType' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion';     Name = 'EditionID' }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion';     Name = 'ProductName' }
)

$ClientValues = @{
    'ProductType'      = 'WinNT'
    'ProductSuite'     = @()
    'InstallationType' = 'Client'
    'EditionID'        = 'Professional'
    'ProductName'      = 'Windows 11 Pro'
}

# ===== Functions =====

function Get-CurrentValues {
    $current = @{}
    foreach ($key in $RegKeys) {
        try {
            $val = Get-ItemProperty -Path $key.Path -Name $key.Name -ErrorAction Stop
            $current[$key.Name] = $val.($key.Name)
        } catch {
            Write-Warn2 "Cannot read $($key.Name): $_"
            $current[$key.Name] = $null
        }
    }
    return $current
}

function Set-Values {
    param([hashtable]$Values)
    foreach ($key in $RegKeys) {
        $name = $key.Name
        if ($null -eq $Values[$name]) { continue }
        try {
            Set-ItemProperty -Path $key.Path -Name $name -Value $Values[$name] -ErrorAction Stop
            $displayVal = if ($Values[$name] -is [array]) { "[$($Values[$name] -join ',')]" } else { $Values[$name] }
            Write-OK "$name = $displayVal"
        } catch {
            Write-Err2 "Failed to set $name : $_"
            throw
        }
    }
}

function Save-Backup {
    param([hashtable]$Values, [string]$Path)
    $Values | ConvertTo-Json -Depth 3 | Out-File -FilePath $Path -Encoding UTF8
    Write-Info "Backup saved: $Path"
}

function Load-Backup {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return $null }
    try {
        $json = Get-Content -Path $Path -Raw | ConvertFrom-Json
        $hash = @{}
        $json.PSObject.Properties | ForEach-Object { $hash[$_.Name] = $_.Value }
        return $hash
    } catch {
        Write-Err2 "Cannot load backup: $_"
        return $null
    }
}

function Show-Values {
    param([hashtable]$Values, [string]$Label)
    Write-Host "  [$Label]" -ForegroundColor Magenta
    foreach ($key in $Values.Keys | Sort-Object) {
        $v = $Values[$key]
        $display = if ($v -is [array]) { "[$($v -join ', ')]" } else { $v }
        Write-Host ("    {0,-18} = {1}" -f $key, $display) -ForegroundColor White
    }
}

function Test-AlreadyClient {
    param([hashtable]$Current)
    return ($Current.ProductType -eq 'WinNT' -and $Current.InstallationType -eq 'Client')
}

# ===== Main =====

$ErrorActionPreference = 'Stop'

Clear-Host
Write-Host @"
+==========================================================+
|   Windows Server -> Client (temporary spoof)             |
|   For installing drivers/apps that refuse on Server SKU. |
|   Modifies registry only, no files touched.              |
+==========================================================+
"@ -ForegroundColor Cyan

# --- Check for leftover backup from previous session ---
if (Test-Path $BackupPath) {
    Write-Warn2 "Found backup from previous session: $BackupPath"
    $previousBackup = Load-Backup -Path $BackupPath
    if ($previousBackup) {
        Show-Values -Values $previousBackup -Label "Values in backup"
        Write-Host ""
        $choice = Read-Host "What to do? [R]estore / [D]elete / [C]ontinue anyway (start fresh)"
        switch ($choice.ToUpper()) {
            'R' {
                Write-Step "Restoring from backup..."
                Set-Values -Values $previousBackup
                Remove-Item $BackupPath -Force
                Write-OK "Restored. Backup file removed."
                Write-Warn2 "Recommended reboot: Restart-Computer"
                exit 0
            }
            'D' {
                Remove-Item $BackupPath -Force
                Write-OK "Backup deleted. Continuing normally."
            }
            'C' {
                Write-Warn2 "Overwriting existing backup with current values..."
            }
            default {
                Write-Err2 "Unknown choice. Exiting."
                exit 1
            }
        }
    }
}

# --- Read current values ---
Write-Step "Reading current registry values..."
$original = Get-CurrentValues
Show-Values -Values $original -Label "CURRENT"

# --- Check if already Client ---
if (Test-AlreadyClient -Current $original) {
    Write-Warn2 "System ALREADY looks like Client (ProductType=WinNT, InstallationType=Client)."
    Write-Warn2 "Script probably should not run here."
    $confirm = Read-Host "Continue anyway? [y/N]"
    if ($confirm -ne 'y') {
        Write-Info "Cancelled."
        exit 0
    }
}

# --- Save backup ---
Write-Step "Saving backup..."
Save-Backup -Values $original -Path $BackupPath

# --- Switch to Client ---
Write-Step "Switching values to Client..."
try {
    Set-Values -Values $ClientValues
} catch {
    Write-Err2 "Switch failed. Attempting rollback..."
    Set-Values -Values $original
    Remove-Item $BackupPath -Force -ErrorAction SilentlyContinue
    Write-Err2 "Rolled back. Exiting."
    exit 1
}

Write-Step "Verification after switch..."
$afterChange = Get-CurrentValues
Show-Values -Values $afterChange -Label "AFTER SWITCH"

# --- PAUSE ---
Write-Host ""
Write-Host "+==========================================================+" -ForegroundColor Yellow
Write-Host "|                                                          |" -ForegroundColor Yellow
Write-Host "|   Now install your software.                             |" -ForegroundColor Yellow
Write-Host "|                                                          |" -ForegroundColor Yellow
Write-Host "|   DO NOT REBOOT THE SYSTEM!                              |" -ForegroundColor Red
Write-Host "|   If installer offers reboot -- choose 'Later'.          |" -ForegroundColor Red
Write-Host "|                                                          |" -ForegroundColor Yellow
Write-Host "|   When done, return to this window and press ENTER.      |" -ForegroundColor Yellow
Write-Host "|                                                          |" -ForegroundColor Yellow
Write-Host "+==========================================================+" -ForegroundColor Yellow
Write-Host ""
Write-Host "Backup saved at: $BackupPath" -ForegroundColor Gray
Write-Host "If this window is closed -- rerun the script, it will detect" -ForegroundColor Gray
Write-Host "the backup and offer to restore." -ForegroundColor Gray
Write-Host ""

# Clear input buffer to prevent stray keystrokes from triggering the prompt
while ([System.Console]::KeyAvailable) { [void][System.Console]::ReadKey($true) }

# Wait for ENTER (restore) or ESC (abort, keep backup)
do {
    Write-Host "Press [ENTER] to restore Server values, [ESC] to cancel: " -ForegroundColor Cyan -NoNewline
    $key = [System.Console]::ReadKey($true)
    Write-Host ""
    if ($key.Key -eq 'Escape') {
        Write-Warn2 "Cancelled by user. Backup NOT restored automatically."
        Write-Warn2 "Backup still at: $BackupPath"
        Write-Warn2 "Restore manually by rerunning the script."
        exit 2
    }
} while ($key.Key -ne 'Enter')

# --- Restore ---
Write-Step "Restoring original (Server) values..."
try {
    Set-Values -Values $original
} catch {
    Write-Err2 "RESTORE FAILED! Values preserved in backup: $BackupPath"
    Write-Err2 "Restore manually via reg import or rerun the script."
    exit 1
}

Write-Step "Verification after restore..."
$afterRestore = Get-CurrentValues
Show-Values -Values $afterRestore -Label "AFTER RESTORE"

# Sanity check
$allMatch = $true
foreach ($k in $original.Keys) {
    $a = $original[$k]
    $b = $afterRestore[$k]
    if ($a -is [array]) {
        if (($a -join ',') -ne ($b -join ',')) { $allMatch = $false; break }
    } elseif ($a -ne $b) {
        $allMatch = $false; break
    }
}

if ($allMatch) {
    Write-OK "All values match original."
    Remove-Item $BackupPath -Force
    Write-Info "Backup deleted."
} else {
    Write-Err2 "MISMATCH between original and current state!"
    Write-Err2 "Backup PRESERVED at: $BackupPath"
    Write-Err2 "Inspect manually."
    exit 1
}

# --- Reboot prompt ---
Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-OK "Operation completed successfully."
Write-Host "============================================================" -ForegroundColor Green
Write-Host ""
Write-Warn2 "Reboot RECOMMENDED so driver/service changes take effect properly."
Write-Host ""
$reboot = Read-Host "Reboot now? [y/N]"
if ($reboot -eq 'y') {
    Write-Info "Rebooting in 5 seconds... (Ctrl+C to cancel)"
    Start-Sleep -Seconds 5
    Restart-Computer -Force
} else {
    Write-Info "Remember to reboot manually: Restart-Computer"
}
