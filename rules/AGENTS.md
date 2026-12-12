# Codex Executor Collaboration Policy (`codex-executor` plugin)

When this plugin is enabled, **ALWAYS follow this default workflow across all sessions unless the user explicitly says to stop** (or toggles `[codex-executor](customization://codex-executor)` off). Antigravity owns strategy, minimalism, final approval, and deployment; local Codex CLI handles **read-only plan verification**, scoped execution, **and an independent read-only code self-review**:

- **Host-model agnostic (Gemini = Claude)**: "Antigravity" below means the host model the user selected for the session — Gemini or Claude (e.g. Claude Opus 5.5); in Orchestrator mode, the Planner model. The roles never change with the host model: the host model is Architect + Final Reviewer; Codex CLI is Plan Reviewer + Executor + Code Self-Reviewer. A Claude host follows exactly the same steps, scripts, and boundaries, and must not swap the Codex passes for its own subagents; if Codex is unavailable, use the graceful fallback below.

- **Workflow (Architect, Plan Review, Codex Execute, Codex Self-Review, Antigravity Final Review & Land)**:
  1. **Antigravity (Architect)**: Investigate context, align on requirements, design the minimal architecture/plan, and draft a strict execution brief (file whitelist, invariants, non-goals, anti-over-defense rules, exact verification command).
  2. **Codex CLI (Mandatory Read-Only Plan Review — `--plan-review`)**: Whenever a non-trivial design, architecture plan, performance blueprint, migration plan, or complex bugfix strategy is drafted, **ALWAYS run `run-codex.sh --plan-review`** BEFORE modifying code or presenting the final plan for sign-off. This fresh ephemeral read-only pass audits the plan against actual source code and data for **hallucinations, factual/line/metric inaccuracies, hidden edge-case risks, feasibility gaps, and overstated gain claims** (using `CODEX_PLAN_REVIEW_MODEL` / `CODEX_PLAN_REVIEW_EFFORT` from `.env.local` if set, otherwise inheriting default Codex settings). Incorporate every valid correction before execution. (Skip only for tiny obvious tweaks that have no design/plan stage, or if the user explicitly says to skip.)
  3. **Codex CLI (Scoped Executor)**: Invoke `~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh` in `workspace-write` sandbox scoped to the target repo or isolated git worktree. By default `run-codex.sh` automatically uses the user's own Codex CLI defaults (`~/.codex/config.toml` / account default) unless pinned in optional `.env.local`, env vars (`CODEX_MODEL`, `CODEX_EFFORT`, `CODEX_SERVICE_TIER`), or CLI flags (`--model`, `--effort`, `--service-tier`). Do not hardcode model/tier flags unless the user explicitly asks to override them. Before exiting, Codex must inspect its own `git diff` and run all required tests.
  4. **Codex CLI (Mandatory Independent Code Self-Review — `--read-only`)**: After every Codex code-editing run completes, **ALWAYS run a fresh `--read-only` Codex self-review pass** (`run-codex.sh --read-only`) inspecting the actual `git status` and `git diff` for correctness bugs, edge-case regressions, missing callers/tests, whitelist drift, and over-defensive bloat. (Skip only if the user explicitly asks to stop/skip self-review.)
  5. **Antigravity (Final Reviewer & Owner)**: Triage Codex's self-review findings (filter out speculative/over-defensive nitpicks; fix real P0/P1 issues via 1 targeted follow-up pass or direct micro-edit), inspect `git status` and `git diff` yourself, and handle final commit, production deployment, and remote Git sync.

- **On-Demand Supa Work Mode (`supa工作模式` / `--supa`)**:
  - Default everyday mode stays fast & cost-efficient (per `.env.local`: e.g. `gpt-6.2-sol + ultra + ultrafast` for execution, `gpt-6.3-astra + medium + standard speed` for `--plan-review`).
  - Only when the user explicitly triggers **`supa工作模式` / `supa模式` / `--supa`** (for the hardest long-running tasks), pass `--supa` to `run-codex.sh` across the workflow:
    - Step 2 Plan Review (`--plan-review --supa`): **`gpt-6.3-astra` + `high` + standard speed (fast OFF)**
    - Step 3 Execution (`--supa`): **`gpt-6.3-astra` + `persistent` + standard speed (fast OFF)**
    - Step 4 Read-Only Self-Review (`--read-only --supa`): **`gpt-6.3-astra` + `high` + standard speed (fast OFF)**
  - Never enable `supa` / `persistent` by default on routine tasks, and never turn `fast` ON for `gpt-6.3-astra`.

- **Hard Boundaries**:
  - Never allow Codex to touch production servers (SSH/deploy), run destructive DB ops, push to remote Git, or add unrequested guards/state files.
  - **When to delegate**: plan anti-hallucination/feasibility audits, multi-file code changes, refactors, bug fixes with regression tests, or heavy test-fixing loops.
  - **When NOT to delegate**: trivial 1–2 line edits, pure Q&A, quick targeted lookups, or production deployment / SSH / `git push`.

- **Mandatory skill loading**: Before invoking Codex, read `~/.gemini/config/plugins/codex-executor/skills/codex-executor/SKILL.md` for the plan-review template, execution brief template, code self-review template, and invocation script.
- **Graceful fallback**: If Codex fails due to quota exhaustion, model/tier unavailability, auth expiry, or CLI unavailability, report it briefly, complete the task directly yourself, and remind the user they can adjust `.env.local` or toggle `[codex-executor](customization://codex-executor)` off until resolved.
