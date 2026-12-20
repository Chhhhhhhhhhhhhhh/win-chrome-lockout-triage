---
name: win-chrome-lockout-triage
description: >-
  Diagnose Windows PIN status 0xC0000234, local account lockouts and Security events
  4625 (0xc000006a) or 4740 during Chromium automation. Use for read-only incident
  triage or prevention before Playwright, playwright-cli, Puppeteer, Selenium or
  headless Chrome PDF jobs on Windows. Includes bundled Chromium and system Chrome.
---

# Windows Chrome automation lockout triage

Stop repeated launches if failed logons appear. Leave Windows account policy, Windows Hello,
`Ngc` and the registry intact. Avoid reproducing a failure on an active user account.
Run toolkit scripts from this skill's directory unless otherwise indicated.

## Choose the workflow

- **Incident** — For a PIN error, a lockout or a suspected failed logon, check the current state and historical events first. Identify the caller before attributing a failure to Chromium.
- **Prevention** — Review policy, the actual launch configuration and existing evidence. Skip incident reconstruction if there is no incident. Use read-only checks before considering a live test.

## 1. Check the current state without a browser launch

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

- Read the effective threshold, observation window and lockout duration from `net accounts`. Inspect `IsAccountLocked` and `BadPasswordAttempts`. A clean snapshot cannot rule out earlier failures.
- `0xC0000234` in Hello event 7001 or Winlogon result 1909 points to an account lockout. A software counter of zero does not verify TPM health. Result 1326 alone cannot establish when a lockout cleared.
- Record browser and CLI versions, full path, launch mode, user-data directory and worker count. Use `-ProfileDir` to check the intended directory. A cache format check cannot establish which directory Chrome actually read.

## 2. Correlate incident evidence

In an elevated PowerShell, query the affected local user. Substitute the target name if the elevated account differs. If access is unavailable, supply this read-only command and label the evidence gap.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4 -UserName "$env:USERNAME"
```

Compare time, account, process path and PID with launch records. `4625` with logon type 2 and substatus `0xc000006a` is consistent with a rejected password. Distinguish system `chrome.exe`, bundled `chrome.exe` and `chrome-headless-shell.exe`. Check for `4740` on the same account and other sources of failures such as services, remote logons or scheduled tasks. Redact personal paths and identifiers before sharing. See [technical references](./references/root-cause.md).

## 3. Apply the Windows Autofill workaround and review launch choices

For a new Windows desktop Chromium process used for QA, screenshots or PDF export, merge
`AutofillAiWalletPrivatePasses` and `AutofillAmbientAutofill` into a **single**
`--disable-features` list. With no existing list, the argument is
`--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill`.
Preserve other defaults and user flags. Avoid duplicate switches and `ignoreDefaultArgs: true`.
Keep [chromium-features.cjs](./examples/chromium-features.cjs) next to the Python and Node examples.
If the job needs those features enabled, use a disposable test environment.

This follows [Chromium #541310282](https://issues.chromium.org/issues/541310282#comment16),
[the media test change](https://github.com/chromium/chromium/commit/6ee1626275778a5ce47b4d4dea84f90a680848e4)
and [Playwright #43036](https://github.com/microsoft/playwright/issues/43036#issuecomment-7779970225).
Treat it as a temporary mitigation. The closed Playwright report does not establish that an
upstream browser fix shipped. Retain profile precautions and session reuse.

1. Reuse one verified session across the job. Inspect retries and parallel processes. Avoid unprepared, empty user-data directories for any Chromium build. A failure was reported with bundled full Chromium 151. The separate headless shell needs its own evidence.
2. In Python and Node Playwright, prefer a verified bundled build. Stop on a launch error. See [Python](./examples/safe_playwright.py) and [Node](./examples/safe_playwright.mjs) for prepared temporary and persistent contexts.
3. With `@playwright/cli` 0.1.17, omitting `--browser` defaults to system Chrome unless configuration overrides it. A profile alone leaves this choice unchanged. `--browser=chromium` maps to `chrome-for-testing`, revision 1232 for this package. Inspect the same CLI installation, project directory and flags with [check-playwright-cli.cjs](./scripts/check-playwright-cli.cjs). Stop on missing builds or unresolved settings. Other versions require their own checks.
4. For a password-protected local account, prepare only a dedicated automation directory after closing the browser. Keep different builds and workers separate. Use `launch_persistent_context` / `launchPersistentContext`, `--profile` or `--user-data-dir` with the same absolute path. Never edit a personal profile.

```powershell
# After checking the target directory, prepare only the one needed for this CLI.
$automationDir = Join-Path $env:USERPROFILE '.cache\pw-cft-1232'
$cfg = (Resolve-Path ./examples/playwright-cli-0.1.17.json).Path
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1 -ProfileDir "$automationDir"
if ($LASTEXITCODE) { throw "Profile preparation failed" }
node ./scripts/check-playwright-cli.cjs --browser=chromium "--config=$cfg" "--profile=$automationDir"
if ($LASTEXITCODE) { throw "Review preflight before launching" }
```

The final command inspects configuration without launching anything. For a different project's
CLI, run it there with the absolute path to the script and use `--cli-dir` for a non-default package location.
Use the same `--browser`, `--config` and `--profile` for the actual job. If system Chrome is
specifically required, use its own `%USERPROFILE%\.cache\playwright-chrome-profile` directory.
If a prepared directory was implicated, preserve evidence before changing it. Check actual path expansion,
timestamp type and Windows password changes. Cache age alone does not justify a refresh. Older
`-Force` implementations replace the entire file. See [agent rules](./references/agent-rules-template.md).

## 4. Verify with minimal risk

Prefer existing evidence or a disposable test environment. If a live test is appropriate, use a
single trusted job which closes the browser, with a clean baseline and no other concurrent launches.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"
```

A command failure, nonzero initial count, lockout or increase means stop. Do not retry to collect more
failures. Report `Delta=0` only as an unchanged sample. Check Security events for the exact window
and target process before recommending repeated launches. Report unverified combinations explicitly.
