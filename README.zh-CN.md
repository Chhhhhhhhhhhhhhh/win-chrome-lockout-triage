# Windows Chrome 自动化锁号排查与防护（`0xC0000234` / `4625` / `4740`）

[English](./README.md) | **简体中文**

这套 Agent Skill 和 PowerShell 工具用于排查 Windows 11 上与 Playwright、`playwright-cli`、Puppeteer、Selenium 或无头 PDF 导出相关的账户锁定。

**如果任务正在产生登录失败，先停掉重试和并发任务。** 再次启动浏览器前，先按下文做只读排查。保留 Windows Hello、`Ngc`、注册表和现有锁定策略。

## [Issue #1](https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage/issues/1) 带来的修正

| 环境 | 证据和适用范围 |
| --- | --- |
| `@playwright/cli` 0.1.17，无浏览器配置覆盖 | 默认选择系统 Chrome。单传 `--profile` 只改变目录，仍会选系统 Chrome。 |
| 同版 CLI，`--browser=chromium` | 映射到 `chrome-for-testing`。这版 CLI 需要修订版 `1232`，其他环境安装的 `chromium-1234` 无法满足这次查找。 |
| 完整版 `chromium-1234`，151.0.7922.34 | 报告记录了直接用 `--headless=new` 和空白目录运行自带 `chrome.exe` 时的 `4625`。目前无法划定受影响版本的下限。 |
| 独立的 `chromium_headless_shell` | 报告没有单独测试。它与完整版 Chrome 的无头模式需要分开验证。 |
| 系统 Chrome 159.0.8154.108 | 报告称复用一周前预置的目录时仍出现失败，原因待查。[相关源码](./references/root-cause.md)比较的是 Windows 密码上次修改时间和缓存时间戳，未见固定七天过期逻辑。 |

`0xC0000234` 表示账户被锁定。缓存缺失或失效时，Chromium 可能检查本地账户是否使用空密码。探测被拒绝时可能累计登录失败。事件 `4625` 记录登录失败，`4740` 记录账户锁定。此次报告有 **3 条失败记录，未见锁定记录**。

## 可直接发给智能体的提示词

### 已经出现 PIN 错误或疑似锁号
```text
我的 Windows 11 出现 PIN 状态 0xC0000234。请参考 https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage 先做只读排查。检查 net accounts、SAM 计数、Hello、Winlogon、自动化实际使用的程序和配置目录。按账户、时间、完整进程路径和 PID 核对 4625 / 4740。如果无法读取 Security，给出只读管理员查询命令。区分实测结果和推测。不要为了复现启动浏览器，不要重置 Hello、删除 Ngc 或更改系统安全设置。
```

### 准备运行自动化任务
```text
请参考 https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage 检查当前 Windows 工作区。先不启动浏览器，核对启动代码、CLI 版本、程序路径、专用配置目录和重试逻辑。优先复用已验证的会话，标出隐式调用系统 Chrome、空白目录和失败后自动回退的地方。按 references/agent-rules-template.md 整理智能体规则，说明还需受控验证的项目。不要更改 Windows 安全设置。
```

---

## 安装为 Agent Skill

### 方式 1：使用通用 Skills CLI（`npx skills`）
```bash
npx skills add Chhhhhhhhhhhhhhh/win-chrome-lockout-triage
```

### 方式 2：克隆到智能体的 skills 目录
```bash
# 通用路径（Antigravity / Codex / OpenCode 等）
git clone https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage.git ~/.agents/skills/win-chrome-lockout-triage

# 或 Claude Code
git clone https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage.git ~/.claude/skills/win-chrome-lockout-triage
```

### 方式 3：给本机所有 AI 智能体写入常驻防锁号规则
参考 [references/agent-rules-template.md](./references/agent-rules-template.md)，将精简规则放入对应智能体的全局规则路径（如 `~/.gemini/config/rules/`、`~/.codex/AGENTS.md`、`~/.claude/CLAUDE.md`、`~/.workbuddy/rules/`、`~/Documents/Cline/Rules/` 等）。

---

## 只读排查

从仓库根目录运行。可传 `-ProfileDir` 检查其他自动化目录。脚本显示缓存格式是否正确，并估算 Windows 密码是否在缓存时间后改过，不打印文件内容。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

