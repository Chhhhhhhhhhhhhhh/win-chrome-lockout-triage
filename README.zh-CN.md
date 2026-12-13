# Windows Chrome 自动化锁号排查与防护 Skill（`0xC0000234` / Event `4625` / `4740`）

[English](./README.md) | **简体中文**

一个面向 **AI 智能体（Agent Skill）** 与 **开发者** 的 Windows 故障排查与防护工具包，用于快速定位并根治 Windows 11 锁屏报错 **「出现问题，你的 PIN 不可用（状态：0xc0000234，子状态：0x0）」**——其根因是 **Chromium 153+（`chrome.exe`）在空白临时配置目录启动时调用 `LogonUser` 空密码探测**，在 Playwright、`playwright-cli`、Puppeteer、Selenium 或命令行 `chrome.exe --headless --print-to-pdf` 自动化场景下连续触发安全日志 Event `4625`（`0xc000006a`）并命中账户锁定（Event `4740`）。

开箱兼容 **Antigravity、Claude Code、Codex、WorkBuddy / CodeBuddy、Cursor、Cline、Trae、Qoder、OpenCode、GitHub Copilot** 等主流智能体，也可直接作为只读 PowerShell 排查工具手动运行。

---

## 故障原理（为什么重启没用、等十几分钟才好？）

1. **`0xC0000234` 不是 PIN 或 TPM 损坏**：
   - `0xC0000234` = `STATUS_ACCOUNT_LOCKED_OUT`（Win32 错误码 `1909`），表示底层 Windows 本地账户被系统临时锁定。
   - Windows 11 22H2+ 默认启用本地账户防爆破策略（**10 次失败 → 锁定 10 分钟**）。锁定时间戳持久化在 SAM 中，**重启电脑不会重置倒计时**，因此重启后立即登录仍报错，等满 10 分钟自动解锁后才恢复正常。
2. **Chromium 153+ 在全新空白目录冷启动时会用空密码探测本地账户**：
   - Chromium 源码 `chrome/browser/password_manager/password_manager_util_win.cc`（`CheckBlankPasswordWithPrefs`）会调用：
     ```cpp
     LogonUser(username, L".", L"", LOGON32_LOGON_INTERACTIVE, ...);
     ```
   - 当本地账户**设有密码**时，空密码探测被 Windows 拒绝，安全日志记录 **Event `4625`**（`LogonType = 2`，`SubStatus = 0xc000006a`，调用进程 `chrome.exe`），账户 `BadPasswordAttempts` **+1**。
3. **为什么平时手动开 Chrome 没事，跑自动化却会把号锁死？**
   - 平时使用 Chrome 时，结果会缓存在用户配置目录的 `Local State`（`password_manager.os_password_blank` / `os_password_last_changed`），后续不再探测。
   - 但 `chromium.launch(channel="chrome")`、`playwright-cli open --browser=chrome` 或 `chrome.exe --headless=new --user-data-dir=<新建空目录> --print-to-pdf` 每次都会创建**全新空白 `--user-data-dir`**，缺少 `Local State` 缓存 → 每次冷启动必触发一次 `4625`！
   - 只要连续 10 次启动间隔都不超过 10 分钟，第 10 次即触发 **Event `4740`（账户锁定）**。已登录桌面期间静默无感，直到下次锁屏再解锁时才撞上 `0xC0000234`。

> **切勿盲目删除 `C:\Windows\ServiceProfiles\LocalService\AppData\Local\Microsoft\Ngc` 或关闭 Windows 本地账户锁定策略。** 从浏览器启动方式根治即可，零系统文件改动。

---

## 直接丢给 AI Agent 的提示词（复制即用）

不想手动敲命令？按你当前的情况二选一，直接复制发给 **Antigravity、Claude Code、Codex、WorkBuddy、Cursor、Cline、Trae、Qoder 或 OpenCode**：

### 场景一：已经出现 PIN `0xC0000234` / 账户锁定故障（排查 + 修复）
```text
我的 Windows 11 锁屏报错“你的 PIN 不可用（状态：0xc0000234，子状态：0x0）”，重启后等了十几分钟才恢复。
请参考 https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage 的流程处理（不要更改任何 Windows 系统文件、注册表、账户锁定策略或 Ngc 目录）：
1. 先做只读排查：检查 net accounts 策略、当前用户的 ADSI BadPasswordAttempts/IsAccountLocked、HelloForBusiness/Operational（Event 7001）、Winlogon/Operational（Event 2）、系统 Chrome 版本以及 %TEMP% 下的 playwright_chromiumdev_profile-* 目录；
2. 判断是账户被锁定还是 PIN/TPM 损坏；如果当前没有管理员权限无法读取 Security 日志，给我一条纯只读的管理员 PowerShell 命令查 Event 4740 和 4625，我把结果发你确认元凶；
3. 确认是 Chrome 153+ 空密码探测（4625 / 0xc000006a）后，帮我初始化并预置 %USERPROFILE%\.cache\playwright-chrome-profile\Local State（scripts/init-chrome-profile.ps1），修复工作区里不安全的 Chrome 启动写法，按 references/agent-rules-template.md 给本机所有 AI 智能体补上全局防锁号规则，并用 scripts/verify-no-4625.ps1 验证 BadPasswordAttempts 增量为 0。
```

