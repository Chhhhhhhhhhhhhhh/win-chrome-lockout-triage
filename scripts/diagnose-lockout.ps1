<#
.SYNOPSIS
    Read-only diagnostic script for Windows PIN 0xC0000234 / local account lockout
    potentially triggered by Chromium 153+ blank-password probing (Event 4625 / 4740).
.DESCRIPTION
    Works without Administrator privileges for SAM lockout policy, live ADSI counters,
    Windows Hello (HelloForBusiness), Winlogon auth codes, installed Chrome version,
    and ephemeral Playwright profiles. If run elevated, automatically queries the
    Security event log for Event IDs 4740 and 4625 as well.
.PARAMETER Hours
    Lookback window in hours for event logs (default: 6).
.PARAMETER UserName
    Local username to inspect (defaults to current user).
#>
[CmdletBinding()]
param(
    [int]$Hours = 6,
    [string]$UserName = $env:USERNAME
)

$ErrorActionPreference = 'SilentlyContinue'
$since = (Get-Date).AddHours(-$Hours)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

Write-Output "=== ENVIRONMENT ==="
Write-Output ("Timestamp   : {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"))
Write-Output ("Target User : {0}" -f $UserName)
Write-Output ("Elevated    : {0}" -f $isAdmin)
Write-Output ("Lookback    : last {0} hour(s) (since {1})" -f $Hours, $since.ToString("yyyy-MM-dd HH:mm:ss"))

Write-Output "`n=== 1. LOCAL ACCOUNT LOCKOUT POLICY (net accounts) ==="
net accounts | Select-String -Pattern "Lockout|锁定" | ForEach-Object { $_.Line.Trim() }

Write-Output "`n=== 2. LIVE SAM COUNTER (ADSI, NO ADMIN NEEDED) ==="
try {
    $adsiUser = [ADSI]"WinNT://$env:COMPUTERNAME/$UserName,user"
    [PSCustomObject]@{
        User                       = $UserName
        IsAccountLocked            = $adsiUser.InvokeGet('IsAccountLocked')
        BadPasswordAttempts        = $adsiUser.InvokeGet('BadPasswordAttempts')
        MaxBadPasswordsAllowed     = $adsiUser.InvokeGet('MaxBadPasswordsAllowed')
        AutoUnlockIntervalSec      = $adsiUser.InvokeGet('AutoUnlockInterval')
        LockoutObservationSec      = $adsiUser.InvokeGet('LockoutObservationInterval')
    } | Format-Table -AutoSize
} catch {
    Write-Output "ADSI lookup failed: $($_.Exception.Message)"
}

Write-Output "=== 3. SYSTEM CHROME VERSION ==="
$chromeCandidates = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LocalAppData\Google\Chrome\Application\chrome.exe"
)
$chromeFound = $false
foreach ($path in $chromeCandidates) {
    if (Test-Path $path) {
        $ver = (Get-Item $path).VersionInfo.ProductVersion
        $major = if ($ver -match '^(\d+)') { [int]$matches[1] } else { 0 }
        $affected = ($major -ge 153)
        Write-Output ("Chrome Path : {0}" -f $path)
        Write-Output ("Version     : {0} (Chromium 153+ blank-password probe: {1})" -f $ver, $affected)
        $chromeFound = $true
        break
    }
}
if (-not $chromeFound) { Write-Output "System Google Chrome not found in standard paths." }

Write-Output "`n=== 4. WINDOWS HELLO (HelloForBusiness/Operational Event 7001) ==="
$helloEvents = Get-WinEvent -FilterHashtable @{
    LogName   = 'Microsoft-Windows-HelloForBusiness/Operational'
    Id        = 7001
    StartTime = $since
} -ErrorAction SilentlyContinue | Sort-Object TimeCreated

if ($helloEvents) {
    $helloEvents | ForEach-Object {
        $status = if ($_.Message -match 'Authentication Error Status:\s*(0x[0-9A-Fa-f]+)') { $matches[1] } else { 'N/A' }
        $sub    = if ($_.Message -match 'Authentication Error Substatus:\s*(0x[0-9A-Fa-f]+)') { $matches[1] } else { 'N/A' }
        $cnt    = if ($_.Message -match 'Software Lockout Counter:\s*(\d+)') { $matches[1] } else { 'N/A' }
        [PSCustomObject]@{
            Time                   = $_.TimeCreated
            Status                 = $status
            Substatus              = $sub
            SoftwareLockoutCounter = $cnt
        }
    } | Format-Table -AutoSize
    Write-Output "Hint: Status 0xC0000234 + SoftwareLockoutCounter=0 means the underlying Windows account was locked (NOT a broken PIN/TPM)."
} else {
    Write-Output "No HelloForBusiness 7001 errors in the last $Hours hour(s)."
}

Write-Output "`n=== 5. WINLOGON AUTH RESULTS (Winlogon/Operational Event 2) ==="
$wlEvents = Get-WinEvent -FilterHashtable @{
    LogName   = 'Microsoft-Windows-Winlogon/Operational'
    Id        = 2
    StartTime = $since
} -ErrorAction SilentlyContinue | Sort-Object TimeCreated

if ($wlEvents) {
    $wlEvents | ForEach-Object {
        $code = if ($_.Message -match 'Result\s+(\d+)') { $matches[1] } else { $_.Message }
        $meaning = switch ($code) {
            '0'    { 'Success' }
            '1909' { 'ERROR_ACCOUNT_LOCKED_OUT (0xC0000234)' }
            '1326' { 'ERROR_LOGON_FAILURE (wrong PIN/password; not locked)' }
            default { 'Other' }
        }
        [PSCustomObject]@{ Time = $_.TimeCreated; Result = $code; Meaning = $meaning }
    } | Format-Table -AutoSize
} else {
    Write-Output "No Winlogon auth stop events in the last $Hours hour(s)."
}

Write-Output "=== 6. RECENT EPHEMERAL PLAYWRIGHT CHROME PROFILES IN %TEMP% ==="
$tmpProfiles = Get-ChildItem $env:TEMP -Directory -Filter "playwright_chromiumdev_profile-*" -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -ge $since } |
    Sort-Object LastWriteTime
if ($tmpProfiles) {
    $tmpProfiles | Select-Object Name, CreationTime, LastWriteTime | Format-Table -AutoSize
} else {
    Write-Output "No recent playwright_chromiumdev_profile-* directories in %TEMP% (may have been cleaned up on exit)."
}

Write-Output "=== 7. SECURITY LOG (EVENT 4740 & 4625) ==="
if ($isAdmin) {
    $secScript = Join-Path $PSScriptRoot "check-security-4625.ps1"
    if (Test-Path $secScript) {
        & $secScript -Hours $Hours
    }
} else {
    Write-Output "Not running as Administrator; Security.evtx cannot be read in this shell."
    Write-Output "Run the read-only Admin script to pinpoint the exact caller process / source IP:"
    Write-Output "  powershell -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'check-security-4625.ps1')`" -Hours $Hours"
}
