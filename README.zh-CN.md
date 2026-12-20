# Windows Chrome 自动化锁号排查与防护（`0xC0000234` / `4625` / `4740`）

[English](./README.md) | **简体中文**

这套 Agent Skill 和 PowerShell 工具用于排查 Windows 11 上与 Playwright、`playwright-cli`、Puppeteer、Selenium 或无头 PDF 导出相关的账户锁定。

**如果任务正在产生登录失败，先停掉重试和并发任务。** 再次启动浏览器前，先按下文做只读排查。保留 Windows Hello、`Ngc`、注册表和现有锁定策略。

## Windows 自动化首选规避方案

普通截图、网页测试、PDF 导出等不依赖下述两项自动填充功能时，**只在自动化进程中同时关闭这两项功能**。直接调用 Chrome 时，在已指定专用预置目录的命令上加入下面这一项。若已存在 `--disable-features`，把两个名称合并进原列表。

```text
--disable-features=AutofillAiWalletPrivatePasses,AutofillAmbientAutofill
```

Playwright 默认已有禁用列表。仓库的 [Python](./examples/safe_playwright.py) 和 [Node](./examples/safe_playwright.mjs) 示例会保留已安装版本的默认项和调用者参数。[CLI 0.1.17 有单独的配置示例](./examples/playwright-cli-0.1.17.json)。同时复用一个会话，并保留专用预置目录作为辅助措施。若测试对象包含钱包私密凭证或环境感知自动填充，请在隔离测试账户或虚拟机中保留所需浏览器行为。

### 官方跟踪记录与验证范围（2026-12-20 核对）

| 来源 | 结论 |
| --- | --- |
| [Chromium #541310282](https://issues.chromium.org/issues/541310282) · [评论 16](https://issues.chromium.org/issues/541310282#comment16) | 工程师报告同时关闭这两项功能后连续启动 12 次，未观察到匹配的 `4625`。Chromium 已将[这项规避措施](https://github.com/chromium/chromium/commit/6ee1626275778a5ce47b4d4dea84f90a680848e4)合入媒体性能测试。 |
| [Chromium #562403601](https://issues.chromium.org/issues/562403601#comment4) | 开发者追踪到标签页初始化时会查询设备认证能力，可能进一步触发 Windows 空密码检查。 |
| [Playwright #43036](https://github.com/microsoft/playwright/issues/43036) | [官方机器人](https://github.com/microsoft/playwright/issues/43036#issuecomment-6063904307)在 Chromium 153 和 156 复现。[维护者](https://github.com/microsoft/playwright/issues/43036#issuecomment-6070267048)关闭报告并等待 Chromium 上游修复。[社区在 Chrome 159 的对照测试](https://github.com/microsoft/playwright/issues/43036#issuecomment-7779970225)中，原参数出现 1 次失败，合并两个开关后为 0，每组各启动一次。 |

核对时，浏览器端候选修复 [CL 8656602](https://chromium-review.googlesource.com/c/chromium/src/+/8656602) 仍为 NEW / WIP。双开关是针对已知启动路径的临时措施。Chromium 151 上的报告需单独验证，详见[证据与限制](./references/root-cause.md)。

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
请参考 https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage 检查当前 Windows 工作区。先不启动浏览器，核对启动代码、CLI 版本、程序路径、专用配置目录和重试逻辑。优先复用已验证的会话，检查两项 Autofill 排除设置，标出隐式调用系统 Chrome、空白目录和失败后自动回退的地方。按 references/agent-rules-template.md 整理智能体规则，说明还需受控验证的项目。不要更改 Windows 安全设置。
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

## 应用规避方案

### Python 与 Node Playwright

将 [chromium-features.cjs](./examples/chromium-features.cjs) 与所用示例放在同一目录。Windows 下，辅助程序离线读取已安装驱动的默认参数，通过 [`ignoreDefaultArgs`](https://playwright.dev/docs/api/class-browsertype#browser-type-launch-persistent-context-option-ignore-default-args) 精确移除原有的那条功能开关，再传入合并后的唯一列表，避免[重复开关覆盖默认值](https://github.com/chromium/chromium/blob/159.0.8154.108/base/command_line.h#L5-L10)。Python 使用随包提供的 Node 运行时。该方法依赖 Playwright 内部接口，已在 1.62.0 上核对。若无法读取默认参数或检测到功能冲突，示例会在启动前停止。

示例适用于设有密码的本地账户。自带浏览器默认每个任务预置一个隔离目录，也可指定专用持久目录。多步任务复用同一个页面。系统 Chrome 需显式选用，串行任务默认使用 `%USERPROFILE%\.cache\playwright-chrome-profile`。不同构建和并行任务分别使用独立目录。遇到启动错误就停止。

### CLI 0.1.17

此版 CLI 有[独立的浏览器选择逻辑](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/src/tools/mcp/config.ts#L209-L269)。[配置示例](./examples/playwright-cli-0.1.17.json)匹配该版 CLI 的默认参数。请使用设有密码的本地账户，确认专用目录没有浏览器占用。从仓库根目录运行以下命令，准备专用目录并检查配置，**不会启动浏览器**。

```powershell
$automationDir = Join-Path $env:USERPROFILE '.cache\pw-cft-1232'
$cfg = (Resolve-Path ./examples/playwright-cli-0.1.17.json).Path
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1 -ProfileDir "$automationDir"
if ($LASTEXITCODE) { throw "Profile preparation failed" }
node ./scripts/check-playwright-cli.cjs --browser=chromium "--config=$cfg" "--profile=$automationDir"
if ($LASTEXITCODE) { throw "Stop and review the preflight output" }
```

- 预检默认使用 `%APPDATA%\npm\node_modules\@playwright\cli`。如使用其他可信安装位置，用 `--cli-dir` 指向实际的包目录。正式任务前，需在实际项目目录用同一环境、相同参数和绝对路径核对。预检通过仅表示文件与合并参数符合检查条件。
- [对应构建](https://github.com/microsoft/playwright/blob/9fb36027c64c8edcf08bf06f618b3ca97a7b0d97/packages/playwright-core/browsers.json#L3-L16)缺失时，可用同一套 CLI 执行 `playwright-cli install-browser chrome-for-testing`，或使用受支持的工具链并重新核对默认参数。不要静默切换到系统 Chrome。配置文件和检查脚本针对 0.1.17，升级后需重新核对。
- 仅在预检通过并满足下方单次验证条件后，才在受控环境运行 `playwright-cli -s=qa open about:blank --browser=chromium "--config=$cfg" "--profile=$automationDir"`。后续操作复用 `-s=qa`，结束时执行 `playwright-cli -s=qa close`。

### 直接调用 Chrome、Puppeteer 与 Selenium

把两个功能名合并到自动化进程唯一的 `--disable-features` 列表。系统 Chrome 串行任务先关闭占用专用目录的浏览器，运行 `scripts/init-chrome-profile.ps1` 后，PowerShell 下用 `"--user-data-dir=$env:USERPROFILE\.cache\playwright-chrome-profile"` 指向该目录。不要改个人浏览器配置或关闭 Windows 防护。

再次出现失败时，先保存证据，核对展开后的目录、JSON 字段类型和 Windows 密码修改时间。**旧版 `init-chrome-profile.ps1 -Force` 会覆盖整个文件**，修订版只合并四个缓存字段。仅在改密等确需刷新时，关闭浏览器后再使用，避免按天数定期刷新。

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