### 场景二：还没出过故障，提前做好防锁号预防
```text
我在 Windows 11 上会用 Playwright / 浏览器自动化 / AI 智能体，想提前预防 Chrome 153+ 空密码探测导致 Event 4625/4740 锁号（PIN 报错 0xc0000234）。
请参考 https://github.com/Chhhhhhhhhhhhhhh/win-chrome-lockout-triage，在不修改任何 Windows 系统文件与安全策略的前提下帮我做好防护：
1. 检查本机是否处于受影响范围（net accounts 本地锁定策略 + 系统 Chrome 版本是否 >= 153）；
2. 运行 scripts/init-chrome-profile.ps1，创建并预置 %USERPROFILE%\.cache\playwright-chrome-profile\Local State；
3. 扫描当前工作区里使用 Playwright / playwright-cli / Puppeteer / Selenium 或直接命令行跑 chrome.exe --headless --print-to-pdf 的代码，把用空白临时目录拉起系统 Chrome 的地方改为默认自带 Chromium 或复用上述预置持久化目录；
4. 按 references/agent-rules-template.md 给本机已安装的所有 AI 智能体写入全局防锁号规则，避免后续新会话踩坑；
5. 用 scripts/verify-no-4625.ps1 实测确认 BadPasswordAttempts 增量为 0。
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

## 快速排查（人类 / 智能体通用）

### 1. 普通权限只读体检（无需管理员）
自动检查 `net accounts` 策略、实时 ADSI `BadPasswordAttempts` / `IsAccountLocked`、`HelloForBusiness`（`Software Lockout Counter`）、`Winlogon`（`Result 1909`）、系统 Chrome 版本与临时 Playwright 配置目录：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/diagnose-lockout.ps1 -Hours 6
```

### 2. 管理员只读定位 `Security` 日志元凶（Event `4740` / `4625`）
中英文 Windows 通用的 XML 解析脚本：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/check-security-4625.ps1 -Hours 4
```

若看到多条 `SubStatus = 0xc000006a`、`LogonType = 2`、`Process = ...\chrome.exe` 并在第 10 次伴随 `4740`，即可 100% 确诊。

---

## 根治方案（零 Windows 系统改动）

### 1. 默认使用 Playwright 自带 Chromium
非必要不传 `channel="chrome"` / `channel: 'chrome'`，使用 `playwright-cli` 时不传 `--browser=chrome`。自带 Chromium / `chromium_headless_shell` 不会触发 `4625`，且天然支持并发与完全干净的隔离会话。

### 2. 确需调用系统 `chrome.exe` 时，预置并复用持久化 Profile
运行一次初始化脚本，在 `%USERPROFILE%\.cache\playwright-chrome-profile` 生成带 `password_manager` 缓存字段的 `Local State`：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/init-chrome-profile.ps1
```

随后按调用方式复用该目录：
- **Python / Node Playwright**：使用 `launch_persistent_context` / `launchPersistentContext`（完整安全封装示例见 [examples/safe_playwright.py](./examples/safe_playwright.py) 与 [examples/safe_playwright.mjs](./examples/safe_playwright.mjs)）。
- **`playwright-cli`**：显式传入 `--profile=%USERPROFILE%\.cache\playwright-chrome-profile`（或直接省略 `--browser=chrome`）。
- **命令行无头转 PDF**：传 `--user-data-dir="%USERPROFILE%\.cache\playwright-chrome-profile"`，不要每次新建空目录。
- **并发多实例**：为每个独立临时目录在启动前预写 `Local State`（Python 示例已内置该方法）。

### 3. 一键回归验证（无需管理员权限）
使用 `verify-no-4625.ps1` 包裹任意自动化命令，自动对比运行前后的 `BadPasswordAttempts`，确认增量为 `0`：

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/verify-no-4625.ps1 -Command "python examples/safe_playwright.py"
```

---

## 仓库结构

```text
win-chrome-lockout-triage/
├── SKILL.md                           # Agent Skill 主指令（符合通用 Agent Skills 规范）
├── README.md                          # 英文文档（默认）
├── README.zh-CN.md                    # 简体中文文档
├── scripts/
│   ├── diagnose-lockout.ps1           # 普通权限只读排查脚本（策略/Hello/Winlogon/Chrome 版本）
│   ├── check-security-4625.ps1        # 管理员只读 Security 日志 4740/4625 溯源脚本
│   ├── init-chrome-profile.ps1        # 预置持久化 Chrome Profile 的 Local State
│   └── verify-no-4625.ps1             # 无需管理员的 BadPasswordAttempts 增量回归验证脚本
├── examples/
│   ├── safe_playwright.py             # Python Playwright 防锁号封装（自带/持久化/并发）
│   └── safe_playwright.mjs            # Node.js Playwright 防锁号封装
└── references/
    ├── root-cause.md                  # 技术原理详解与 SAM 计数器机制
    └── agent-rules-template.md        # 主流 AI 智能体全局防锁号规则模板
```

## 开源协议

[MIT](./LICENSE)
