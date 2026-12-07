---
name: codex-executor
description: >-
  Delegate scoped code implementation, refactoring, bug fixes, and unit test
  execution to local Codex CLI (auto-uses your Codex default model/tier or
  optional .env.local overrides) while Antigravity acts as Architect and Final
  Reviewer. Use whenever the codex-executor plugin is enabled for medium-to-large
  multi-file edits, complex bugfixes, or independent read-only code audits.
---

# Codex Executor Workflow (Architect, Executor, Codex Self-Review, Antigravity Review & Land)

This skill standardizes how Antigravity delegates scoped execution **and mandatory independent self-review** to local `codex-cli` by default across all sessions (unless the user explicitly says to stop), while Antigravity retains full control over architecture, minimalism, safety, and deployment.

## Default Runtime

- Helper script: [run-codex.sh](./scripts/run-codex.sh)
- **Out-of-the-box adaptive defaults**: When no overrides are configured, `run-codex.sh` automatically inherits the user's own local Codex CLI defaults (`~/.codex/config.toml` and account default model/effort/speed tier), keeping only the safety flags (`approval_policy="never"`, `-s workspace-write|read-only`, `--ephemeral`).
- **Optional persistent local overrides**: Users who want to pin a specific model/effort/tier (for example `CODEX_MODEL=gpt-6.2-sol`, `CODEX_EFFORT=ultra`, `CODEX_SERVICE_TIER=ultrafast`, `CODEX_IGNORE_USER_CONFIG=1`) can put them in the gitignored `.env.local` file in the plugin root (see `.env.local.example`).
- **Per-run overrides**: Pass flags (`--model`, `--effort`, `--service-tier`, `--read-only`, `--ignore-user-config`) or env vars (`CODEX_MODEL`, `CODEX_EFFORT`, `CODEX_SERVICE_TIER`) only when explicitly needed.

## Step 1: Architect (Antigravity)

Before invoking Codex:
1. Inspect the relevant files and live facts yourself so the brief is grounded (never delegate blind guesswork).
2. Confirm the working directory (`--cd`) — prefer an isolated git branch or git worktree with a clean `git status` so Codex's diff is easy to audit and revert.
3. Draft a concise, bounded **Execution Brief** covering all 5 sections below:

```markdown
## Task
<1–3 sentences stating the exact problem and desired end state.>

## Allowed Files (Scope Boundary)
- <relative/path/1>
- <relative/path/2>
- <new test file if needed>

## Implementation Requirements
1. <Specific minimal change 1>
2. <Specific minimal change 2>

## Non-Goals & Anti-Over-Defense Red Lines (STRICT)
- Keep the diff minimal and idiomatic; do NOT add new state files, proof ledgers, HMAC wrappers, shadow tables, or speculative fallback layers unless explicitly requested above.
- Do NOT modify files outside the Allowed Files list without explaining why and stopping.
- Do NOT touch production hosts (no ssh/scp/curl to prod), do NOT run `git commit` or `git push`.
- Do NOT rewrite unrelated tests or reformat untouched code.

## Verification Required
- Run: `<exact targeted pytest / npm test / bash test command>`
- Before finishing, inspect your own `git status --short` and `git diff` to verify strict whitelist compliance, clean imports, and zero over-defensive bloat.
- Report: modified files, exact test pass/fail counts, and any edge cases discovered.
```

## Step 2: Execute via Codex CLI

Pipe the brief into [run-codex.sh](./scripts/run-codex.sh) via stdin (use `NotificationTimeoutSeconds: 300` on `run_command` for deep tasks):

```bash
~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh \
  --cd "/abs/path/to/repo-or-worktree" \
  --out "/tmp/codex-last-message.md" <<'EOF'
<Execution Brief>
EOF
```

Useful modes:
- **Read-only audit / self-review**: add `--read-only` (switches sandbox to `read-only`).
- **Pre-flight check (binary + login + resolved command)**: run `run-codex.sh --check`.
- **Verify command without running**: add `--dry-run`.

## Step 3: Mandatory Independent Codex Self-Review (`--read-only`)

After Step 2 finishes, **ALWAYS run a fresh ephemeral `--read-only` Codex self-review pass** (default ON in all sessions unless the user says stop) so an unbiased reviewer inspects the actual working-tree diff before Antigravity commits or deploys:

```bash
~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh \
  --read-only \
  --cd "/abs/path/to/repo-or-worktree" \
  --out "/tmp/codex-self-review.md" <<'EOF'
## Task
Perform an independent, adversarial read-only code review of the current uncommitted `git status` and `git diff` in this workspace against the goal below:
<1–2 sentence summary of task goal & invariants>

## Review Focus (Report Concrete Issues Only)
1. **Correctness & Edge Cases**: logic bugs, null/type errors, concurrency/lock bugs, subtle behavioral regressions, or missing caller/test updates.
2. **Safety & Invariants**: any weakening of fail-closed checks, auth/permission guards, schema/config compatibility (e.g. `.env` keys), or data integrity.
3. **Scope & Anti-Over-Defense**: any edits outside the intended scope, speculative fallbacks, unnecessary state files/wrappers, or dead code.
4. **Verification Gaps**: any changed behavior not covered by tests.

## Output Format (STRICT)
- Run `git status --short` and inspect `git diff` directly (do NOT edit any files).
- Classify findings strictly as `P0` (must fix: bug/breakage/security), `P1` (should fix: edge case/over-defense/missing test), or `PASS` (no P0/P1 issues found).
- For each finding, cite exact `file:line`, root cause, and the minimal fix. Do NOT suggest speculative rewrites or extra defensive layers.
EOF
```

- If self-review reports real `P0`/`P1` findings that pass Antigravity's anti-over-defense filter: run **at most 1 targeted fix pass** in `workspace-write` (or apply tiny 1–2 line fixes directly) and re-run the targeted verification suite.
- Reject any speculative or over-defensive nitpicks from self-review.

## Step 4: Final Review & Land (Antigravity)

After Codex execution **and** self-review complete, **never trust blindly**:
1. Read `/tmp/codex-last-message.md` and `/tmp/codex-self-review.md`, and run `git status --short` + `git diff --stat` + full `git diff` in the target repo.
2. Check every hunk against the **Anti-Over-Defense Checklist**:
   - Did it stay inside the Allowed Files list?
   - Any unnecessary defensive guards, new persistent files, redundant re-reads, or dead code?
   - Are all business/safety invariants preserved (fail-closed accounting, locks, backwards compatibility)?
   - Are the added tests focused, fast, and actually passing?
   - Were all valid `P0`/`P1` self-review findings resolved?
3. If anything is still bloated or off-spec, either trim it yourself (for small tweaks) or send one targeted follow-up brief to Codex.
4. Once `git diff` and verification tests pass your bar, **Antigravity** owns committing, production deployment, post-deploy verification, and pushing to GitHub/remotes.

## Failure / Quota Fallback

- If `run-codex.sh` exits non-zero due to quota exhaustion, unsupported model/tier, rate limits, or auth failure:
  1. Do NOT loop-retry.
  2. Inform the user briefly and complete the task directly with Antigravity's own tools.
  3. Remind the user they can adjust `.env.local` (or remove overrides to inherit Codex defaults) or toggle `[codex-executor](customization://codex-executor)` off until Codex quota recovers.
