#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
ENV_LOCAL_FILE="${CODEX_EXECUTOR_ENV_FILE:-$PLUGIN_ROOT/.env.local}"

# Load optional gitignored .env.local overrides (only allowlisted keys; caller env takes precedence)
if [ -f "$ENV_LOCAL_FILE" ] && [ -r "$ENV_LOCAL_FILE" ]; then
  while IFS= read -r raw_line || [ -n "$raw_line" ]; do
    raw_line="${raw_line%$'\r'}"
    line="${raw_line#"${raw_line%%[![:space:]]*}"}"
    [ -z "$line" ] && continue
    case "$line" in \#*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    key="${line%%=*}"
    val="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    val="${val#"${val%%[![:space:]]*}"}"
    val="${val%"${val##*[![:space:]]}"}"
    case "$val" in
      \"*\") val="${val#\"}"; val="${val%\"}" ;;
      \'*\') val="${val#\'}"; val="${val%\'}" ;;
    esac
    case "$key" in
      CODEX_BIN)                      if [ -z "${CODEX_BIN+x}" ]; then CODEX_BIN="$val"; fi ;;
      CODEX_MODEL)                    if [ -z "${CODEX_MODEL+x}" ]; then CODEX_MODEL="$val"; fi ;;
      CODEX_EFFORT)                   if [ -z "${CODEX_EFFORT+x}" ]; then CODEX_EFFORT="$val"; fi ;;
      CODEX_SERVICE_TIER)             if [ -z "${CODEX_SERVICE_TIER+x}" ]; then CODEX_SERVICE_TIER="$val"; fi ;;
      CODEX_PLAN_REVIEW_MODEL)        if [ -z "${CODEX_PLAN_REVIEW_MODEL+x}" ]; then CODEX_PLAN_REVIEW_MODEL="$val"; fi ;;
      CODEX_PLAN_REVIEW_EFFORT)       if [ -z "${CODEX_PLAN_REVIEW_EFFORT+x}" ]; then CODEX_PLAN_REVIEW_EFFORT="$val"; fi ;;
      CODEX_PLAN_REVIEW_SERVICE_TIER) if [ -z "${CODEX_PLAN_REVIEW_SERVICE_TIER+x}" ]; then CODEX_PLAN_REVIEW_SERVICE_TIER="$val"; fi ;;
      CODEX_SANDBOX)                  if [ -z "${CODEX_SANDBOX+x}" ]; then CODEX_SANDBOX="$val"; fi ;;
      CODEX_IGNORE_USER_CONFIG)       if [ -z "${CODEX_IGNORE_USER_CONFIG+x}" ]; then CODEX_IGNORE_USER_CONFIG="$val"; fi ;;
    esac
  done < "$ENV_LOCAL_FILE"
fi

# Empty means inherit user's own Codex CLI default (~/.codex/config.toml / account default)
CLI_MODEL=""
CLI_MODEL_SET=0
CLI_EFFORT=""
CLI_EFFORT_SET=0
CLI_SERVICE_TIER=""
CLI_SERVICE_TIER_SET=0
SANDBOX="${CODEX_SANDBOX:-workspace-write}"
EXPLICIT_SANDBOX=""
PLAN_REVIEW_MODE=0
PERSISTENT_MODE=0
SUPA_MODE=0
IGNORE_USER_CONFIG="${CODEX_IGNORE_USER_CONFIG:-0}"
WORKDIR="${PWD}"
OUT_FILE=""
DRY_RUN=0
CHECK_MODE=0
EXTRA_DIRS=()

