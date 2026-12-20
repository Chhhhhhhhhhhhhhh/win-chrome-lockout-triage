# Win Chrome Lockout Triage (`0xC0000234` / Event `4625` / `4740`)

**English** | [简体中文](./README.zh-CN.md)

Use this **Agent Skill and PowerShell toolkit** to investigate Windows 11 account lockouts during Playwright, `playwright-cli`, Puppeteer, Selenium or headless PDF jobs.

**If a job is producing failed logons, stop retries and parallel jobs.** Use the read-only checks below before another launch. Leave Windows Hello, `Ngc`, the registry and the account lockout policy alone.

## What changed after [issue #1](https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage/issues/1)

| Windows setup | Evidence and limits |
| --- | --- |
| `@playwright/cli` 0.1.17, no browser overrides | Defaults to system Chrome. Specifying only `--profile` changes the directory, leaving that choice in place. |
| Same CLI, `--browser=chromium` | Selects `chrome-for-testing`. This CLI expects revision `1232`. A different installation's `chromium-1234` cannot satisfy that lookup. |
| Full `chromium-1234`, 151.0.7922.34 | The report links an interactive `4625` to the bundled `chrome.exe` running directly with `--headless=new` and an empty directory. No minimum affected version is established. |
| Separate `chromium_headless_shell` | Untested in the report. Check it separately from full Chrome in headless mode. |
| System Chrome 159.0.8154.108 | The report includes a failure during a job using a week-old profile. The reason is unresolved. The [cache check](./references/root-cause.md) compares Windows password-change time with the stored timestamp. There is no seven-day timer in that check. |

`0xC0000234` means the account is locked. A Chrome process can check for a blank local password when its cache is missing or stale. A rejected check can contribute to the account's lockout threshold. Event `4625` records a failed logon, and `4740` records a lockout. The report contains **three failures and no recorded lockout**.

## Prompts for coding agents

### After a PIN error or suspected lockout
```text
I saw PIN status 0xC0000234 on Windows 11. Follow https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage using read-only checks first. Inspect net accounts, local SAM state, Hello and Winlogon, and the actual automation executable and profile. Correlate 4625/4740 by account, time, process path and PID. If Security is inaccessible, provide the read-only admin command. Separate observed facts from possible causes. Do not launch test browsers, reset Hello, delete Ngc or change Windows security settings.
```

### Before running automation
```text
Review this Windows workspace using https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage. Check launchers, CLI versions, executable paths, automation profiles and retry loops without starting browsers. Prefer a single verified session. Flag implicit system Chrome, unprepared profiles and automatic fallback. Use references/agent-rules-template.md for agent instructions. Do not change Windows security settings. Explain what still requires a controlled test.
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

## Read-only diagnosis

Run from the repository root. Use `-ProfileDir` to inspect a different automation user-data directory. The script reports the cache format and an approximate password-change comparison without printing the file.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

If you have access to the Security log, run the following in an elevated PowerShell. Specify the affected local account if it differs from the administrator.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4 -UserName "$env:USERNAME"
```

Compare the target account, time, full executable path and PID with the job. `LogonType=2` and `SubStatus=0xc000006a` indicate an interactive wrong-password failure. The event does not show the password supplied or the profile path. Check other callers and any `4740` for the same user. See [technical details and primary sources](./references/root-cause.md).

## Reduce launch risk

### Check the launcher before opening a page

- **Python / Node Playwright** selects a bundled build by default. Headless shell, headed Chromium and full Chrome with `--headless=new` are different launch modes. Verify the exact build, flags and directory. Stop on a missing binary.
- **`@playwright/cli` 0.1.17** has a [different default](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/tools/mcp/config.ts#L209-L269). The optional Node check below resolves the installed CLI's configuration without launching a browser. Run it from the intended project directory. Point to the script by absolute path if needed.

```powershell
node ./scripts/check-playwright-cli.cjs
node ./scripts/check-playwright-cli.cjs --browser=chromium "--profile=$env:USERPROFILE\.cache\pw-cft-1232"
```

The first command normally stops on `channel=chrome`. The second checks the [pinned build](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/browsers.json#L3-L16) and a separate directory. If missing, install the matching build with that CLI (`playwright-cli install-browser chrome-for-testing`) or inspect a compatible absolute `browser.launchOptions.executablePath` with `browser.browserName` set to `chromium` in `--config=...`. Never silently retry with system Chrome.

The check uses the npm global package under `%APPDATA%\npm\node_modules\@playwright\cli` by default. For another trusted installation pass `--cli-dir` pointing to its `@playwright/cli` package directory. It accepts `--browser`, `--profile`, `--config` and `--headed`. It uses version-specific internals and rejects unsupported versions. Exit 0 only confirms basic configuration and file checks. It cannot certify a binary, enforce later CLI calls or rule out `4625`.

### Prepare a dedicated profile and reuse one session

For a **password-protected local account**, close all processes using the chosen automation directory first. Keep system Chrome and bundled builds in separate directories. Never point these tools at personal browser data.

```powershell
# Dedicated directory for the CLI example
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1 -ProfileDir "$env:USERPROFILE\.cache\pw-cft-1232"
# Default dedicated directory if system Chrome is required
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1
```

- [Python](./examples/safe_playwright.py) and [Node](./examples/safe_playwright.mjs) prepare an isolated directory for bundled launches by default. Pass a dedicated directory for persistence. System Chrome requires explicit opt-in and defaults to `%USERPROFILE%\.cache\playwright-chrome-profile`. Use separate prepared directories for parallel workers.
- For the CLI, use the same verified configuration and `--profile`. For direct Chrome PDF export, pass `"--user-data-dir=$env:USERPROFILE\.cache\playwright-chrome-profile"` in PowerShell. `%USERPROFILE%` expands in `cmd.exe`.
- This mitigation is best effort. Check the actual path, JSON types and password-change time if failures recur. Use `-Force` only for a deliberate refresh of an offline automation profile, for example after a password change. **Older versions of the script overwrite the entire file with `-Force`.** The revised script merges the cache fields. Keep backups private.

### Verify a single job

Prefer existing session evidence or a disposable test environment. Every live launch can cost a failed attempt. If the account is locked, failures are ongoing or the baseline is nonzero, stop and investigate. Only run a trusted, short-lived job that closes the browser before exiting.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"
```

The wrapper samples local `BadPasswordAttempts`. Exit 0 means the command completed with no observed increase. Exit 1 means execution or sampling failed. Exit 2 means the baseline or account state was unsafe. A zero delta cannot exclude a `4625`. Check the Security log before enabling repeated jobs. If a matching failure appears, stop.

## Offline regression tests

On Windows with Python Playwright installed and Node.js 20+, run the following from the repository root. No browser downloads or launches are needed. The CLI test uses the global 0.1.17 package or `TEST_CLI_DIR` and skips if unavailable. The SAM checks use read-only local queries and expect an unlocked account with a zero baseline.

```powershell
python -m unittest discover -s tests -v
node --test tests/cli.test.mjs tests/launcher.test.mjs
```

## License

[MIT](./LICENSE)
