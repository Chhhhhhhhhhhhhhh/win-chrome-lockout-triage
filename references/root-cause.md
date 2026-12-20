# Chromium automation and Windows local account lockout

## 1. Error Codes Reference

| Code | Symbolic Name | Where It Appears | Meaning |
| :--- | :--- | :--- | :--- |
| `0xC0000234` | `STATUS_ACCOUNT_LOCKED_OUT` | Lock screen PIN error, `HelloForBusiness/Operational` Event `7001` | Underlying Windows account is locked out |
| `1909` | `ERROR_ACCOUNT_LOCKED_OUT` | `Winlogon/Operational` Event `2` | Win32 equivalent of `0xC0000234` |
| `0xC000006D` | `STATUS_LOGON_FAILURE` | Security Event `4625` (`Status`), `HelloForBusiness` Event `7001` | General authentication failure |
| `0xC000006A` | `STATUS_WRONG_PASSWORD` | Security Event `4625` (`SubStatus`) | Wrong password. Event data does not reveal the attempted value |
| `1326` | `ERROR_LOGON_FAILURE` | `Winlogon/Operational` Event `2` | Logon failed. Check the account state separately |
| `4625` | An account failed to log on | `Security` Event Log | Individual failed auth attempt (`LogonType = 2` = Interactive) |
| `4740` | A user account was locked out | `Security` Event Log | Account hit the SAM lockout threshold |

## 2. What Chromium checks