usage() {
  cat <<'EOF'
Usage: run-codex.sh [options] < brief.md
  --cd <dir>              Working directory / git worktree (default: PWD)
  --plan-review           Read-only plan audit preset (checks hallucinations, feasibility & data accuracy;
                          uses $CODEX_PLAN_REVIEW_MODEL / $CODEX_PLAN_REVIEW_EFFORT / $CODEX_PLAN_REVIEW_SERVICE_TIER
                          from env or .env.local when set, otherwise falls back to executor/default Codex settings)
  --model <slug>          Override Codex model (default: inherit user's Codex CLI config, or $CODEX_MODEL / .env.local)
  --effort <level>        Override reasoning effort: low|medium|high|xhigh|max|ultra|persistent (default: inherit, or $CODEX_EFFORT)
  --supa                  On-demand Supa Work Mode (strongest tier, standard speed / fast OFF):
                            • with --plan-review or --read-only: gpt-6.3-astra + effort=high
                            • for execution (default):           gpt-6.3-astra + effort=persistent
  --persistent            On-demand long-running mode: switches to gpt-6.3-astra + effort=persistent + standard speed (fast OFF) unless overridden
  --service-tier <tier>   Override speed tier: fast|standard|flex|ultrafast (default: inherit, or $CODEX_SERVICE_TIER; gpt-6.3-astra uses fast/standard)
  --ignore-user-config    Pass --ignore-user-config to codex exec (or CODEX_IGNORE_USER_CONFIG=1)
  --use-user-config       Use ~/.codex/config.toml defaults (default)
  --read-only             Use read-only sandbox instead of workspace-write
  --sandbox <mode>        Explicit sandbox mode: read-only|workspace-write
  --add-dir <dir>         Additional writable directory (repeatable)
  --out <file>            Save final assistant message to file (-o)
  --check                 Verify Codex CLI installation, login status, and resolved command(s) without running
  --dry-run               Print resolved command without executing
  -h, --help              Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --cd) WORKDIR="$2"; shift 2 ;;
    --plan-review) PLAN_REVIEW_MODE=1; shift ;;
    --model) CLI_MODEL="$2"; CLI_MODEL_SET=1; shift 2 ;;
    --effort) CLI_EFFORT="$2"; CLI_EFFORT_SET=1; shift 2 ;;
    --supa) SUPA_MODE=1; shift ;;
    --persistent) PERSISTENT_MODE=1; shift ;;
    --service-tier) CLI_SERVICE_TIER="$2"; CLI_SERVICE_TIER_SET=1; shift 2 ;;
    --ignore-user-config) IGNORE_USER_CONFIG="1"; shift ;;
    --use-user-config) IGNORE_USER_CONFIG="0"; shift ;;
    --read-only) SANDBOX="read-only"; EXPLICIT_SANDBOX="read-only"; shift ;;
    --sandbox)
      case "$2" in
        read-only|workspace-write) SANDBOX="$2"; EXPLICIT_SANDBOX="$2" ;;
        *) echo "run-codex: refusing unsupported sandbox '$2' (only read-only or workspace-write allowed)" >&2; exit 2 ;;
      esac
      shift 2
      ;;
    --add-dir) EXTRA_DIRS+=("$2"); shift 2 ;;
    --out) OUT_FILE="$2"; shift 2 ;;
    --check) CHECK_MODE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "run-codex: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

if [ "$PLAN_REVIEW_MODE" -eq 1 ]; then
  if [ "$EXPLICIT_SANDBOX" = "workspace-write" ]; then
    echo "run-codex: --plan-review is strictly read-only and cannot be combined with --sandbox workspace-write" >&2
    exit 2
  fi
  SANDBOX="read-only"
fi

if [ "$SUPA_MODE" -eq 1 ]; then
  if [ "$CLI_MODEL_SET" -eq 0 ]; then CLI_MODEL="gpt-6.3-astra"; CLI_MODEL_SET=1; fi
  if [ "$CLI_SERVICE_TIER_SET" -eq 0 ]; then CLI_SERVICE_TIER=""; CLI_SERVICE_TIER_SET=1; fi
  if [ "$CLI_EFFORT_SET" -eq 0 ]; then
    if [ "$PLAN_REVIEW_MODE" -eq 1 ] || [ "$SANDBOX" = "read-only" ]; then
      CLI_EFFORT="high"
    else
      CLI_EFFORT="persistent"
    fi
    CLI_EFFORT_SET=1
  fi
fi

if [ "$PERSISTENT_MODE" -eq 1 ]; then
  if [ "$CLI_EFFORT_SET" -eq 0 ]; then CLI_EFFORT="persistent"; CLI_EFFORT_SET=1; fi
  if [ "$CLI_MODEL_SET" -eq 0 ]; then CLI_MODEL="gpt-6.3-astra"; CLI_MODEL_SET=1; fi
  if [ "$CLI_SERVICE_TIER_SET" -eq 0 ]; then CLI_SERVICE_TIER=""; CLI_SERVICE_TIER_SET=1; fi
fi

resolve_model() {
  local mode="$1"
  if [ "$CLI_MODEL_SET" -eq 1 ]; then
    printf '%s' "$CLI_MODEL"
  elif [ "$mode" = "plan-review" ] && [ -n "${CODEX_PLAN_REVIEW_MODEL+x}" ]; then
    printf '%s' "$CODEX_PLAN_REVIEW_MODEL"
  else
    printf '%s' "${CODEX_MODEL:-}"
  fi
}

