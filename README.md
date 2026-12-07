# Codex Executor (`agy-codex-executor`)

一个面向 **Google Antigravity** 的轻量协作提速插件：让 **Antigravity 专注做架构设计、边界把关与最终部署**，把中大型多文件改代码、重构、循环修单测与**独立的只读代码自审（`--read-only`）**自动交给本地 **Codex CLI**（默认 `gpt-6.2-sol`、`effort=ultra`、`service_tier=ultrafast`）执行，避免主会话一轮轮串行改文件卡顿，同时通过严格白名单与反过度防御红线保证代码极简干净。

## 快速安装（1 分钟上手）

### 1. 一键克隆到 Antigravity 插件目录

```bash
mkdir -p ~/.gemini/config/plugins
git clone https://github.com/Ss1024sS/agy-codex-executor.git ~/.gemini/config/plugins/codex-executor
chmod +x ~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh
```

Antigravity 会自动发现并加载插件，无需重启。后续同步最新版本只需执行：

```bash
git -C ~/.gemini/config/plugins/codex-executor pull
```

### 2. 前置条件检查

1. **安装并登录本地 Codex CLI**
   - 脚本会自动检测 macOS 的 `ChatGPT.app` 内置 `codex`、`PATH` 中的 `codex`、`~/.nvm` 或 Homebrew 安装路径（也可通过环境变量 `CODEX_BIN` 显式指定）。
   - 首次使用请确保已在终端完成登录验证（例如执行 `codex login`）。
2. **确认模型与速度档位权限**
   - 默认参数定义在 `skills/codex-executor/scripts/run-codex.sh` 顶部：
     - `CODEX_MODEL=gpt-6.2-sol`
     - `CODEX_EFFORT=ultra`
     - `CODEX_SERVICE_TIER=ultrafast`
   - 如果你的 Codex 账号暂不支持 `gpt-6.2-sol` 或 `ultrafast` 档位，请通过环境变量覆盖，或直接修改 `run-codex.sh` 与 `rules/AGENTS.md` 中的默认模型和档位（支持 `ultrafast` / `fast` / `standard` / `flex`）。
3. **验证脚本可用（不消耗额度）**
   ```bash
   ~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh --dry-run
   ```
4. **Windows 说明**
   - 当前包装脚本为 Bash，macOS 与 Linux 开箱即用；Windows 建议在 WSL 或 Git Bash 环境中运行。

## 协作流程与安全红线

启用插件后，Antigravity 会在所有会话中按以下四步自动协作（在 Antigravity 插件管理页可随时一键开关，即时生效）：

1. **Antigravity（架构师）**：先自行查证代码与需求，写明严格的文件白名单、非目标红线和精确测试命令。
2. **Codex CLI（受限执行器）**：在 `workspace-write` 沙箱内完成编码、跑完目标单测并自查 `git diff`。
3. **Codex CLI（强制独立只读自审）**：每次改完代码后自动启动全新 `--read-only` 会话，按 P0/P1 级别审计实际 `git diff`，筛查逻辑漏洞、回归风险与过度防御冗余。
4. **Antigravity（终审与交付）**：过滤无关紧要的吹毛求疵，确认真实 `git diff` 达标后，由 Antigravity 负责提交、部署和远端推送。

**硬性边界**：严禁 Codex 接触生产服务器（SSH / 部署）、执行破坏性数据库操作或执行 `git push`；额度耗尽或认证失效时自动提醒并无缝回退到 Antigravity 直接执行。

## 强烈推荐的 Antigravity 极速搭配

如果你希望整体响应速度再上一个台阶，建议与以下两项配合使用：

1. **安装 [`agy-fast`](https://github.com/INK-Q/agy-fast)**：提供 `batch_search`、`apply_edits`、`quick_outline`、`read_slices`、`run_checks` 批处理 MCP 工具与 `SessionStart` 项目快照，把多次串行工具调用和云端审查合并成 1 次，显著降低交互延迟。
2. **保持 MCP 与插件极简**：关闭平时不用的重型 MCP，减少每轮工具定义开销；长会话及时使用 `/compact` 压缩上下文。

## 目录结构

```text
codex-executor/
├── plugin.json                                   # 插件元数据与推荐提示词
├── README.md                                     # 安装与使用说明
├── LICENSE                                       # MIT 开源许可
├── assets/logo.svg                               # 插件图标
├── rules/AGENTS.md                               # 全局协作策略与安全边界规则
└── skills/codex-executor/
    ├── SKILL.md                                  # 完整执行简报、自审模板与回退协议
    └── scripts/run-codex.sh                      # 非交互式 codex exec 沙箱封装脚本
```
