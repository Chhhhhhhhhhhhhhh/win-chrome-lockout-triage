---
name: win-chrome-lockout-triage
description: >-
  Diagnose and prevent Windows "Your PIN isn't available (status: 0xc0000234, substatus: 0x0)"
  and local account lockouts (Event ID 4625 SubStatus 0xc000006a / Event ID 4740) triggered by
  Chromium 153+ (chrome.exe) blank-password probing during browser automation (Playwright,
  playwright-cli, Puppeteer, Selenium, or headless chrome.exe --print-to-pdf). Use whenever a
  Windows user reports PIN 0xc0000234, unexpected account lockout, Event 4625 from chrome.exe,
  or before running burst headless Chrome automation on Windows.
---

# Windows Chrome Automation Lockout Triage (`0xC0000234` / Event `4625` / `4740`)

This skill guides safe, read-only root-cause triage and non-destructive prevention when Windows
11 local accounts lock out (`0xC0000234` / `STATUS_ACCOUNT_LOCKED_OUT`) after running browser
automation tools against system Google Chrome (`153+`).

> **Golden Rule**: Never delete `C:\Windows\ServiceProfiles\LocalService\AppData\Local\Microsoft\Ngc`,
> never reset Windows Hello PIN, and never disable Windows' `net accounts` lockout policy before
> confirming the root cause.

## When to Use

Activate this skill when:
- Windows lock screen shows: *"Something went wrong and your PIN isn't available (status: 0xc0000234, substatus: 0x0)"* (Chinese: *"出现问题，你的PIN 不可用（状态：0xc0000234，子状态：0x0）"*).
- Restarting Windows does not fix the PIN immediately, and it recovers automatically after ~10–15 minutes.
- Windows Security Event Log shows `Event ID 4625` (`LogonType = 2`, `SubStatus = 0xc000006a`) from `chrome.exe` or `Event ID 4740`.
- Setting up Playwright, `playwright-cli`, Puppeteer, Selenium, or `chrome.exe --headless --print-to-pdf` on Windows 11.

## Choose Workflow Mode

- **Mode A — Incident Triage (user already hit `0xC0000234` / lockout)**: Follow **Step 1 → Step 2 (Admin Security log) → Fix & Prevention → Verification**.
- **Mode B — Upfront Prevention (no lockout yet; hardening before automation)**: Check exposure (`net accounts` + system Chrome `>= 153`, or run Step 1), **skip Step 2** (no Admin Security log needed), and go directly to **Fix & Prevention → Verification**.

## Triage Workflow (Strictly Read-Only First)

### Step 1 — Run Non-Admin Read-Only Diagnostics
Execute [scripts/diagnose-lockout.ps1](./scripts/diagnose-lockout.ps1) in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

Interpret the key signals:
1. **Account policy (`net accounts`)**: Check `Lockout threshold`, `Lockout duration`, `Lockout observation window` (Windows 11 22H2+ defaults to `10 / 10 / 10`).
2. **Windows Hello (`HelloForBusiness/Operational` Event `7001`)**:
   - `Authentication Error Status: 0xC0000234` with **`Software Lockout Counter: 0`** proves the PIN container and TPM are healthy — the underlying Windows account itself is locked.
3. **Winlogon (`Winlogon/Operational` Event `2`)**:
   - `Result 1909` = `ERROR_ACCOUNT_LOCKED_OUT` (persists across reboot until lockout duration expires).
   - `Result 1326` = wrong password/PIN (confirms lockout has already cleared).
4. **Live SAM state (ADSI, no admin needed)**:
   - Inspect `BadPasswordAttempts` and `IsAccountLocked` for the current user.
5. **Chrome version & ephemeral profiles**:
   - System Chrome `>= 153` plus `%TEMP%\playwright_chromiumdev_profile-*` directories strongly indicates the Chromium blank-password probe.

### Step 2 — Confirm Culprit in Windows Security Log (Admin, Read-Only)
Reading `Security.evtx` requires an elevated PowerShell. If not elevated, ask the user to run
[scripts/check-security-4625.ps1](./scripts/check-security-4625.ps1) in an **Administrator PowerShell**:

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4
```

**Confirmed Chromium Blank-Password Probe Signature**:
- Multiple `Event ID 4625` entries with `LogonType = 2`, `Status = 0xc000006d`, `SubStatus = 0xc000006a`, `Process = ...\chrome.exe`, `SourceIP = -`.
- Reaching the lockout threshold (default 10 failures with `< 10 min` gaps) triggers `Event ID 4740`.
- **If `SourceIP` is an external/LAN IP or `Process` is NOT `chrome.exe`**, stop assuming Chrome — investigate RDP/SMB brute force, cached credentials, scheduled tasks, or local services instead.

For full technical internals (`password_manager_util_win.cc` / `CheckBlankPasswordWithPrefs`), read [references/root-cause.md](./references/root-cause.md).

## Fix & Prevention (Zero Windows System Changes)

Apply these 3 rules to browser automation code and agent configurations:

1. **Default to Playwright's bundled Chromium**:
   - Omit `channel="chrome"` / `channel: 'chrome'` in Playwright.
   - Omit `--browser=chrome` in `playwright-cli`.
2. **Never cold-start system `chrome.exe` with a fresh empty `--user-data-dir`**:
   - Pre-seed a reusable profile once with [scripts/init-chrome-profile.ps1](./scripts/init-chrome-profile.ps1):
     ```powershell
     powershell -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1
     ```
   - Sequential runs: reuse `%USERPROFILE%\.cache\playwright-chrome-profile`:
     - Playwright: `launch_persistent_context` / `launchPersistentContext` (see [examples/safe_playwright.py](./examples/safe_playwright.py) and [examples/safe_playwright.mjs](./examples/safe_playwright.mjs)).
     - `playwright-cli`: pass `--profile=%USERPROFILE%\.cache\playwright-chrome-profile`.
     - Headless CLI (`--print-to-pdf`): pass `--user-data-dir="%USERPROFILE%\.cache\playwright-chrome-profile"`.
   - Parallel runs: pre-write `Local State` (`password_manager.os_password_blank = false`, `had_biometrics_available = true`, `is_biometric_avaliable = true`, current Chromium microsecond timestamp `os_password_last_changed`) into each isolated temporary `--user-data-dir` before launch.
3. **Reuse a single browser session** across multi-step QA / screenshot / PDF jobs instead of burst cold-launching multiple browser processes.

To install persistent rules across AI coding agents (Antigravity, Codex, Claude Code, WorkBuddy, Cursor, Cline, Trae, Qoder, OpenCode, Copilot), see [references/agent-rules-template.md](./references/agent-rules-template.md).

## Verification (No Admin Required)

Verify that a fixed automation command produces **zero** `LogonUser` failures using [scripts/verify-no-4625.ps1](./scripts/verify-no-4625.ps1):

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python your_script.py"
```

Expected result: `Delta = 0` (`BadPasswordAttempts` unchanged before and after execution).
