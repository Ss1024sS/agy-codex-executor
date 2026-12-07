#!/usr/bin/env bash
set -Eeuo pipefail

MODEL="${CODEX_MODEL:-gpt-6.2-sol}"
EFFORT="${CODEX_EFFORT:-ultra}"
SERVICE_TIER="${CODEX_SERVICE_TIER:-ultrafast}"
SANDBOX="${CODEX_SANDBOX:-workspace-write}"
WORKDIR="${PWD}"
OUT_FILE=""
DRY_RUN=0
EXTRA_DIRS=()

usage() {
  cat <<'EOF'
Usage: run-codex.sh [options] < brief.md
  --cd <dir>          Working directory / git worktree (default: PWD)
  --model <slug>      Codex model (default: $CODEX_MODEL or gpt-6.2-sol)
  --effort <level>       Reasoning effort: low|medium|high|xhigh|max|ultra (default: $CODEX_EFFORT or ultra)
  --service-tier <tier>  Speed tier: ultrafast|fast|standard|flex (default: $CODEX_SERVICE_TIER or ultrafast)
  --read-only            Use read-only sandbox instead of workspace-write
  --sandbox <mode>    Explicit sandbox mode: read-only|workspace-write
  --add-dir <dir>     Additional writable directory (repeatable)
  --out <file>        Save final assistant message to file (-o)
  --dry-run           Print resolved command without executing
  -h, --help          Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --cd) WORKDIR="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --effort) EFFORT="$2"; shift 2 ;;
    --service-tier) SERVICE_TIER="$2"; shift 2 ;;
    --read-only) SANDBOX="read-only"; shift ;;
    --sandbox)
      case "$2" in
        read-only|workspace-write) SANDBOX="$2" ;;
        *) echo "run-codex: refusing unsupported sandbox '$2' (only read-only or workspace-write allowed)" >&2; exit 2 ;;
      esac
      shift 2
      ;;
    --add-dir) EXTRA_DIRS+=("$2"); shift 2 ;;
    --out) OUT_FILE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "run-codex: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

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
  echo "run-codex: codex CLI not found in ChatGPT.app, PATH, or ~/.nvm" >&2
  exit 127
fi

if [ ! -d "$WORKDIR" ]; then
  echo "run-codex: workdir does not exist: $WORKDIR" >&2
  exit 2
fi

CMD=(
  "$CODEX_BIN" exec
  --ignore-user-config
  -m "$MODEL"
  -c "model_reasoning_effort=\"$EFFORT\""
  -c "service_tier=\"$SERVICE_TIER\""
  -c 'approval_policy="never"'
  -s "$SANDBOX"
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

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'DRY_RUN: '
  printf '%q ' "${CMD[@]}"
  printf '\n'
  exit 0
fi

exec "${CMD[@]}"
