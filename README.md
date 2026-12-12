# Codex Executor (`agy-codex-executor`)

一个面向 **Google Antigravity** 的轻量协作提速插件：让 **Antigravity 专注做架构设计、边界把关与最终部署**，把**方案阶段的只读防幻觉/可行性/数据准确性评审（`--plan-review`）**、中大型多文件改代码、重构、循环修单测与**独立的只读代码自审（`--read-only`）**自动交给本地 **Codex CLI** 执行，减少主会话串行工具等待，同时保持主上下文清爽。

> **主模型无关（Gemini = Claude）**：无论 Antigravity 当前选用 Gemini 还是 Claude（如 Claude Opus 5.5）作为主模型，角色完全一致——主模型负责架构设计、终审与交付，Codex CLI 负责方案评审、受限执行与代码自审。切换主模型不需要改插件配置（Orchestrator 模式下以 Planner 模型为准），五步流程、脚本命令与安全红线保持不变。

## 最懒安装方式：直接把这段话发给你的 Antigravity

把下面整段复制到你的 Antigravity 对话框发送，它会自动帮你安装、检测 Codex 登录态并顺手配好 `agy-fast`：

```text
请帮我安装并配置两个 Antigravity 提速插件，然后做完整自检：
1. 将 https://github.com/Ss1024sS/agy-codex-executor.git 克隆到 ~/.gemini/config/plugins/codex-executor（如已存在则 git pull 更新），并给 ~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh 加上可执行权限。
2. 运行 ~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh --check，帮我检查本机 Codex CLI 是否已安装、是否已登录、以及实际会使用的模型配置（默认直接沿用我本机 Codex CLI 的默认模型与档位，不需要强行写死其他模型）。如果未安装或未登录，直接告诉我最简安装或登录命令。
3. 检查 ~/.gemini/config/plugins/agy-fast 是否已安装；如未安装，请参照 https://github.com/INK-Q/agy-fast 帮我一并安装配置好，以减少串行工具审查延迟。
4. 最后用简短中文汇总：两个插件的安装与启用状态、Codex 自检结果，以及是否已经可以开箱使用。
```

## 手动快速安装（1 分钟上手）

### 1. 克隆到 Antigravity 插件目录

```bash
mkdir -p ~/.gemini/config/plugins
git clone https://github.com/Ss1024sS/agy-codex-executor.git ~/.gemini/config/plugins/codex-executor
chmod +x ~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh
```

Antigravity 会自动发现并加载插件，无需重启。从 `v1.6.1` 起内置了轻量 `SessionStart` 静默更新提醒钩子（需本机 `PATH` 可用 Node.js 18+；24 小时本地私有缓存、后台异步检查 GitHub Release、零启动卡顿；无 Node 时静默跳过不影响主流程）；当检测到新版本时会在新会话上下文提醒 Antigravity 在回复开头简要提示你一键升级（如需关闭可设置环境变量 `CODEX_EXECUTOR_DISABLE_UPDATE_CHECK=1`）。更新只需执行：

```bash
git -C ~/.gemini/config/plugins/codex-executor pull
```

### 2. 一键环境自检（不消耗额度）

```bash
~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh --check
```

- 脚本会自动探测 macOS `ChatGPT.app` 内置 `codex`、`PATH` 中的 `codex`、`~/.nvm` 或 Homebrew 安装路径（也可通过环境变量 `CODEX_BIN` 显式指定）。
- 如提示未登录，在终端运行一次 `codex login` 完成授权即可。
- Windows 建议在 WSL 或 Git Bash 环境中运行。

### 3. 自动兼容所有 Codex 账号（可选固定高配档位）

- **默认开箱即用**：不配置 `.env.local` 时，脚本会直接沿用你本机 `~/.codex/config.toml` 与账号默认的模型、推理深度和速度档位，不挑套餐、不会因无权限模型报错。
- **按需固定专属模型与极速档位**：如果你的账号支持特定模型或 `ultrafast` 档位，复制一份模板为 `.env.local`（已被 `.gitignore` 忽略，不影响以后 `git pull`）：
  ```bash
  cp ~/.gemini/config/plugins/codex-executor/.env.local.example ~/.gemini/config/plugins/codex-executor/.env.local
  ```
  然后按需取消注释或修改里面的 `CODEX_MODEL`、`CODEX_EFFORT`、`CODEX_SERVICE_TIER`、`CODEX_IGNORE_USER_CONFIG`；如需为方案评审（`--plan-review`）单独指定模型与思考等级（如 `CODEX_PLAN_REVIEW_MODEL=gpt-6.3-astra`、`CODEX_PLAN_REVIEW_EFFORT=medium`、`CODEX_PLAN_REVIEW_SERVICE_TIER=` 保持标准速度、关闭 `fast`），一并写入 `.env.local` 即可，留空则自动沿用执行模型或本机 Codex 默认配置。