resolve_effort() {
  local mode="$1"
  if [ "$CLI_EFFORT_SET" -eq 1 ]; then
    printf '%s' "$CLI_EFFORT"
  elif [ "$mode" = "plan-review" ] && [ -n "${CODEX_PLAN_REVIEW_EFFORT+x}" ]; then
    printf '%s' "$CODEX_PLAN_REVIEW_EFFORT"
  else
    printf '%s' "${CODEX_EFFORT:-}"
  fi
}

resolve_service_tier() {
  local mode="$1"
  if [ "$CLI_SERVICE_TIER_SET" -eq 1 ]; then
    printf '%s' "$CLI_SERVICE_TIER"
  elif [ "$mode" = "plan-review" ] && [ -n "${CODEX_PLAN_REVIEW_SERVICE_TIER+x}" ]; then
    printf '%s' "$CODEX_PLAN_REVIEW_SERVICE_TIER"
  else
    printf '%s' "${CODEX_SERVICE_TIER:-}"
  fi
}

CODEX_BIN="${CODEX_BIN:-}"
if [ -z "$CODEX_BIN" ]; then
  for candidate in \
    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex" \
    "$(command -v codex 2>/dev/null || true)" \
    "$HOME"/.nvm/versions/node/*/bin/codex \
    /opt/homebrew/bin/codex \
    /usr/local/bin/codex; do
    if [ -n "$candidate" ] && [ -x "$candidate" ]; then
      CODEX_BIN="$candidate"
      break
    fi
  done
fi
if [ -z "$CODEX_BIN" ] || [ ! -x "$CODEX_BIN" ]; then
  echo "run-codex: codex CLI not found in ChatGPT.app, PATH, ~/.nvm, or Homebrew" >&2
  exit 127
fi

if [ ! -d "$WORKDIR" ]; then
  echo "run-codex: workdir does not exist: $WORKDIR" >&2
  exit 2
fi

build_cmd() {
  local mode="$1"
  local sandbox_mode="$2"
  local model effort tier
  model="$(resolve_model "$mode")"
  effort="$(resolve_effort "$mode")"
  tier="$(resolve_service_tier "$mode")"

  CMD=("$CODEX_BIN" exec)
  if [ "$IGNORE_USER_CONFIG" = "1" ] || [ "$IGNORE_USER_CONFIG" = "true" ]; then
    CMD+=(--ignore-user-config)
  fi
  if [ -n "$model" ]; then
    CMD+=(-m "$model")
  fi
  if [ -n "$effort" ]; then
    CMD+=(-c "model_reasoning_effort=\"$effort\"")
  fi
  if [ -n "$tier" ]; then
    CMD+=(-c "service_tier=\"$tier\"")
  fi
  CMD+=(
    -c 'approval_policy="never"'
    -s "$sandbox_mode"
    -C "$WORKDIR"
    --ephemeral
    --color never
  )

  if [ "${#EXTRA_DIRS[@]}" -gt 0 ]; then
    for d in "${EXTRA_DIRS[@]}"; do
      CMD+=(--add-dir "$d")
    done
  fi

  if [ -n "$OUT_FILE" ]; then
    mkdir -p "$(dirname "$OUT_FILE")"
    CMD+=(-o "$OUT_FILE")
  fi

  CMD+=(-)
}

ACTIVE_MODE="exec"
if [ "$PLAN_REVIEW_MODE" -eq 1 ]; then
  ACTIVE_MODE="plan-review"
fi
build_cmd "$ACTIVE_MODE" "$SANDBOX"

if [ "$CHECK_MODE" -eq 1 ]; then
  echo "CODEX_BIN=$CODEX_BIN"
  echo "CODEX_VERSION=$("$CODEX_BIN" --version 2>&1 || true)"
  if [ -f "$ENV_LOCAL_FILE" ]; then
    echo "ENV_LOCAL=$ENV_LOCAL_FILE (loaded)"
  else
    echo "ENV_LOCAL=none (inheriting user's ~/.codex/config.toml / account defaults)"
  fi
  if login_out="$("$CODEX_BIN" login status 2>&1)"; then
    echo "LOGIN_STATUS=$login_out"
  else
    echo "LOGIN_STATUS=NOT_LOGGED_IN ($login_out)" >&2
    exit 1
  fi
  printf 'RESOLVED_CMD='
  printf '%q ' "${CMD[@]}"
  printf '\n'
  if [ "$PLAN_REVIEW_MODE" -eq 0 ]; then
    build_cmd "plan-review" "read-only"
    printf 'PLAN_REVIEW_CMD='
    printf '%q ' "${CMD[@]}"
    printf '\n'
  fi
  exit 0
fi

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'DRY_RUN: '
  printf '%q ' "${CMD[@]}"
  printf '\n'
  exit 0
fi

exec "${CMD[@]}"
