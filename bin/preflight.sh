#!/usr/bin/env bash
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

arm_list=$(arm_names | tr '\n' '|')
arm_list=${arm_list%|}
usage() { echo "usage: preflight.sh [--results DIR] [--fixed-plan PATH] <arm dir> <$arm_list>" >&2; exit 2; }

planner_effort=${PLANNER_EFFORT:-high}
case "$planner_effort" in
  low|medium|high) ;;
  *) echo "PLANNER_EFFORT must be low, medium or high" >&2; exit 2 ;;
esac

results="$kit/results"
fixed_plan_arg=""
while [ $# -gt 0 ]; do
  case "$1" in
    --results)
      [ $# -ge 2 ] || usage
      mkdir -p "$2" || usage
      results=$(cd "$2" && pwd -P)
      shift 2
      ;;
    --fixed-plan)
      [ $# -ge 2 ] || usage
      fixed_plan_arg="$2"
      shift 2
      ;;
    *) break ;;
  esac
done

[ $# -eq 2 ] || usage
arm_input=$1
label=$2
[ -d "$arm_input" ] || usage
entry_for "$label" > /dev/null || usage

arm=$(cd "$arm_input" && pwd -P)
fail=0

fixed_plan_src=""
fixed_plan_rel=""
fixed_plan_dest=""
if [ -n "$fixed_plan_arg" ]; then
  fixed_plan_src=$(resolve_plan "$fixed_plan_arg") || { echo "preflight: --fixed-plan must be a file inside the benchmark: $fixed_plan_arg" >&2; exit 2; }
  fixed_plan_rel=$(plan_rel "$fixed_plan_src")
  fixed_plan_dest=$(fixed_plan_copy "$arm")
  arm_top=$(git -C "$arm" rev-parse --show-toplevel 2>/dev/null || true)
  case "$fixed_plan_dest" in
    "$kit"/*) echo "preflight: the fixed plan copy would sit inside the kit: $fixed_plan_dest" >&2; exit 1 ;;
    "$arm"/*) echo "preflight: the fixed plan copy would sit inside the arm: $fixed_plan_dest" >&2; exit 1 ;;
  esac
  if [ -n "$arm_top" ]; then
    case "$fixed_plan_dest" in
      "$arm_top"/*) echo "preflight: the fixed plan copy would sit inside the arm's git tree: $fixed_plan_dest" >&2; exit 1 ;;
    esac
  fi
fi

pass() { printf '%s: ok\n' "$1"; }
fail_check() { printf '%s: FAIL (%s)\n' "$1" "$2"; fail=1; }

ref_parent=""
ref_arm=""
# shellcheck disable=SC2329
cleanup() {
  remove_arm "$ref_arm"
  if [ -n "$ref_parent" ] && [ -d "$ref_parent" ]; then
    rmdir "$ref_parent" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

cd "$arm" || exit 1

if [ -f "$arm/.git/kit-arm" ]; then
  pass kit-arm
else
  fail_check kit-arm "missing .git/kit-arm"
fi

ref_parent=$(mktemp -d "${TMPDIR:-/tmp}/preflight-ref.XXXXXX")
ref_arm=$(new_arm "$ref_parent")
arm_head=$(git rev-parse HEAD 2>/dev/null || true)
ref_head=""
if [ -n "$ref_arm" ] && [ -d "$ref_arm" ]; then
  ref_head=$(git -C "$ref_arm" rev-parse HEAD 2>/dev/null || true)
fi
cleanup
ref_parent=""
ref_arm=""

if [ -n "$arm_head" ] && [ "$arm_head" = "$ref_head" ]; then
  pass head
else
  fail_check head "expected $ref_head, got $arm_head"
fi

dirty=$(git status --porcelain 2>/dev/null || echo "error")
if [ -z "$dirty" ]; then
  pass clean
else
  fail_check clean "working tree not clean"
fi

if [ ! -e "$arm/.gitnexus" ]; then
  pass no-gitnexus
else
  fail_check no-gitnexus "remove .gitnexus or index both arms"
fi

entry=$(entry_for "$label")
IFS=: read -r harness model _ <<< "$entry"
chainfile=$(arm_field "$label" chain)
builder=$(arm_field "$label" builder)

if [ "$builder" = "claude" ]; then
  route_out=$(env BUILDER=claude "$AGENT_ROUTE_BIN" review 2>&1)
  if [ "$route_out" = "claude env" ]; then
    pass route
  else
    fail_check route "expected claude env, got $route_out"
  fi
else
  route_out=$(env -u BUILDER "$AGENT_ROUTE_BIN" review 2>&1)
  if [ "$route_out" = "codex" ]; then
    pass route
  else
    fail_check route "expected codex, got $route_out"
  fi
fi

case "$harness" in
  agy|codex)
    chain_out=$(env REVIEW_CHAIN_FILE="$chainfile" "$REVIEW_CHAIN_BIN" chain plan 2>&1)
    if [ "$chain_out" = "$entry" ]; then
      pass chain
    else
      fail_check chain "expected $entry, got $chain_out"
    fi
    ;;
  claude)
    fallback_out=$(env REVIEW_CHAIN_FILE="$chainfile" "$REVIEW_CHAIN_BIN" entry plan fallback 2>&1)
    if [ "$fallback_out" = "$entry" ]; then
      pass fallback
    else
      fail_check fallback "expected $entry, got $fallback_out"
    fi
    ;;
esac

case "$harness" in
  agy)
    if [ "${PREFLIGHT_SKIP_MODELS:-0}" = "1" ]; then
      printf '%s-model: skipped\n' "$label"
    elif agy models 2>/dev/null | awk -v m="$model" 'index($0, m) == 1 { ok=1; exit } END { exit !ok }'; then
      pass "${label}-model"
    else
      fail_check "${label}-model" "$model not listed by agy models"
    fi
    ;;
  codex)
    if [ "${PREFLIGHT_SKIP_MODELS:-0}" = "1" ]; then
      printf '%s-model: skipped\n' "$label"
    elif [ ! -f "$HOME/.codex/models_cache.json" ]; then
      fail_check "${label}-model" "codex model cache missing, run codex once or set PREFLIGHT_SKIP_MODELS=1"
    elif jq -r '.. | objects | select(has("slug")) | .slug' "$HOME/.codex/models_cache.json" 2>/dev/null | grep -qxF "$model"; then
      pass "${label}-model"
    else
      fail_check "${label}-model" "$model not listed in $HOME/.codex/models_cache.json"
    fi
    ;;
esac

if [ "$builder" = "claude" ]; then
  builder_prefix="BUILDER=claude"
  builder_out=$(env BUILDER=claude "$AGENT_ROUTE_BIN" build 2>&1)
else
  builder_prefix="env -u BUILDER"
  builder_out=$(env -u BUILDER "$AGENT_ROUTE_BIN" build 2>&1)
fi
printf 'builder: %s\n' "$builder_out"
launch=$(printf 'cd %s && %s REVIEW_CHAIN_FILE=%s claude --agent AutoAgent --model opus --effort %s' "$arm" "$builder_prefix" "$chainfile" "$planner_effort")

printf 'planner_effort: %s\n' "$planner_effort"

if [ "$fail" -eq 0 ]; then
  mkdir -p "$results/effort"
  printf '%s\n' "$planner_effort" > "$results/effort/$(basename "$arm").requested"
  rm -f -- "$results/effort/$(basename "$arm").mode"
  if [ -n "$fixed_plan_rel" ]; then
    mkdir -p "$(dirname "$fixed_plan_dest")"
    cp "$fixed_plan_src" "$fixed_plan_dest"
    printf 'mode=fixed-plan\nfixed_plan=%s\n' "$fixed_plan_rel" > "$results/effort/$(basename "$arm").mode"
  fi
fi

printf 'LAUNCH=%s\n' "$launch"

if [ "$fail" -eq 0 ] && [ -n "$fixed_plan_rel" ]; then
  request_text=$(cat "$bench/request/goal-request-fixed.md")
  printf 'REQUEST_BEGIN\n%s\nREQUEST_END\n' "${request_text//"{{PLAN_PATH}}"/$fixed_plan_dest}"
fi

if [ -n "${BUILDER:-}" ]; then
  printf 'WARN: this shell exports BUILDER=%s; launch from a shell without it\n' "$BUILDER"
fi

exit "$fail"
