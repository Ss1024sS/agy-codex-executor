---
name: codex-executor
description: >-
  Delegate read-only plan anti-hallucination reviews (--plan-review), scoped
  code implementation, refactoring, bug fixes, unit test execution, and
  mandatory independent read-only code self-reviews to local Codex CLI
  (auto-uses your Codex default model/tier or optional .env.local overrides)
  while the Antigravity host model (Gemini or Claude, e.g. Claude Opus 5.5)
  acts as Architect and Final Reviewer. Use whenever the
  codex-executor plugin is enabled for non-trivial plans, medium-to-large
  multi-file edits, complex bugfixes, or independent read-only code audits.
---

# Codex Executor Workflow (Architect, Plan Review, Executor, Code Self-Review, Antigravity Review & Land)

This skill standardizes how Antigravity pairs with local `codex-cli` in a **5-step collaboration loop** by default across all sessions (unless the user explicitly says to stop), while Antigravity retains full control over architecture, minimalism, safety, and deployment.

## Host-Model Agnostic Roles (Gemini = Claude)

- "Antigravity" in this skill means **the host model the user selected for the session** — Gemini or Claude (e.g. Claude Opus 5.5 / Sonnet); in Orchestrator mode it means the **Planner** model, which keeps ownership of calling Codex and final review. Switching the host model does **not** change the roles: the host model is always Architect + Final Reviewer + Lander; Codex CLI is always Plan Reviewer + Scoped Executor + Code Self-Reviewer.
- A Claude host must run the same 5 steps and the same `run-codex.sh` commands as a Gemini host. Do not skip `--plan-review` or `--read-only` because the host model is "strong enough", and do not replace the Codex passes with host-model subagents; if Codex is unavailable, follow the Failure / Quota Fallback below.
- All templates, red lines, `.env.local` overrides, and the quota fallback below apply identically to every host model.

## Default Runtime

- Helper script: [run-codex.sh](./scripts/run-codex.sh)
- **Out-of-the-box adaptive defaults**: When no overrides are configured, `run-codex.sh` automatically inherits the user's own local Codex CLI defaults (`~/.codex/config.toml` and account default model/effort/speed tier), keeping only the safety flags (`approval_policy="never"`, `-s workspace-write|read-only`, `--ephemeral`).
- **Optional persistent local overrides**: Users who want to pin specific models/efforts/tiers can put them in the gitignored `.env.local` file in the plugin root (see `.env.local.example`):
  - Executor & code self-review: `CODEX_MODEL`, `CODEX_EFFORT`, `CODEX_SERVICE_TIER`, `CODEX_IGNORE_USER_CONFIG`.
  - Plan review (`--plan-review`): `CODEX_PLAN_REVIEW_MODEL`, `CODEX_PLAN_REVIEW_EFFORT`, `CODEX_PLAN_REVIEW_SERVICE_TIER` (for example `CODEX_PLAN_REVIEW_MODEL=gpt-6.3-astra`, `CODEX_PLAN_REVIEW_EFFORT=medium`, `CODEX_PLAN_REVIEW_SERVICE_TIER=` with fast OFF; leave unset to fall back to `CODEX_MODEL` / `CODEX_EFFORT` or Codex CLI defaults).
- **Per-run overrides**: Pass flags (`--plan-review`, `--read-only`, `--supa`, `--persistent`, `--model`, `--effort`, `--service-tier`, `--ignore-user-config`) or env vars only when explicitly needed. Keep `--supa` / `--persistent` strictly on-demand for heavy long-running tasks (do not set as default, to avoid burning quota on small edits/reviews).

## Step 1: Architect (Antigravity)

Before invoking Codex:
1. Inspect the relevant files and live facts yourself so the plan/brief is grounded (never delegate blind guesswork).
2. Confirm the working directory (`--cd`) — prefer an isolated git branch or git worktree with a clean `git status` so Codex's diff is easy to audit and revert.
3. For any non-trivial design, performance blueprint, schema/migration change, or complex bugfix, write the draft plan first and run **Step 2 (`--plan-review`)** before coding.
4. Draft a concise, bounded **Execution Brief** covering all 5 sections below:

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

