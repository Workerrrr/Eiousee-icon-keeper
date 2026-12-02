# =============================================================
#  Setup-AutoBackup.ps1 - create / change / remove the auto-backup task
#
#  Run by double-clicking setup-auto-backup.bat (interactive), or with params:
#    powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Mode Daily -Time 21:00
#    powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Mode Hourly -Hours 6
#    powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Status
#    powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Remove
#
#  The task runs IconKeeper.ps1 -Action Save as the current user,
#  only while the user is logged on (a desktop session is required).
# =============================================================
param(
    [ValidateSet('Daily','Hourly')][string]$Mode = '',
    [string]$Time = '',
    [int]$Hours = 0,
    [switch]$Remove,
    [switch]$Status
)

$ErrorActionPreference = 'Continue'
$toolDir = $PSScriptRoot
if (-not $toolDir) { $toolDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$taskName = 'IconKeeper-AutoBackup'
$script = Join-Path $toolDir 'IconKeeper.ps1'

function Show-Status {
    Write-Output ('task: ' + $taskName)
    & schtasks.exe /query /tn $taskName
    if ($LASTEXITCODE -ne 0) { Write-Output '(task does not exist)' }
}

if ($Remove) {
    & schtasks.exe /delete /tn $taskName /f
    if ($LASTEXITCODE -eq 0) { Write-Output ('removed task: ' + $taskName) } else { Write-Output 'task did not exist / delete failed' }
    exit 0
}
if ($Status) { Show-Status; exit 0 }

# interactive mode
if ($Mode -eq '') {
    Write-Output 'IconKeeper auto-backup setup'
    Write-Output '  1) daily at a fixed time (default 21:00)'
    Write-Output '  2) every N hours (default 6)'
    Write-Output '  3) remove the task'
    $c = Read-Host 'choice [1]'
    if ($c -eq '3') {
        & schtasks.exe /delete /tn $taskName /f
        exit $LASTEXITCODE
    }
    if ($c -eq '2') { $Mode = 'Hourly' } else { $Mode = 'Daily' }
}
if ($Mode -eq 'Daily' -and $Time -eq '') {
    $t = Read-Host 'backup time (HH:mm, default 21:00)'
    if ($t) { $Time = $t } else { $Time = '21:00' }
}
if ($Mode -eq 'Hourly' -and ($Hours -lt 1 -or $Hours -gt 23)) {
    $h = Read-Host 'interval in hours (1-23, default 6)'
    if ($h) { $Hours = [int]$h } else { $Hours = 6 }
}

if (-not (Test-Path $script)) { Write-Output 'ERROR: IconKeeper.ps1 not found next to this script'; exit 1 }
$action = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $script + '" -Action Save'
$user = $env:USERNAME

if ($Mode -eq 'Daily') {
    if ($Time -notmatch '^\d{1,2}:\d{2}$') { Write-Output ('ERROR: invalid time "' + $Time + '" (use HH:mm)'); exit 1 }
    Write-Output ('creating: daily at ' + $Time)
    & schtasks.exe /create /tn $taskName /sc daily /st $Time /ru $user /it /tr $action /f
} else {
    Write-Output ('creating: every ' + $Hours + ' hour(s)')
    & schtasks.exe /create /tn $taskName /sc hourly /mo $Hours /ru $user /it /tr $action /f
}
if ($LASTEXITCODE -ne 0) { Write-Output 'ERROR: task creation failed (see message above)'; exit 1 }
Write-Output ''
Show-Status
Write-Output ''
Write-Output 'done. run setup-auto-backup.bat again to change or remove it.'
