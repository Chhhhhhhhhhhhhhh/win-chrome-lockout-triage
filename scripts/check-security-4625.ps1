<#
.SYNOPSIS
    Read-only Administrator query for Windows Security Event IDs 4740 (Account Lockout)
    and 4625 (Failed Logon) using locale-independent XML parsing.
.PARAMETER Hours
    Lookback window in hours (default: 4).
.PARAMETER UserName
    Optional filter for TargetUserName. Leave empty to show all users.
#>
[CmdletBinding()]
param(
    [int]$Hours = 4,
    [string]$UserName = ""
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if (-not $isAdmin) {
    Write-Error "Administrator privileges are required to read the Windows Security event log. Please re-run in an elevated PowerShell."
    exit 1
}

$start = (Get-Date).AddHours(-$Hours)
$end   = Get-Date

try {
    $events = Get-WinEvent -FilterHashtable @{
        LogName   = 'Security'
        Id        = 4740, 4625
        StartTime = $start
        EndTime   = $end
    } -ErrorAction Stop
} catch {
    if ($_.FullyQualifiedErrorId -match 'NoMatchingEventsFound') {
        Write-Output "No Event 4740 or 4625 entries found in the last $Hours hour(s)."
        exit 0
    }
    throw
}

$rows = $events | ForEach-Object {
    $xml = [xml]$_.ToXml()
    $d = @{}
    $xml.Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
    [PSCustomObject]@{
        Time        = $_.TimeCreated
        Id          = $_.Id
        User        = $d['TargetUserName']
        LogonType   = $d['LogonType']
        Status      = $d['Status']
        SubStatus   = $d['SubStatus']
        SourceIP    = $d['IpAddress']
        Workstation = if ($_.Id -eq 4740) { $d['TargetDomainName'] } else { $d['WorkstationName'] }
        Process     = $d['ProcessName']
        ProcessId   = $d['ProcessId']
        AuthPkg     = $d['AuthenticationPackageName']
    }
} | Where-Object {
    [string]::IsNullOrEmpty($UserName) -or ($_.User -eq $UserName)
} | Sort-Object Time

if (-not $rows) {
    Write-Output "No matching Event 4740/4625 entries found."
    exit 0
}

# The process path distinguishes a system installation from the Playwright cache.
# A wide table can silently truncate it on an ordinary terminal.
$rows | Format-List

$chromeHits = @($rows | Where-Object {
    $_.Id -eq 4625 -and $_.LogonType -eq '2' -and $_.SubStatus -ieq '0xc000006a' -and
        $_.Process -match '(^|[\\/])(chrome|chromium|chrome-headless-shell|headless_shell)\.exe$'
})
$lockouts   = @($rows | Where-Object { $_.Id -eq 4740 })
Write-Output ("Summary: Total={0}, Chromium-family 4625 (type 2, 0xc000006a)={1}, Lockouts (4740)={2}" -f @($rows).Count, $chromeHits.Count, $lockouts.Count)
