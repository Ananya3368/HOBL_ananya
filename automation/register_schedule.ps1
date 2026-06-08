# Register the "HOBL Daily Automation" scheduled task.
#
# Run this ONCE, in an elevated (Administrator) PowerShell.
# After that, Windows Task Scheduler fires daily_run.ps1 every day at the
# configured time, regardless of who is logged on, and wakes the machine
# if asleep.
#
# To re-register (e.g. after changing the trigger time), just run again —
# the -Force flag overwrites the existing task.

param(
    [string]$TaskName     = "HOBL Daily Automation",
    [string]$Time         = "00:00",
    [string]$DailyRunPath = ""
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

# Default the script path relative to this file's location so the task points
# at the same automation\ folder this script lives in.
if (-not $DailyRunPath) {
    $DailyRunPath = Join-Path $PSScriptRoot "daily_run.ps1"
}

if (-not (Test-Path $DailyRunPath)) {
    Write-Host " ERROR - daily_run.ps1 not found at: $DailyRunPath" -ForegroundColor Red
    Exit 1
}

# Require admin — Register-ScheduledTask for SYSTEM/HIGHEST needs it.
$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host " ERROR - Must be run from an elevated (Administrator) PowerShell." -ForegroundColor Red
    Exit 1
}

Write-Host "Registering scheduled task '$TaskName'..."
Write-Host "  Trigger: daily at $Time"
Write-Host "  Action:  powershell.exe -File $DailyRunPath"

$action = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-ExecutionPolicy Bypass -NoProfile -File `"$DailyRunPath`""

$trigger = New-ScheduledTaskTrigger -Daily -At $Time

# WakeToRun: wake the host from sleep at trigger time.
# StartWhenAvailable: if the host was off at trigger time, run as soon as it comes back.
# AllowStartIfOnBatteries + DontStopIfGoingOnBatteries: DUT hosts may be on battery.
# ExecutionTimeLimit 0 = no time limit (cycles can be long).
$settings = New-ScheduledTaskSettingsSet `
    -WakeToRun `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 0)

Register-ScheduledTask `
    -TaskName    $TaskName `
    -Description "HOBL automation: re-submits HOBLweb plan templates listed in automation\schedule.config.json once per day with AutoResubmit set so HOBLweb auto-cycles them runsPerDay times." `
    -Action      $action `
    -Trigger     $trigger `
    -Settings    $settings `
    -User        "SYSTEM" `
    -RunLevel    Highest `
    -Force | Out-Null

Write-Host ""
Write-Host "Registered. Useful follow-ups:"
Write-Host "  schtasks /query /tn `"$TaskName`" /v /fo list   # see details + next run time"
Write-Host "  schtasks /run   /tn `"$TaskName`"               # force-fire now (best smoke test)"
Write-Host "  schtasks /change /tn `"$TaskName`" /disable     # pause"
Write-Host "  schtasks /delete /tn `"$TaskName`" /f           # remove"
