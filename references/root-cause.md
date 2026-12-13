# Technical Root Cause: Chromium 153+ Blank-Password Probe & Windows 11 Lockout

## 1. Error Codes Reference

| Code | Symbolic Name | Where It Appears | Meaning |
| :--- | :--- | :--- | :--- |
| `0xC0000234` | `STATUS_ACCOUNT_LOCKED_OUT` | Lock screen PIN error, `HelloForBusiness/Operational` Event `7001` | Underlying Windows account is locked out |
| `1909` | `ERROR_ACCOUNT_LOCKED_OUT` | `Winlogon/Operational` Event `2` | Win32 equivalent of `0xC0000234` |
| `0xC000006D` | `STATUS_LOGON_FAILURE` | Security Event `4625` (`Status`), `HelloForBusiness` Event `7001` | General authentication failure |
| `0xC000006A` | `STATUS_WRONG_PASSWORD` | Security Event `4625` (`SubStatus`) | Username is valid, password is wrong (blank string `""` in this bug) |
| `1326` | `ERROR_LOGON_FAILURE` | `Winlogon/Operational` Event `2` | Wrong PIN/password (account is **not** locked) |
| `4625` | An account failed to log on | `Security` Event Log | Individual failed auth attempt (`LogonType = 2` = Interactive) |
| `4740` | A user account was locked out | `Security` Event Log | Account hit the SAM lockout threshold |

## 2. Mechanism Inside Chromium (`password_manager_util_win.cc`)

In Chromium 153+ on Windows, `CheckBlankPasswordWithPrefs` in
`chrome/browser/password_manager/password_manager_util_win.cc` checks whether the current local
Windows user account has an empty password so the browser knows whether OS authentication prompts
can protect stored credentials:

```cpp
LogonUser(username, L".", L"", LOGON32_LOGON_INTERACTIVE, ...);
```

1. If the local Windows user has a password set, Windows rejects the empty-string password and logs
   **Security Event `4625`** (`LogonType = 2`, `Status = 0xc000006d`, `SubStatus = 0xc000006a`,
   `ProcessName = C:\Program Files\Google\Chrome\Application\chrome.exe`).
2. Windows SAM increments `BadPasswordAttempts` by `+1`.
3. Under normal interactive browsing, Chromium writes the outcome to `<user-data-dir>\Local State`:
   ```json
   {
     "password_manager": {
       "had_biometrics_available": true,
       "is_biometric_avaliable": true,
       "os_password_blank": false,
       "os_password_last_changed": "13400000000000000"
     }
   }
   ```
   (Note the historical Chromium typo `is_biometric_avaliable`.)
   Subsequent launches read this cache and skip `LogonUser` unless the Windows password change time
   exceeds `os_password_last_changed`.

## 3. Why Browser Automation Triggers Account Lockout

- Browser automation frameworks and CLI flags routinely spin up **fresh, empty temporary
  `--user-data-dir` profiles** on every launch:
  - Playwright: `chromium.launch(channel="chrome")` → `%TEMP%\playwright_chromiumdev_profile-XXXXXX`
  - `playwright-cli`: `playwright-cli open --browser=chrome` (without `--profile=...`)
  - Headless Chrome CLI: `chrome.exe --headless=new --user-data-dir="<new-empty-dir>" --print-to-pdf=...`
  - Puppeteer / Selenium: launching system `chrome.exe` with ephemeral temp user-data directories
- Because every fresh directory lacks `Local State`, every cold start emits another `4625`.

## 4. Windows 11 Default SAM Lockout Policy (`10 / 10 / 10`)

Starting with Windows 11 22H2, local accounts ship with a built-in anti-brute-force lockout policy
visible via `net accounts`:

- **Lockout threshold**: `10` bad attempts
- **Lockout observation window**: `10` minutes (`600` seconds)
- **Lockout duration**: `10` minutes (`600` seconds)

Two subtle behaviors explain why users get blindsided:
1. **Inactivity reset timer**: `BadPasswordAttempts` resets to `0` only after 10 minutes with **no**
   new failed logon. Launches spread across >10 total minutes (e.g., 10 launches over 12 minutes,
   each 1–3 minutes apart) still accumulate to 10 and trigger Event `4740`.
2. **Silent while signed in & persistent across reboot**: Reaching Event `4740` does **not** kick
   you out of an active desktop session. You only notice when you lock the screen and try to unlock
   with PIN (`0xC0000234`). Rebooting does **not** clear SAM's lockout timestamp — you must wait
   out the remaining lockout duration (10 minutes from Event `4740`).

## 5. Fast Distinction: Account Lockout vs. Broken PIN/TPM

Check `Microsoft-Windows-HelloForBusiness/Operational` Event `7001`:
- **`Authentication Error Status: 0xC0000234` + `Software Lockout Counter: 0`** → PIN container and
  TPM are healthy; the Windows account itself is locked. Wait out the lockout duration and fix the
  source of `4625` events. **Do not delete `Ngc`.**
- **`Software Lockout Counter > 0`** or TPM initialization errors (`5000` / `8002` failures) → Actual
  Windows Hello / TPM issue unrelated to this bug.
