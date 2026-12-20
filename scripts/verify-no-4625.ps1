<#
.SYNOPSIS
    Sample a local account's SAM counters around one trusted command.
    A zero delta neither queries Event 4625 nor attributes logons to a process.
.PARAMETER Command
    One trusted command. Runs in a fresh non-interactive PowerShell without profiles.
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
    [ValidateRange(0, 3600)][int]$WaitSeconds = 2
)

$ErrorActionPreference = 'Stop'

function Get-SamState {
    param([string]$User)
    $u = [ADSI]"WinNT://$env:COMPUTERNAME/$User,user"
    try {
        $badPwd = $u.InvokeGet('BadPasswordAttempts')
        $locked = $u.InvokeGet('IsAccountLocked')
        if ($null -eq $badPwd -or $null -eq $locked) { throw 'Incomplete SAM response.' }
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

if ($before.Locked -or $before.BadPwd -ne 0) {
    Write-Warning "Stopped before execution. Investigate the lockout or existing failed attempts first."
    exit 2
}

# A child shell keeps even an explicit "exit" from skipping the second sample.
Write-Output "RUN    | Sampling one command"
$shell = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
try {
    & (Join-Path $PSHOME $shell) -NoProfile -NonInteractive -OutputFormat Text -Command {
        param($source)
        $ErrorActionPreference = 'Stop'
        & ([scriptblock]::Create($source))
        $ok = $?
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
        if (-not $ok) { exit 1 }
    } -Args $Command
    $cmdExit = $LASTEXITCODE
} catch {
    $cmdExit = 1
    Write-Warning $_.Exception.Message
}

if ($WaitSeconds -gt 0) {
    Start-Sleep -Seconds $WaitSeconds
}

$after = Get-SamState -User $UserName
$delta = $after.BadPwd - $before.BadPwd
Write-Output ("AFTER  | User={0} BadPasswordAttempts={1} IsAccountLocked={2} Delta={3}" -f $UserName, $after.BadPwd, $after.Locked, $delta)

if ($delta -ne 0 -or $after.Locked) {
    Write-Warning "Account state changed. Stop launches and review Security events 4625/4740."
    exit 2
}

if ($cmdExit -ne 0) {
    Write-Warning "Command failed (exit $cmdExit). The launch is unverified."
    exit 1
}
Write-Output "No SAM increase observed. Check Security events 4625/4740 for process evidence."
exit 0