### 4. 按需最强档：`supa` 工作模式（`--supa` / `--persistent`）

日常任务保持轻量高性价比（例如 `.env.local` 中 `gpt-6.2-sol + ultra + ultrafast` 跑执行、`gpt-6.3-astra + medium + 标准速度` 跑方案评审）；仅在遇到最重、最长程的攻坚任务时，对 Antigravity 说一句**「开 supa 工作模式」**（或在命令中显式加 `--supa`），即可按需触发最强模式（全程自动关闭 `fast`，避免双倍消耗额度，需 `codex-cli >= 0.177.1`）：

| 环节 | 触发参数 | 生效模型 / 思考 / 速度 |
|---|---|---|
| 方案防幻觉评审 | `--plan-review --supa` | `gpt-6.3-astra` + `high` + 标准速度（关 `fast`） |
| 重任务长程执行 | `--supa` | `gpt-6.3-astra` + `persistent`（24h 持续模式）+ 标准速度（关 `fast`） |
| 独立代码只读自审 | `--read-only --supa` | `gpt-6.3-astra` + `high` + 标准速度（关 `fast`） |

也支持单独使用 `--persistent` 直接对单次执行开启 `gpt-6.3-astra + persistent`（同样自动关 `fast`）。日常小改图、小修 bug 切勿默认开启持续模式。

## 协作流程与安全红线

启用插件后，Antigravity 会在所有会话中按以下五步自动协作（在插件管理页可随时一键开关，即时生效；下文“Antigravity”指当前主模型，Gemini 与 Claude 同等适用）：

1. **Antigravity（架构师）**：先自行查证代码与需求，起草方案与严格的文件白名单、非目标红线和精确测试命令。
2. **Codex CLI（强制方案只读防幻觉评审 `--plan-review`）**：在非平凡方案（设计、架构、迁移、复杂修复策略）动代码或提交用户前，自动启动独立 `--plan-review` 只读会话，对照真实源码核查方案是否存在**幻觉、行号/表结构/口径偏差、可行性风险与虚标收益**，吸收有效修订后再进入执行。
3. **Codex CLI（受限执行器）**：在 `workspace-write` 沙箱内完成编码、跑完目标单测并自查 `git diff`。
4. **Codex CLI（强制独立代码只读自审 `--read-only`）**：每次 Codex 改完代码后自动启动全新 `--read-only` 会话，按 P0/P1 级别审计实际 `git diff`，筛查逻辑漏洞、回归风险与过度防御冗余。
5. **Antigravity（终审与交付）**：过滤过度防御建议，确认真实 `git diff` 达标后，由 Antigravity 负责提交、部署和远端推送。

第 2、第 4 步在用户明确要求跳过时可省略；第 2 步对没有方案阶段的微小改动可省略。

**硬性边界**：严禁 Codex 接触生产服务器（SSH / 部署）、执行破坏性数据库操作或执行 `git push`；额度耗尽、模型不可用或认证失效时自动提醒并无缝回退到 Antigravity 直接执行。

## 强烈推荐的 Antigravity 极速搭配

1. **安装 [`agy-fast`](https://github.com/INK-Q/agy-fast)**：提供 `batch_search`、`apply_edits`、`quick_outline`、`read_slices`、`run_checks` 批处理 MCP 工具与 `SessionStart` 项目快照，把多次串行工具调用和云端审查合并成 1 次。
2. **保持 MCP 与插件极简**：关闭平时不用的重型 MCP，减少每轮工具定义开销；长会话及时使用 `/compact` 压缩上下文。

## 目录结构

```text
codex-executor/
├── plugin.json                                   # 插件元数据与推荐提示词
├── hooks.json                                    # SessionStart 静默版本检查钩子配置
├── hooks/check-update.mjs                        # 24h 缓存异步检查 GitHub Release 脚本
├── test/check-update.test.mjs                    # 更新检查钩子单元测试 (`node --test`)
├── README.md                                     # 安装与使用说明（含一键发给 AI 提示词）
├── LICENSE                                       # MIT 开源许可
├── .env.local.example                            # 可选本机模型与档位固定模板
├── assets/logo.svg                               # 插件图标
├── rules/AGENTS.md                               # 全局协作策略与安全边界规则
└── skills/codex-executor/
    ├── SKILL.md                                  # 完整执行简报、自审模板与回退协议
    └── scripts/run-codex.sh                      # 自适应非交互式 codex exec 沙箱封装脚本
```
