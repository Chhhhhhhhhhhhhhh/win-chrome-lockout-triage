# Global Agent Rule Templates (Windows Chrome / Playwright Lockout Prevention)

Use this rule to reduce the risk of repeated failed logons during browser automation. Match the
paths and launch choices to the actual installation.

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

On Windows, repeated Chromium launches can cause failed local logons (4625) and account
lockout (4740, PIN status 0xC0000234). Keep the account policy and Windows Hello intact.

1. Reuse one verified session for screenshots, QA and PDF exports. Check the actual executable,
   version, headless mode and user-data directory. Bundled full Chromium 151 has a reported
   failure with an empty profile. Verify the separate headless shell independently.
2. Prefer a verified bundled build in the Playwright API. Stop on errors, including missing
   binaries. With `@playwright/cli` 0.1.17 the default is system Chrome unless overridden.
   `--profile` alone does not select a browser. `--browser=chromium` selects `chrome-for-testing`
   and requires the CLI's matching build. Check the effective configuration before launch.
3. For a local account with a password, prepare a dedicated automation profile while closed.
   Avoid empty profiles for all Chromium builds. Keep system Chrome separate from other builds.
   Use `launch_persistent_context` / `launchPersistentContext`, `--profile` or `--user-data-dir`
   with the exact prepared path. The system Chrome default is
   `%USERPROFILE%\.cache\playwright-chrome-profile`. In PowerShell use `$env:USERPROFILE`.
   For parallel jobs prepare each isolated directory before launch with `init-chrome-profile.ps1`.
4. Treat the cache as a mitigation. Do not refresh by age alone. Stop if failed logons appear,
   if the account is locked or if a launch is unverified. Inspect existing evidence first.
   A zero SAM delta cannot exclude 4625. Correlate Security events by time, account and process.
```

Omit YAML frontmatter for plain Markdown instruction files such as `AGENTS.md` and `CLAUDE.md`.

## 中文规则模板

```markdown
# Windows Chrome / Playwright 自动化防锁号规范

1. 截图、QA、PDF 导出优先复用同一个已验证会话。核对实际程序路径、版本、启动模式和用户数据目录。自带完整版 Chromium 151 已有空目录触发 4625 的报告，独立 headless shell 需要单独验证。
2. Playwright API 优先选已验证的自带浏览器。缺少程序或启动失败就停止，不自动回退。`@playwright/cli` 0.1.17 在无配置覆盖时默认走系统 Chrome，单传 `--profile` 不改变选型。`--browser=chromium` 映射到 `chrome-for-testing`，需核对 CLI 对应的修订版。
3. 设有密码的本地账户应在浏览器关闭时准备专用目录。所有 Chromium 构建都避免用全新空白目录冷启动。系统 Chrome 串行任务复用 `%USERPROFILE%\.cache\playwright-chrome-profile`，其他构建和并发任务各用独立预置目录。通过 `launch_persistent_context` / `launchPersistentContext`、`--profile` 或 `--user-data-dir` 指向同一绝对路径。PowerShell 用 `$env:USERPROFILE` 展开。
4. 预置缓存只用于降低风险，不按存放天数自动刷新。出现登录失败、账户锁定或启动配置无法确认时立即停止，先查已有记录。SAM 增量为零仍需按账户、时间和进程核对 4625 / 4740。保留锁定策略和 Windows Hello 设置。
```
