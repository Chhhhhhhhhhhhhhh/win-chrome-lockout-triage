<#
.SYNOPSIS
    Prepare a dedicated automation user-data directory while the browser is closed.
    Use only for a password-protected local Windows account. This is a mitigation,
    not a guarantee that a browser launch will produce no logon failures.
.PARAMETER ProfileDir
    Defaults to %USERPROFILE%\.cache\playwright-chrome-profile.
.PARAMETER Force
    Refresh the four cache entries, preserving other settings. No age-based expiry.
#>
[CmdletBinding()]
param(
    [string]$ProfileDir = (Join-Path $env:USERPROFILE ".cache\playwright-chrome-profile"),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProfileDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProfileDir)
[IO.Directory]::CreateDirectory($ProfileDir) | Out-Null
$localStatePath = Join-Path $ProfileDir 'Local State'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$existing = [IO.File]::Exists($localStatePath)
$state = [PSCustomObject]@{}

if ($existing) {
    # Never treat a read/parse error as an empty profile, even with -Force.
    $raw = [IO.File]::ReadAllText($localStatePath, $utf8)
    if ($raw -notmatch '^\s*\{') { throw 'Local State must be a JSON object.' }
    $options = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
        $options.DateKind = 'String'
    }
    $state = ConvertFrom-Json -InputObject $raw @options
}

if (-not $state.PSObject.Properties['password_manager']) {
    $state | Add-Member -NotePropertyName password_manager -NotePropertyValue ([PSCustomObject]@{})
}
$pm = $state.password_manager
if ($pm -isnot [System.Management.Automation.PSCustomObject]) {
    throw 'Local State password_manager must be a JSON object.'
}

$stamp = $pm.os_password_last_changed
if (-not $Force -and $pm.os_password_blank -is [bool] -and !$pm.os_password_blank -and
    $stamp -is [string] -and $stamp -cmatch '^[1-9][0-9]{16}$') {
    Write-Output "Existing cache retained. Verify the actual launch separately: $localStatePath"
    return
}

# Chromium base::Time is an int64 stored as a decimal STRING, in microseconds since 1601.
$nowUs = [Math]::Floor([decimal][DateTime]::UtcNow.ToFileTimeUtc() / 10)
$cache = @{
    had_biometrics_available = $true
    is_biometric_avaliable   = $true
    os_password_blank        = $false
    os_password_last_changed = $nowUs.ToString('0', [Globalization.CultureInfo]::InvariantCulture)
}
$pm | Add-Member -NotePropertyMembers $cache -Force

# Serialize first and replace only after the complete write succeeds.
$outputJson = ConvertTo-Json -InputObject $state -Depth 100 -Compress -WarningAction Stop
$tempPath = Join-Path $ProfileDir ([IO.Path]::GetRandomFileName())
try {
    [IO.File]::WriteAllText($tempPath, $outputJson, $utf8)
    if ($existing) {
        [IO.File]::Replace($tempPath, $localStatePath, [NullString]::Value)
    } else {
        [IO.File]::Move($tempPath, $localStatePath)
    }
} finally {
    if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) }
}
Write-Output "Prepared automation profile. Verify the actual launch separately: $localStatePath"
