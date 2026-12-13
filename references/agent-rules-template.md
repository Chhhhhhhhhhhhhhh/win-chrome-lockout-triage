# Global Agent Rule Templates (Windows Chrome / Playwright Lockout Prevention)

Drop the rule snippet below into each AI coding agent you use on Windows so no future automated
session accidentally triggers Event `4625` / `4740` (`0xC0000234`).

## Target Paths by Agent

| Agent | Global Rule Path (Windows) | Frontmatter Required? |
| :--- | :--- | :--- |
| **Antigravity** | `%USERPROFILE%\.gemini\config\rules\windows-playwright-chrome-lockout.md` | Yes: `trigger: always_on` + `description` |
| **Codex** | `%USERPROFILE%\.codex\AGENTS.md` | No (plain Markdown) |
| **Claude Code** | `%USERPROFILE%\.claude\CLAUDE.md` | No (plain Markdown) |
| **WorkBuddy / CodeBuddy** | `%USERPROFILE%\.workbuddy\rules\windows-playwright-chrome-lockout.md` | Yes: `alwaysApply: true` + `description` |
| **Cursor** | Cursor Settings → Rules (User Rules) | N/A |
| **Cline** | `%USERPROFILE%\Documents\Cline\Rules\windows-playwright-chrome-lockout.md` | No |
| **Trae / Trae CN** | `%USERPROFILE%\.trae-cn\user_rules\windows-playwright-chrome-lockout.md` | No |
| **Qoder / Qoder CN** | `%USERPROFILE%\.qoder\rules\windows-playwright-chrome-lockout.md` (or `.qoder-cn`) | Yes: `trigger: always_on` / `alwaysApply: true` |
| **OpenCode** | `%USERPROFILE%\.config\opencode\AGENTS.md` | No |
| **GitHub Copilot CLI** | `%USERPROFILE%\.copilot\copilot-instructions.md` | No |

---

## English Rule Template

```markdown
---
trigger: always_on
alwaysApply: true
description: "Prevent Windows local account lockout (Event 4625/4740, PIN 0xC0000234) when launching Chrome via Playwright, playwright-cli, headless chrome.exe, Puppeteer, or Selenium on Windows."
---

# Windows Chrome / Playwright Lockout Prevention Rule

Windows 11 enforces a default local account lockout policy (10 failed logons -> 10-minute lockout).
System Google Chrome 153+ calls `LogonUser(user, ".", "", LOGON32_LOGON_INTERACTIVE)` on every
cold start with a fresh empty `--user-data-dir`, producing Security Event 4625 (`0xc000006a`).
Ten cold starts lock the Windows account and break PIN unlock (`0xC0000234`).

When running any browser automation, screenshots, or HTML-to-PDF export on Windows (Playwright,
`playwright-cli`, `chrome.exe --headless --print-to-pdf`, Puppeteer, Selenium), ALWAYS follow:

1. **Default to Playwright's bundled Chromium** — do NOT pass `channel="chrome"`, `channel: 'chrome'`,
   or `playwright-cli --browser=chrome` unless proprietary Chrome codecs/DRM are strictly required.
2. **Never cold-start system `chrome.exe` with a fresh empty `--user-data-dir`**:
   - Sequential jobs: reuse the pre-seeded profile `%USERPROFILE%\.cache\playwright-chrome-profile`
     via `launch_persistent_context` / `launchPersistentContext`, `playwright-cli --profile=...`,
     or `chrome.exe --user-data-dir="%USERPROFILE%\.cache\playwright-chrome-profile"`.
   - Parallel jobs: before launching each isolated temp directory, pre-write `Local State` with
     `password_manager.os_password_blank = false`, `had_biometrics_available = true`,
     `is_biometric_avaliable = true`, and current Chromium microsecond timestamp
     `os_password_last_changed` (`(Date.now() * 1000 + 11644473600000000).toString()`).
3. **Reuse one browser session** across multi-step QA/screenshot/PDF tasks instead of burst
   cold-launching multiple system Chrome instances.
```

*(Omit the YAML frontmatter block for plain-Markdown global instruction files like `AGENTS.md` and `CLAUDE.md`.)*
