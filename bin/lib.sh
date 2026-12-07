# shellcheck shell=bash
# shellcheck disable=SC2034
kit=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck disable=SC2034
BENCH=${BENCH:-plan-review}
# shellcheck disable=SC2034
bench=$kit/benchmarks/$BENCH
# shellcheck disable=SC2034
ARMS_FILE=${ARMS_FILE:-$kit/config/arms.tsv}
# shellcheck disable=SC2034
REVIEW_RUNNER=${REVIEW_RUNNER:-$HOME/.claude/bin/agent-review.sh}
# shellcheck disable=SC2034
REVIEW_BRIEF_DIR=${REVIEW_BRIEF_DIR:-$HOME/.claude/skills/external-agent-review}
# shellcheck disable=SC2034
REVIEW_CHAIN_BIN=${REVIEW_CHAIN_BIN:-$HOME/.claude/bin/review-chain}
# shellcheck disable=SC2034
AGENT_ROUTE_BIN=${AGENT_ROUTE_BIN:-$HOME/.claude/bin/agent-route.sh}
# shellcheck disable=SC2034
ARM_PARENT=${ARM_PARENT:-$HOME/ab-review-arms}
# shellcheck disable=SC2034
RUN_TIMEOUT=${RUN_TIMEOUT:-1800}

arm_names() {
  awk -F'\t' 'NR > 1 && $1 != "" { print $1 }' "$ARMS_FILE"
}

arm_field() {
  local arm=$1 field=$2 col val
  case "$field" in
    entry) col=2 ;;
    builder) col=3 ;;
    chain) col=4 ;;
    *) return 1 ;;
  esac
  val=$(awk -F'\t' -v arm="$arm" -v col="$col" 'NR > 1 && $1 == arm { print $col; found = 1; exit } END { if (!found) exit 1 }' "$ARMS_FILE") || return 1
  if [ "$field" = "chain" ]; then
    case "$val" in
      /*) printf '%s\n' "$val" ;;
      *) printf '%s/%s\n' "$kit" "$val" ;;
    esac
  else
    printf '%s\n' "$val"
  fi
}

entry_for() {
  local val env_name override=""
  val=$(arm_field "$1" entry) || return 1
  env_name="$(printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_')_ENTRY"
  case "$env_name" in
    *[!A-Z0-9_]*|[0-9]*|"") ;;
    *) override=${!env_name:-} ;;
  esac
  if [ -n "$override" ]; then
    printf '%s\n' "$override"
  else
    printf '%s\n' "$val"
  fi
}

chain_line_for() {
  local harness model effort
  IFS=: read -r harness model effort <<< "$1"
  if [ "$harness" = claude ]; then
    printf '%s %s:%s (in-family)\n' "$harness" "$model" "$effort"
  else
    printf '%s %s:%s\n' "$harness" "$model" "$effort"
  fi
}

extract_json() {
  local fenced
  fenced=$(awk '/^```/ { if (inside) exit; inside = 1; next } inside { print }' "$1")
  if [ -n "$fenced" ]; then printf '%s\n' "$fenced"; else cat "$1"; fi
}

valid_verdict() {
  jq -e '(.verdict | IN("approve", "needs-attention")) and (.findings | type == "array")' "$1" > /dev/null 2>&1
}

resolve_plan() {
  local candidate dir
  case "$1" in
    /*) candidate=$1 ;;
    *)
      if [ -f "$bench/$1" ]; then
        candidate=$bench/$1
      elif [ -f "$kit/$1" ]; then
        candidate=$kit/$1
      else
        candidate=$PWD/$1
      fi
      ;;
  esac
  [ -f "$candidate" ] || return 1
  dir=$(cd "$(dirname "$candidate")" && pwd -P) || return 1
  candidate=$dir/$(basename "$candidate")
  case "$candidate" in
    "$bench"/*) printf '%s\n' "$candidate" ;;
    *) return 1 ;;
  esac
}

plan_rel() {
  printf '%s\n' "${1#"$bench"/}"
}

bug_numbers() {
  awk -v mode="$1" -v plan="${2:-plans/replay-plan.md}" '
    /^## Bug [0-9]+ - / { current = $3; order[++count] = current; next }
    /^## / { current = ""; next }
    current != "" && /^Scope:[ ]*full-runs-only[ ]*$/ { fullonly[current] = 1 }
    current != "" && /^Replay plans:/ {
      listed = $0
      sub(/^Replay plans:[ ]*/, "", listed)
      gsub(/,/, " ", listed)
      replayplans[current] = " " listed " "
    }
    END {
      printf "["
      sep = ""
      for (i = 1; i <= count; i++) {
        if (mode == "replay" && (order[i] in fullonly) && index(replayplans[order[i]], " " plan " ") == 0) continue
        printf "%s%s", sep, order[i]
        sep = ","
      }
      printf "]\n"
    }
  ' "$bench/oracle/answer-key.md"
}

valid_grade() {
  jq -e --argjson ns "$(bug_numbers "${2:-full}" "${3:-}")" '. as $g | ($ns | map("bug\(.)") | all(. as $k | $g[$k] | IN("hit", "partial", "miss"))) and ($ns | map("bug\(.)_severity") | all(. as $k | $g[$k] | IN("critical", "high", "medium", "low", "none"))) and ($g.valid_other | type == "number") and ($g.noise | type == "number") and ($g.wrong | type == "number") and ($g.decoy_claims | type == "array" and all(type == "string")) and ($g.decoy_questions | type == "array" and all(type == "string"))' "$1" > /dev/null 2>&1
}

valid_plan_grade() {
  jq -e --argjson ns "$(bug_numbers "${2:-full}")" '. as $g | $ns | map("bug\(.)_handled") | all(. as $k | $g[$k] | type == "boolean")' "$1" > /dev/null 2>&1
}

trailer_value() {
  sed -n "s/^$1=//p" "$2" 2>/dev/null | tail -1
}

new_arm() {
  local dest
  dest="$1/orderdesk-$(openssl rand -hex 3)"
  "$kit/bin/make-arm.sh" "$dest" | sed -n 's/^ARM=//p'
}

fixed_plan_copy() {
  printf '%s/.ab-plans/%s.md\n' "$(dirname "$1")" "$(basename "$1")"
}

remove_arm() {
  local plans
  if [ -n "${1:-}" ] && [ -f "$1/.git/kit-arm" ]; then
    plans=$(dirname "$1")/.ab-plans
    rm -f -- "$(fixed_plan_copy "$1")"
    rmdir "$plans" 2>/dev/null || true
    rm -rf -- "$1"
  fi
  return 0
}

run_with_timeout() {
  local limit=$1 input=$2 log=$3 pid waited=0
  shift 3
  set -m
  "$@" < "$input" > "$log" 2>&1 &
  pid=$!
  set +m
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$limit" ]; then
      kill -TERM -- "-$pid" 2>/dev/null
      sleep 2
      kill -KILL -- "-$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 124
    fi
    sleep 2
    waited=$((waited + 2))
  done
  wait "$pid"
}
