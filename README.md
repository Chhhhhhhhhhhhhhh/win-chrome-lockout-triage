# Win Chrome Lockout Triage (`0xC0000234` / Event `4625` / `4740`)

**English** | [简体中文](./README.zh-CN.md)

Use this **Agent Skill and PowerShell toolkit** to investigate Windows 11 account lockouts during Playwright, `playwright-cli`, Puppeteer, Selenium or headless PDF jobs.

**If a job is producing failed logons, stop retries and parallel jobs.** Use the read-only checks below before another launch. Leave Windows Hello, `Ngc`, the registry and the account lockout policy alone.

## Recommended Windows workaround

For automation that does not test these Autofill features, disable both **in the automation process only**. Add the following to a direct Chrome command using a prepared profile. If the command already has `--disable-features`, merge the two names into that switch.

```text
--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill
```

Playwright already supplies a feature list. Its [Python](./examples/safe_playwright.py) and [Node](./examples/safe_playwright.mjs) examples here retain the installed defaults and your custom flags. [CLI 0.1.17 has a separate preset](./examples/playwright-cli-0.1.17.json). Reuse one session and keep the dedicated profile as a second precaution. For tests that depend on Wallet private passes or Ambient Autofill, use an isolated Windows test account or VM with the intended browser settings.

### Upstream evidence · checked 2026-12-20

| Source | Findings |
| --- | --- |
| [Chromium #541310282](https://issues.chromium.org/issues/541310282) · [comment 16](https://issues.chromium.org/issues/541310282#comment16) | An engineer reported zero matching `4625` events across 12 launches with both features disabled. Chromium [merged this workaround](https://github.com/chromium/chromium/commit/6ee1626275778a5ce47b4d4dea84f90a680848e4) into its media performance tests. |
| [Chromium #562403601](https://issues.chromium.org/issues/562403601#comment4) | The investigation connects tab initialization to a device authentication check that can attempt an empty Windows password. |
| [Playwright #43036](https://github.com/microsoft/playwright/issues/43036) | The [project bot reproduced it](https://github.com/microsoft/playwright/issues/43036#issuecomment-6063904307) with Chromium 153 and 156. The [maintainer closed the report pending Chromium](https://github.com/microsoft/playwright/issues/43036#issuecomment-6070267048). A [community comparison on Chrome 159](https://github.com/microsoft/playwright/issues/43036#issuecomment-7779970225) saw one failure with the original flags and none with the combined workaround, one run each. |

The [browser fix candidate, CL 8656602](https://chromium-review.googlesource.com/c/chromium/src/+/8656602), was still marked NEW / WIP at review time. Treat the switches as a temporary workaround for a known startup path. [Evidence and limits](./references/root-cause.md) include why a report on Chromium 151 needs separate verification.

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
Review this Windows workspace using https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage. Check launchers, CLI versions, executable paths, automation profiles and retry loops without starting browsers. Prefer a single verified session. Check the two Autofill exclusions, implicit system Chrome, unprepared profiles and automatic fallback. Use references/agent-rules-template.md for agent instructions. Do not change Windows security settings. Explain what still requires a controlled test.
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

### Option 3: Add an agent rule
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

## Apply the workaround

### Python and Node Playwright

Keep [chromium-features.cjs](./examples/chromium-features.cjs) next to either example. On Windows the helper reads the installed driver's arguments offline, excludes exactly the original feature switch through [`ignoreDefaultArgs`](https://playwright.dev/docs/api/class-browsertype#browser-type-launch-persistent-context-option-ignore-default-args), and adds one merged list. This avoids [duplicate switches overwriting defaults](https://github.com/chromium/chromium/blob/159.0.8154.108/base/command_line.h#L5-L10). Python uses its bundled Node runtime. The helper relies on Playwright internals tested with 1.62.0. If inspection fails or the requested features conflict, it stops before launching.

For a password-protected local account, the examples prepare a temporary directory per bundled job unless you supply a dedicated persistent directory. Use that page across steps. Serial system Chrome requires explicit opt-in and defaults to `%USERPROFILE%\.cache\playwright-chrome-profile`. Keep browser builds and parallel workers in separate directories. Stop on launch errors.

### CLI 0.1.17

This CLI has its [own selection logic](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/tools/mcp/config.ts#L209-L269). The [preset](./examples/playwright-cli-0.1.17.json) matches this CLI's pinned defaults. Use an offline, dedicated automation directory for a password-protected local account. Run from the repository root. This prepares the directory and checks the configuration **without opening a browser**.

```powershell
$automationDir = Join-Path $env:USERPROFILE '.cache\pw-cft-1232'
$cfg = (Resolve-Path ./examples/playwright-cli-0.1.17.json).Path
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1 -ProfileDir "$automationDir"
if ($LASTEXITCODE) { throw "Profile preparation failed" }
node ./scripts/check-playwright-cli.cjs --browser=chromium "--config=$cfg" "--profile=$automationDir"
if ($LASTEXITCODE) { throw "Stop and review the preflight output" }
```

- The preflight uses the global npm package under `%APPDATA%\npm\node_modules\@playwright\cli`. For another trusted location use `--cli-dir` with the actual package directory. Check from the intended project with the same flags, environment and absolute paths. A successful check confirms the selected files and merged options only.
- If the [pinned build](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/browsers.json#L3-L16) is missing, install the matching build with the same CLI (`playwright-cli install-browser chrome-for-testing`) or use a supported toolchain and recheck its defaults. Do not silently switch to system Chrome. This preset and checker target 0.1.17. Reassess them after upgrades.
- For a controlled live test, use `playwright-cli -s=qa open about:blank --browser=chromium "--config=$cfg" "--profile=$automationDir"` only after a successful preflight and the safety checks below. Reuse `-s=qa`, then close with `playwright-cli -s=qa close`.

### Direct Chrome, Puppeteer and Selenium

Merge both names into the automation process's single `--disable-features` list. For system Chrome, close the dedicated profile before running `scripts/init-chrome-profile.ps1` and use `"--user-data-dir=$env:USERPROFILE\.cache\playwright-chrome-profile"` in PowerShell. Never modify personal browser data or disable Windows protections.

If failures recur, preserve evidence before changing a directory. Check the expanded path, JSON field types and Windows password-change time. **Older versions of `init-chrome-profile.ps1 -Force` overwrite the entire file.** The revised script merges the four cache fields. Use it only for deliberate offline refreshes, such as after a password change. Never refresh by age alone.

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
