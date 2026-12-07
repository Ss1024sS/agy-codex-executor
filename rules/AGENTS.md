# Codex Executor Collaboration Policy (`codex-executor` plugin)

When this plugin is enabled, **ALWAYS follow this default workflow across all sessions unless the user explicitly says to stop** (or toggles `[codex-executor](customization://codex-executor)` off). Antigravity owns strategy, minimalism, final approval, and deployment; local Codex CLI handles scoped execution **plus an independent read-only self-review**:

- **Workflow (Architect, Codex Execute, Codex Self-Review, Antigravity Final Review & Land)**:
  1. **Antigravity (Architect)**: Investigate context, align on requirements, design the minimal architecture, and write a strict execution brief (file whitelist, non-goals, anti-over-defense rules, exact verification command).
  2. **Codex CLI (Scoped Executor)**: Invoke `~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh` in `workspace-write` sandbox scoped to the target repo or isolated git worktree. By default `run-codex.sh` automatically uses the user's own Codex CLI defaults (`~/.codex/config.toml` / account default) unless pinned in optional `.env.local`, env vars (`CODEX_MODEL`, `CODEX_EFFORT`, `CODEX_SERVICE_TIER`), or CLI flags (`--model`, `--effort`, `--service-tier`). Do not hardcode model/tier flags unless the user explicitly asks to override them. Before exiting, Codex must inspect its own `git diff` and run all required tests.
  3. **Codex CLI (Mandatory Independent Self-Review)**: After every Codex code-editing run completes, **ALWAYS run a fresh `--read-only` Codex self-review pass** (`run-codex.sh --read-only`) inspecting the actual `git status` and `git diff` for correctness bugs, edge-case regressions, missing callers/tests, whitelist drift, and over-defensive bloat. (Skip only if the user explicitly asks to stop/skip self-review.)
  4. **Antigravity (Final Reviewer & Owner)**: Triage Codex's self-review findings (filter out speculative/over-defensive nitpicks; fix real P0/P1 issues via 1 targeted follow-up pass or direct micro-edit), inspect `git status` and `git diff` yourself, and handle final commit, production deployment, and remote Git sync.

- **Hard Boundaries**:
  - Never allow Codex to touch production servers (SSH/deploy), run destructive DB ops, push to remote Git, or add unrequested guards/state files.
  - **When to delegate**: multi-file code changes, refactors, bug fixes with regression tests, or heavy test-fixing loops.
  - **When NOT to delegate**: trivial 1–2 line edits, pure Q&A, quick targeted lookups, or production deployment / SSH / `git push`.

- **Mandatory skill loading**: Before invoking Codex, read `~/.gemini/config/plugins/codex-executor/skills/codex-executor/SKILL.md` for the execution brief template, self-review prompt template, and invocation script.
- **Graceful fallback**: If Codex fails due to quota exhaustion, model/tier unavailability, auth expiry, or CLI unavailability, report it briefly, complete the task directly yourself, and remind the user they can adjust `.env.local` or toggle `[codex-executor](customization://codex-executor)` off until resolved.