在有权读取 Security 日志的管理员 PowerShell 里运行下列命令。如果管理员与受影响的用户不同，请指定实际受影响的本地用户名。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4 -UserName "$env:USERNAME"
```

按目标账户、时间、完整进程路径和 PID 对照任务。`LogonType=2` 且 `SubStatus=0xc000006a` 表示交互式登录时密码错误。事件本身不包含提交的密码或浏览器配置目录。还应核对同一账户的其他失败来源及 `4740`。详见[技术说明与上游源码](./references/root-cause.md)。

## 降低启动风险

### 先确认会启动哪个程序

- **Python / Node Playwright** 默认使用随附的浏览器。独立 headless shell、有界面 Chromium、完整版 Chrome 加 `--headless=new` 需要分开验证。程序缺失时停止，避免回退到系统 Chrome。
- **`@playwright/cli` 0.1.17** 有自己的[默认选择逻辑](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/tools/mcp/config.ts#L209-L269)。以下 Node 脚本只解析已安装 CLI 的配置，不启动浏览器。请在实际项目目录运行，必要时把脚本路径换成绝对路径。

```powershell
node ./scripts/check-playwright-cli.cjs
node ./scripts/check-playwright-cli.cjs --browser=chromium "--profile=$env:USERPROFILE\.cache\pw-cft-1232"
```

第一条命令在默认配置下会因 `channel=chrome` 停止。第二条核对[版本清单](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/browsers.json#L3-L16)对应的程序和独立目录。缺少对应版本时，可用同一套 CLI 执行 `playwright-cli install-browser chrome-for-testing`。也可在 `--config=...` 指定的文件中设置 `browser.browserName` 为 `chromium`，并通过 `browser.launchOptions.executablePath` 指定已确认兼容的程序绝对路径。

预检默认读取 `%APPDATA%\npm\node_modules\@playwright\cli`。如使用其他可信安装位置，传 `--cli-dir` 指向实际的 `@playwright/cli` 包目录。支持 `--browser`、`--profile`、`--config`、`--headed`。由于使用内部解析器，遇到不支持的版本会停止。退出码 0 只表示配置与文件的基本检查通过，无法鉴定二进制文件、拦截后续独立执行的命令或证明没有 `4625`。

### 准备专用目录，复用一个会话

本方法仅适用于**设有密码的 Windows 本地账户**。先关闭占用目标目录的浏览器。系统 Chrome 和随附的浏览器分别使用独立目录，避开个人日常使用的配置。

```powershell
# 上述 CLI 示例使用的独立目录
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1 -ProfileDir "$env:USERPROFILE\.cache\pw-cft-1232"
# 确需系统 Chrome 时使用的默认专用目录
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1
```

- [Python](./examples/safe_playwright.py) 和 [Node](./examples/safe_playwright.mjs) 示例默认给随附的浏览器准备隔离目录，也可指定专用目录用于持久化。显式选用系统 Chrome 时默认复用 `%USERPROFILE%\.cache\playwright-chrome-profile`。并行任务各自预置独立目录。
- CLI 使用核对过的同一份配置和 `--profile`。直接运行系统 Chrome 导出 PDF 时，PowerShell 下传 `"--user-data-dir=$env:USERPROFILE\.cache\playwright-chrome-profile"`。`%USERPROFILE%` 是 `cmd.exe` 的变量语法。
- 预置缓存只能降低风险。若再次出现失败，先核对实际路径、JSON 字段类型和密码修改时间。需要主动刷新时（例如改密后），先关闭浏览器，再对专用目录使用 `-Force`。**旧版脚本的 `-Force` 会覆盖整个文件**，修订版只合并缓存字段。请妥善保管备份。

### 单次验证

优先利用已有会话记录或隔离测试环境。每次真实启动都可能增加失败次数。账户已锁、仍有失败或初始计数不为零时先排查。只验证可信、短时且退出前会关闭浏览器的命令。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"
```

脚本比较本地 `BadPasswordAttempts` 的两次采样。退出码 0 表示命令成功且未观察到计数增加，1 表示命令或采样失败，2 表示初始状态或运行后账户状态有风险。增量为零仍无法排除 `4625`。开启重复任务前再核对 Security 日志，出现匹配的失败就停止。

## 离线回归测试

在安装了 Python Playwright 和 Node.js 20+ 的 Windows 上，从仓库根目录运行。测试无需下载或启动浏览器。CLI 用例使用全局 0.1.17 或 `TEST_CLI_DIR` 指定的版本，未安装时跳过。SAM 用例只读本地账户状态，预期账户未锁且初始计数为零。

```powershell
python -m unittest discover -s tests -v
node --test tests/cli.test.mjs tests/launcher.test.mjs
```

## 开源协议

[MIT](./LICENSE)
