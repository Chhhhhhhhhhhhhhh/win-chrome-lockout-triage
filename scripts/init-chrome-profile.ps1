<#
.SYNOPSIS
    Creates and pre-seeds a reusable Chrome user-data-dir Local State file so
    Chromium 153+ skips the blank-password LogonUser probe (Event 4625 / 0xc000006a).
.PARAMETER ProfileDir
    Target Chrome user-data-dir path. Defaults to %USERPROFILE%\.cache\playwright-chrome-profile.
.PARAMETER Force
    Overwrite or update password_manager keys even if Local State already exists.
#>
[CmdletBinding()]
param(
    [string]$ProfileDir = (Join-Path $env:USERPROFILE ".cache\playwright-chrome-profile"),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
$localStatePath = Join-Path $ProfileDir "Local State"

# Chromium base::Time: microseconds since 1601-01-01T00:00:00Z (FILETIME / 10)
$nowChromiumUs = ([int64]((Get-Date).ToUniversalTime().ToFileTimeUtc() / 10)).ToString()

if ((Test-Path $localStatePath) -and (-not $Force)) {
    $raw = Get-Content -Path $localStatePath -Raw -Encoding UTF8
    $json = $raw | ConvertFrom-Json
    if ($json.password_manager -and ($json.password_manager.os_password_blank -eq $false) -and $json.password_manager.os_password_last_changed) {
        Write-Output "Local State is already seeded: $localStatePath"
        Write-Output "Use -Force to refresh os_password_last_changed (e.g. after changing your Windows password)."
        exit 0
    }
    # Merge into existing Local State without clobbering other Chrome settings
    $pm = [PSCustomObject]@{
        had_biometrics_available = $true
        is_biometric_avaliable   = $true
        os_password_blank        = $false
        os_password_last_changed = $nowChromiumUs
    }
    if ($json.PSObject.Properties['password_manager']) {
        $json.password_manager = $pm
    } else {
        $json | Add-Member -NotePropertyName 'password_manager' -NotePropertyValue $pm
    }
    $out = $json | ConvertTo-Json -Depth 12
    [System.IO.File]::WriteAllText($localStatePath, $out, [System.Text.UTF8Encoding]::new($false))
    Write-Output "Updated password_manager cache in existing Local State: $localStatePath"
    exit 0
}

$seed = [PSCustomObject]@{
    password_manager = [PSCustomObject]@{
        had_biometrics_available = $true
        is_biometric_avaliable   = $true
        os_password_blank        = $false
        os_password_last_changed = $nowChromiumUs
    }
} | ConvertTo-Json -Depth 5

[System.IO.File]::WriteAllText($localStatePath, $seed, [System.Text.UTF8Encoding]::new($false))
Write-Output "Seeded Local State successfully: $localStatePath"
Write-Output "Reuse this path with Playwright launch_persistent_context, playwright-cli --profile, or chrome.exe --user-data-dir."