The Windows implementation of `CheckBlankPasswordWithPrefs` is the same in
[151.0.7922.34](https://github.com/chromium/chromium/blob/151.0.7922.34/chrome/browser/password_manager/password_manager_util_win.cc#L181-L301)
and [159.0.8154.108](https://github.com/chromium/chromium/blob/159.0.8154.108/chrome/browser/password_manager/password_manager_util_win.cc#L181-L301).
The presence of this code in a build does not establish that every startup calls it.

1. For the relevant local-account path, Chromium reads `password_manager.os_password_blank` and
   `password_manager.os_password_last_changed` from the browser's local preferences. A directory
   without `Local State` lacks that stored result.
2. Chromium estimates when the password changed by subtracting the age returned by
   `NetUserGetInfo` from the current time. If the lookup fails, this function assumes the
   password is nonblank and returns without probing.
3. A positive cached timestamp at least as recent as the estimated password change suppresses
   the check. Otherwise this code may call `LogonUser` with an empty password for the current
   local user. With a nonempty password, a rejection may contribute to the lockout counter.
4. The implementation adds one second to the estimated change time when updating preferences
   to allow for rounding. This check contains **no seven-day expiration rule**.

Use a dedicated automation directory only for a local account known to have a password.
The initializer writes the timestamp as a decimal **string** of microseconds since 1601 UTC.
The historical `is_biometric_avaliable` spelling comes from Chromium's
[preference names](https://github.com/chromium/chromium/blob/159.0.8154.108/components/password_manager/core/common/password_manager_pref_names.h#L138-L150).
The two biometric entries in the seed do not participate in the timestamp comparison.
Never put actual passwords in a profile or a diagnostic report.

### Why a new tab can reach this code

[Chromium #541310282](https://issues.chromium.org/issues/541310282#comment3) and
[Chromium #562403601](https://issues.chromium.org/issues/562403601#comment4) describe a startup
path on non-domain Windows machines. Constructing the Autofill client for a tab can query
device re-authentication support. If biometric availability has not been established, the check
can fall through to screen-lock authentication and the password check above.

In [Chrome 159.0.8154.108](https://github.com/chromium/chromium/blob/159.0.8154.108/chrome/browser/ui/autofill/chrome_autofill_client.cc#L1483-L1494)
either `AutofillAiWalletPrivatePasses` or `AutofillAmbientAutofill` can open this path when
the entity manager requests a refresh. Disable both for ordinary automation. The change affects
these Autofill features for that process and does not change the Windows account policy.

[151.0.7922.34](https://github.com/chromium/chromium/blob/151.0.7922.34/chrome/browser/ui/autofill/chrome_autofill_client.cc#L1290-L1300)
has a different condition. Its [Wallet feature defaults to disabled](https://github.com/chromium/chromium/blob/151.0.7922.34/components/autofill/core/common/autofill_features.cc#L345-L347).
The `4625` reported for that binary identifies the process but cannot prove it followed this path.
Do not extrapolate the 159 mitigation result to every build or headless mode.

### Upstream status as of 2026-12-20

- [Chromium's media test report](https://issues.chromium.org/issues/541310282#comment16) recorded
  no matching failures in 12 consecutive launches with the pair of switches. The
  [merged change](https://github.com/chromium/chromium/commit/6ee1626275778a5ce47b4d4dea84f90a680848e4)
  only changes the test harness. The [browser fix candidate](https://chromium-review.googlesource.com/c/chromium/src/+/8656602)
  was NEW and marked work in progress.
- [Playwright #43036](https://github.com/microsoft/playwright/issues/43036) was closed while
  [waiting for Chromium](https://github.com/microsoft/playwright/issues/43036#issuecomment-6070267048).
  The [bot's Windows runs](https://github.com/microsoft/playwright/issues/43036#issuecomment-6063904307)
  showed that a reused profile still recorded one failure on first use.
- A [community trial on Chrome 159.0.8154.58](https://github.com/microsoft/playwright/issues/43036#issuecomment-7779970225)
  compared two separate unseeded profiles in Windows Sandbox. The original switches produced
  one event, the combined switch none. This was a single comparison on one machine.
- [WebView2 #5722](https://github.com/MicrosoftEdge/WebView2Feedback/issues/5722) is related.
  Check fixes for that runtime separately from standalone Chrome and Edge.

## 3. What selected the browser

The [CLI 0.1.17 manifest](https://github.com/microsoft/playwright-cli/blob/v0.1.17/package.json)
pins `playwright-core@1.62.0-alpha-1783623505000`. For that revision:

- The [CLI resolver](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/tools/mcp/config.ts#L145-L269)
  merges global and project configuration, environment and CLI overrides. With no browser or
  channel override it selects `chrome`. Specifying `--profile` only changes storage.
- `--browser=chromium` maps to `chrome-for-testing`, an
  [alias](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/server/registry/index.ts#L597)
  for the [full Chromium executable](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/server/chromium/chromium.ts#L417-L425).
  The [pinned revision](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/browsers.json#L3-L16)
  is `1232`. Another Playwright installation can use `1234` in the same browser cache.
- With no channel override, the headless Playwright library can choose the separate
  [Chromium headless shell](https://playwright.dev/docs/browsers#chromium-headless-shell).
  Directly launching full `chrome.exe --headless=new` does not test that executable.

Record the exact executable, mode, effective directory and installed package for each result.
Do not infer safety from the brand, major version, presence in `ms-playwright` or a successful page load.

## 4. Reading the incident

In [issue #1](https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage/issues/1) the first two
failures were **7 min 27 s** apart. The next gap was 16 min 4 s. The reported log contains three
failures and no `4740`. Do not infer that the counter reset between all three launches.

The report associates the second failure with Chrome 159 using a previously prepared directory.
The reported `Local State` modification time precedes the failure by 20 seconds. Neither that time
nor the file contents seen later identify the exact profile read by the failing PID. Check the
following before refreshing:

- Match the job, target user, PID, executable and event time. Retain the exact expanded
  `--user-data-dir` argument. PowerShell uses `$env:USERPROFILE` and cmd.exe uses `%USERPROFILE%`.
- While the directory is offline, inspect the cache **types** and compare the timestamp with
  the estimated password-change time using `diagnose-lockout.ps1 -ProfileDir`. A later snapshot
  cannot reconstruct what was read by a past process.
- If the evidence remains ambiguous, mark the cause unresolved. Avoid repeated cold starts
  on the affected account. Redact user identifiers and never publish `Local State`.

## 5. What the Windows evidence can establish

Use `net accounts` for the machine's effective threshold, reset interval and lockout duration.
The reported machine used 10 attempts and ten minutes for each interval. A lockout may first
become apparent when unlocking an existing desktop session.

- Microsoft documents [4625](https://learn.microsoft.com/en-us/windows/security/threat-protection/auditing/event-4625)
  as a failed logon. Type 2, substatus `0xc000006a` and a matching caller support the hypothesis.
  A PID, process path and time help distinguish a browser job from other password failures.
- [4740](https://learn.microsoft.com/en-us/windows/security/threat-protection/auditing/event-4740)
  records an account lockout. Correlate it with the same target account. Check log coverage,
  retention and auditing if events are absent.
- A sampled `BadPasswordAttempts` change cannot identify the caller. Equal samples can miss
  an intermediate failure or a later asynchronous event. A failed or missing browser command
  provides no launch evidence.
- Hello status `0xC0000234` or Winlogon result `1909` points to an account lockout.
  Check the cause before considering unrelated PIN or TPM repairs. Leave `Ngc` and security
  policies intact.