## Step 2: Mandatory Independent Plan Review (`--plan-review`)

Whenever a non-trivial plan, architectural proposal, performance blueprint, or complex bugfix strategy is drafted, **ALWAYS run a fresh ephemeral `--plan-review` pass BEFORE modifying code or presenting the final plan for sign-off** (skip only for tiny obvious tweaks without a planning stage, or if the user explicitly asks to skip):

```bash
~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh \
  --plan-review \
  --cd "/abs/path/to/repo-or-worktree" \
  --out "/tmp/codex-plan-review.md" <<'EOF'
## Task
Perform an independent, adversarial read-only audit of the draft plan below against the actual source code, schemas, tests, and receipts in this workspace. Do NOT edit any files.

## Draft Plan
<Paste draft plan or absolute path to plan artifact>

## Audit Focus (Report Concrete Evidence Only)
1. **Hallucination & Fact Check**: Verify every cited `file:line`, DB column/index type, API route/parameter, caller path, and historical receipt against actual code. Flag every mismatch or unverified claim.
2. **Feasibility & Hidden Risks**: Identify edge cases, business invariants, concurrency/transaction boundaries, backwards-compatibility breaks, or silent behavioral changes missed by the plan.
3. **Data & Gain Calibration**: Check arithmetic, baselines, and Amdahl's Law ceilings (`Smax = T / (T - t)`). Reject uncalibrated multipliers or apples-to-oranges comparisons.
4. **Minimal Verifiable Slices**: Recommend the smallest independently verifiable steps and concrete equivalence/acceptance criteria.

## Output Format (STRICT)
- Verdict: `PASS` or `REVISE`.
- Structured tables/lists for: (1) Hallucinations & Factual Deviations (`file:line`), (2) Feasibility & Hidden Risks, (3) Calibrated Metrics/Multipliers, (4) Concrete Revisions Required.
EOF
```

- Revise the plan with every valid correction from `/tmp/codex-plan-review.md` before presenting it to the user or proceeding to Step 3.

## Step 3: Execute via Codex CLI

Pipe the brief into [run-codex.sh](./scripts/run-codex.sh) via stdin (use `NotificationTimeoutSeconds: 300` on `run_command` for deep tasks):

```bash
~/.gemini/config/plugins/codex-executor/skills/codex-executor/scripts/run-codex.sh \
  --cd "/abs/path/to/repo-or-worktree" \
  --out "/tmp/codex-last-message.md" <<'EOF'
<Execution Brief>
EOF
```

Useful modes:
- **Plan anti-hallucination review**: add `--plan-review` (strictly `read-only` sandbox + uses `CODEX_PLAN_REVIEW_*` overrides from `.env.local` if set).
- **Read-only code audit / self-review**: add `--read-only` (switches sandbox to `read-only`).
- **Supa Work Mode (`supa工作模式`, strongest on-demand tier — fast OFF)**:
  - Plan review: `run-codex.sh --plan-review --supa` → `gpt-6.3-astra` + `high` + standard speed.
  - Execution: `run-codex.sh --supa` → `gpt-6.3-astra` + `persistent` + standard speed.
  - Code self-review: `run-codex.sh --read-only --supa` → `gpt-6.3-astra` + `high` + standard speed.
- **On-demand persistent mode (direct)**: add `--persistent` (switches to `gpt-6.3-astra` + `persistent` with standard speed / fast OFF; avoid on routine small edits or short reviews).
- **Pre-flight check (binary + login + resolved exec & plan-review commands)**: run `run-codex.sh --check`.
- **Verify command without running**: add `--dry-run`.

## Step 4: Mandatory Independent Codex Code Self-Review (`--read-only`)

After Step 3 finishes, **ALWAYS run a fresh ephemeral `--read-only` Codex self-review pass** (default ON in all sessions unless the user says stop) so an unbiased reviewer inspects the actual working-tree diff before Antigravity commits or deploys:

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

## Step 5: Final Review & Land (Antigravity)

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
