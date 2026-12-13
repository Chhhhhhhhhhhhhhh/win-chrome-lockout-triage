# Win Chrome Lockout Triage (`0xC0000234` / Event `4625` / `4740`)

**English** | [简体中文](./README.zh-CN.md)

An **Agent Skill** and **Windows PowerShell diagnostic toolkit** for diagnosing and preventing the Windows 11 *"Your PIN isn't available (status: 0xc0000234, substatus: 0x0)"* lockout caused by **Chromium 153+ (`chrome.exe`) blank-password probing** during browser automation (**Playwright**, `playwright-cli`, **Puppeteer**, **Selenium**, or headless `chrome.exe --print-to-pdf`).

Works directly for **both humans** (copy-paste scripts) and **AI coding agents** (Antigravity, Claude Code, Codex, WorkBuddy, Cursor, Cline, Trae, Qoder, OpenCode, Copilot).

---

## Why Does This Happen?

1. **Error `0xC0000234` is NOT a broken PIN or TPM**:
   - `0xC0000234` = `STATUS_ACCOUNT_LOCKED_OUT` (Win32 `1909`).
   - Windows 11 22H2+ enables a default local account lockout policy (**10 failed attempts → locked for 10 minutes**). Rebooting does **not** reset this timer, which is why waiting ~10–15 minutes magically "fixes" it.
2. **Chromium 153+ probes for a blank Windows password on fresh profiles**:
   - On Windows, Chromium's `chrome/browser/password_manager/password_manager_util_win.cc` (`CheckBlankPasswordWithPrefs`) checks whether the local account has a blank password by calling:
     ```cpp
     LogonUser(username, L".", L"", LOGON32_LOGON_INTERACTIVE, ...);
     ```
   - Because your Windows account **has a password**, Windows rejects the empty-password probe and records **Security Event `4625`** (`LogonType = 2`, `SubStatus = 0xc000006a`, Caller: `chrome.exe`), incrementing `BadPasswordAttempts` by `+1`.
3. **Why normal Chrome use is fine, but automation locks you out**:
   - Normal Chrome caches the check in `Local State` (`password_manager.os_password_blank` & `password_manager.os_password_last_changed`).
   - Ephemeral automation launches — `chromium.launch(channel="chrome")`, `playwright-cli open --browser=chrome`, or `chrome.exe --headless=new --user-data-dir=<new-empty-dir> --print-to-pdf` — start from a **brand-new empty `--user-data-dir`** every time with no `Local State` cache.
   - Launch system Chrome 10 times with `< 10 min` gaps between runs → **Event `4740` (Account Lockout)**. Your active desktop stays open silently until you lock the screen and try to unlock with PIN (`0xC0000234`).

> **Do NOT delete `C:\Windows\ServiceProfiles\LocalService\AppData\Local\Microsoft\Ngc` or disable Windows' lockout policy.** Fix the browser launch instead.

---

## Copy-Paste Prompts for Your AI Agent

Don't want to run scripts manually? Pick the prompt that matches your situation and paste it directly into **Antigravity, Claude Code, Codex, WorkBuddy, Cursor, Cline, Trae, Qoder, or OpenCode**:

### Scenario A: Already Hit PIN `0xC0000234` / Account Lockout (Diagnose + Fix)
```text
My Windows 11 lock screen showed "Your PIN isn't available (status: 0xc0000234, substatus: 0x0)" and recovered after ~10-15 minutes.
Follow https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage (do NOT modify any Windows system files, registry keys, lockout policies, or the Ngc folder):
1. Run read-only diagnostics first: check net accounts, ADSI BadPasswordAttempts/IsAccountLocked, HelloForBusiness/Operational (Event 7001), Winlogon/Operational (Event 2), installed Chrome version, and recent %TEMP%\playwright_chromiumdev_profile-* folders.
2. Tell me whether this is an account lockout vs. PIN/TPM failure. If you lack Administrator privileges to read Security.evtx, give me a single read-only Admin PowerShell command to query Event IDs 4740 and 4625 so I can paste the output back to confirm the exact culprit.
3. Once confirmed as Chromium 153+ blank-password probing (Event 4625 / 0xc000006a), initialize %USERPROFILE%\.cache\playwright-chrome-profile\Local State (scripts/init-chrome-profile.ps1), fix any unsafe Chrome launches in my workspace, add the global rule from references/agent-rules-template.md to all AI coding agents on my machine, and verify with scripts/verify-no-4625.ps1 that BadPasswordAttempts delta is 0.
```

