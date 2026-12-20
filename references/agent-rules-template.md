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

Chromium automation can trigger failed Windows logons (4625) and account lockout (4740, PIN status 0xC0000234). Apply these rules to Playwright, playwright-cli, Puppeteer, Selenium, screenshots and PDF jobs.

1. Reuse a verified session. For a new Windows Chromium process, apply `--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill`. Merge both names into a single switch retaining existing driver and caller entries. Replace only the exact Playwright switch for the installed version. Never drop all defaults with `ignoreDefaultArgs: true`. Test these two features in an isolated account or VM if needed.
2. Prefer a verified bundled build in the Playwright API. Check the actual program, build and headless mode. `@playwright/cli` 0.1.17 defaults to system Chrome unless overridden. `--profile` alone does not select a browser. For `--browser=chromium` verify the matching Chrome for Testing build and pass the merged `--config` and prepared `--profile`. Stop on missing binaries or conflicts. Never retry with system Chrome automatically.
3. Avoid empty directories for all Chromium builds. Serial system Chrome jobs use `%USERPROFILE%\.cache\playwright-chrome-profile` through `launch_persistent_context` / `launchPersistentContext`, `--profile` or `--user-data-dir`. Use `$env:USERPROFILE` in PowerShell. Separate builds and parallel workers. Never modify personal profiles.
4. With a password-protected local account, prepare each isolated automation directory before launch with the current `init-chrome-profile.ps1`. Preserve unrelated state. Avoid forced refreshes based on age. Leave Windows lockout policy and Hello intact.
5. These switches are a temporary workaround. Stop on failed logons. Check 4625/4740 by account, time, path and PID. A zero SAM delta cannot exclude events. Recheck after upgrades and validate in isolation.
```

Omit YAML frontmatter for plain Markdown instruction files such as `AGENTS.md` and `CLAUDE.md`.

## 中文规则模板

```markdown
# Windows Chrome / Playwright 自动化防锁号规则

Windows 上的 Chromium 自动化可能触发登录失败（4625），累计后导致账户锁定（4740，PIN 报 0xC0000234）。执行 Playwright、playwright-cli、Puppeteer、Selenium、截图或 PDF 任务时遵守以下规则。

1. 优先复用同一个已验证会话，多步任务用多个页面或上下文。启动新的 Windows Chromium 进程时，先把 `--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill` 合并到启动参数。只保留一条 `--disable-features`，保留驱动默认项及用户自定义项。Playwright 按实际版本精确替换原开关，禁止用 `ignoreDefaultArgs: true` 清空默认项。需要测试上述功能时改用隔离测试账户或虚拟机。
2. Playwright API 优先使用已验证的自带浏览器，不随意传 `channel="chrome"` 或 `--browser=chrome`。核对实际程序、版本和无头模式。`@playwright/cli` 0.1.17 无覆盖时默认走系统 Chrome，单传 `--profile` 不改变选型。用 `--browser=chromium` 时核对匹配的 Chrome for Testing 构建，配合含双开关的 `--config` 与专用 `--profile`。缺少程序、参数冲突或版本不明时停止，禁止自动回退或循环重试。
3. 避免用空白目录冷启动任何 Chromium 构建。系统 Chrome 串行任务复用预置目录 `%USERPROFILE%\.cache\playwright-chrome-profile`。用 `launch_persistent_context` / `launchPersistentContext`、`--profile` 或 `--user-data-dir` 显式指定，PowerShell 里用 `$env:USERPROFILE`。不同构建和并发任务各自预置独立目录，避开日常浏览器数据。
4. 对设有密码的本地账户，并发临时目录启动前写入 `Local State` 的 `password_manager` 对象，设置 `os_password_blank=false`、`had_biometrics_available=true`、`is_biometric_avaliable=true` 及 `os_password_last_changed`（自 1601 UTC 起的当前微秒数，十进制字符串）。不要按天数强制刷新。保留 Windows 锁定策略和 Hello 数据。
5. 双开关是临时规避措施。出现失败立即停止，按账户、时间、进程路径和 PID 核对 4625 / 4740。SAM 增量为零不能排除事件。构建或模式变更后先离线检查，必要时在隔离环境做单次验证。
```

## Implementation and evidence

- [Python launcher](../examples/safe_playwright.py) and [Node launcher](../examples/safe_playwright.mjs) both need the adjacent [feature helper](../examples/chromium-features.cjs).
- Use the [CLI 0.1.17 preset](../examples/playwright-cli-0.1.17.json) with [the offline check](../scripts/check-playwright-cli.cjs). Check the installed defaults after every upgrade.
- [Chromium #541310282](https://issues.chromium.org/issues/541310282#comment16) · [Chromium #562403601](https://issues.chromium.org/issues/562403601#comment4) · [Playwright #43036](https://github.com/microsoft/playwright/issues/43036#issuecomment-7779970225).
