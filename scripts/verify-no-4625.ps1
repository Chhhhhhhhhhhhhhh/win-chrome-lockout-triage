<#
.SYNOPSIS
    Non-admin regression verifier: runs a command and checks whether Windows SAM
    BadPasswordAttempts increased (indicating an Event 4625 logon failure).
.PARAMETER Command
    The PowerShell command string to execute and verify.
.PARAMETER UserName
    Local username to monitor (defaults to current user).
.PARAMETER WaitSeconds
    Seconds to wait after command exit before sampling SAM (default: 2).
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Command,
    [string]$UserName = $env:USERNAME,
    [int]$WaitSeconds = 2
)

function Get-SamState {
    param([string]$User)
    $u = [ADSI]"WinNT://$env:COMPUTERNAME/$User,user"
    try {
        $badPwd = [int]$u.InvokeGet('BadPasswordAttempts')
        $locked = [bool]$u.InvokeGet('IsAccountLocked')
    } catch {
        Write-Error "Failed to query SAM state for local user '$User': $($_.Exception.Message)"
        exit 1
    }
    [PSCustomObject]@{
        BadPwd = $badPwd
        Locked = $locked
    }
}

$before = Get-SamState -User $UserName
Write-Output ("BEFORE | User={0} BadPasswordAttempts={1} IsAccountLocked={2}" -f $UserName, $before.BadPwd, $before.Locked)

Write-Output ("RUN    | {0}" -f $Command)
Invoke-Expression $Command
$cmdExit = $LASTEXITCODE

if ($WaitSeconds -gt 0) {
    Start-Sleep -Seconds $WaitSeconds
}

$after = Get-SamState -User $UserName
$delta = $after.BadPwd - $before.BadPwd
Write-Output ("AFTER  | User={0} BadPasswordAttempts={1} IsAccountLocked={2} Delta={3}" -f $UserName, $after.BadPwd, $after.Locked, $delta)

if ($delta -gt 0 -or $after.Locked) {
    Write-Warning "FAIL: Command triggered +$delta failed logon(s) (Event 4625). Do NOT run this in a loop!"
    exit 2
}

Write-Output "PASS: Zero failed logon attempts triggered."
if ($null -ne $cmdExit -and $cmdExit -ne 0) {
    Write-Warning "Note: Command exited with code $cmdExit, though BadPasswordAttempts delta was 0."
}
exit 0