### Scenario B: Haven't Hit It Yet — Prevent It Upfront
```text
I use Playwright / browser automation / AI coding agents on Windows 11 and want to prevent Chrome 153+ blank-password probing (Event 4625 / 0xc000006a -> PIN 0xc0000234 lockout) before it happens.
Follow https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage without modifying any Windows system files or security policies:
1. Check if my PC is exposed (Windows local lockout policy via net accounts + installed Chrome version >= 153).
2. Create and pre-seed %USERPROFILE%\.cache\playwright-chrome-profile\Local State (via scripts/init-chrome-profile.ps1).
3. Scan my current workspace for Playwright / playwright-cli / Puppeteer / Selenium / headless chrome.exe calls that launch system Chrome with an ephemeral empty --user-data-dir, and switch them to bundled Chromium or the pre-seeded persistent profile.
4. Install the global anti-lockout rule from references/agent-rules-template.md into all AI coding agents on my machine so future sessions never trigger Event 4625/4740.
5. Verify with scripts/verify-no-4625.ps1 that BadPasswordAttempts delta is 0.
```

---

## Install as an Agent Skill

### Option 1: Universal Skills CLI (`npx skills`)
```bash
npx skills add Chhhhhhhhhhhhhhh/win-chrome-lockout-triage
```

### Option 2: Clone directly into your agent's skills directory
```bash
# Universal / Antigravity / Codex / OpenCode
git clone https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage.git ~/.agents/skills/win-chrome-lockout-triage

# Or Claude Code
git clone https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage.git ~/.claude/skills/win-chrome-lockout-triage
```

### Option 3: Add a permanent always-on prevention rule to your AI agents
Copy the concise rule block from [references/agent-rules-template.md](./references/agent-rules-template.md) into your agent's global rules (`~/.gemini/config/rules/`, `~/.codex/AGENTS.md`, `~/.claude/CLAUDE.md`, `~/.workbuddy/rules/`, `~/Documents/Cline/Rules/`, etc.).

---

## Quick Diagnosis (For Humans & Agents)

### 1. Non-Admin Read-Only Triage
Checks `net accounts`, live ADSI `BadPasswordAttempts` & `IsAccountLocked`, `HelloForBusiness` (`Software Lockout Counter`), `Winlogon` (`Result 1909`), installed Chrome version, and leftover Playwright temp profiles:

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

### 2. Confirm Culprit in Windows Security Log (Admin PowerShell, Read-Only)
Locale-independent XML query for Event `4740` (Account Lockout) and `4625` (Failed Logon):

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4
```

If you see repeated `4625` entries with `SubStatus = 0xc000006a`, `LogonType = 2`, and `Process = ...\chrome.exe` leading into `4740`, you have a 100% match.

---

## Permanent Fix (Zero Windows System Modifications)

### 1. Default to Playwright's bundled Chromium
Do **not** pass `channel="chrome"` / `channel: 'chrome'` or `playwright-cli --browser=chrome` unless you specifically need proprietary Chrome codecs/DRM. Playwright's bundled Chromium / `chromium_headless_shell` does not trigger `4625`.

### 2. Pre-seed a reusable profile when system `chrome.exe` is required
Run once (creates `%USERPROFILE%\.cache\playwright-chrome-profile\Local State` with cached `password_manager` keys):

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1
```

Then pass that profile path whenever launching system Chrome:
- **Python / Node Playwright**: use `launch_persistent_context` / `launchPersistentContext` — see drop-in helpers [examples/safe_playwright.py](./examples/safe_playwright.py) and [examples/safe_playwright.mjs](./examples/safe_playwright.mjs).
- **`playwright-cli`**: `playwright-cli open <url> --browser=chrome --profile=%USERPROFILE%\.cache\playwright-chrome-profile` (or omit `--browser=chrome`).
- **Headless CLI PDF**: `chrome.exe --headless=new --user-data-dir="%USERPROFILE%\.cache\playwright-chrome-profile" --print-to-pdf=out.pdf <url>`.
- **Parallel runs**: pre-seed `Local State` into each isolated temporary `--user-data-dir` before launch (included in the Python helper).

### 3. Verify Zero `4625` Failures (No Admin Required!)
Wrap any command with `verify-no-4625.ps1` to confirm `BadPasswordAttempts` delta is `0`:

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"
```

---

## Repository Layout

```text
win-chrome-lockout-triage/
├── SKILL.md                           # Agent Skill runbook (standard frontmatter + progressive disclosure)
├── README.md                          # English documentation (default)
├── README.zh-CN.md                    # Simplified Chinese documentation
├── scripts/
│   ├── diagnose-lockout.ps1           # Read-only lockout & Hello/Winlogon/Chrome triage
│   ├── check-security-4625.ps1        # Read-only Admin Security.evtx 4740/4625 query
│   ├── init-chrome-profile.ps1        # Pre-seed reusable Chrome profile Local State
│   └── verify-no-4625.ps1             # Non-admin BadPasswordAttempts delta verifier
├── examples/
│   ├── safe_playwright.py             # Drop-in Python safe launcher (bundled + persistent + parallel)
│   └── safe_playwright.mjs            # Drop-in Node.js safe launcher
└── references/
    ├── root-cause.md                  # Deep technical breakdown & SAM counter mechanics
    └── agent-rules-template.md        # Always-on rule templates for major AI coding agents
```

## License

[MIT](./LICENSE)
