#!/usr/bin/env bash
set -uo pipefail

usage() { echo "usage: agent-quota.sh pick [--snapshot <json file>] [--skip <entry>[,<entry>...]] <harness>:<model>:<effort>[,<entry>...] | agent-quota.sh quota-error <file>... | agent-quota.sh unavailable-error <file>... | agent-quota.sh agy-model-check <model> <effort> (harness codex|agy|opencode|claude, effort low|medium|high|xhigh|max)" >&2; exit 2; }

entry_re='^(codex|agy|opencode|claude):[A-Za-z0-9._-]+:(low|medium|high|xhigh|max)$'
quota_re='usage limit|usage_limit|rate limit|rate_limit|too many requests|(^|[^0-9A-Za-z_-])429([^0-9A-Za-z_-]|$)|RESOURCE_EXHAUSTED|insufficient_quota|quota exceeded|exceeded your current quota|credit balance|out of credits|usage cap'
unavailable_re='is not recognized as a known model|Variant unavailable for |subscription is required to use'

verdict_program='
def scopes:
  ["all_models", "all_products", "model:" + $model, "product:" + $model]
  + (if $provider == "agy" then [if ($model | startswith("gemini")) then "gemini" else "claude_gpt" end] else [] end);
def chosen:
  [.providers[]? | select(.provider == $provider)] as $rows
  | if ($rows | length) <= 1 then $rows
    elif $provider == "codex" then [$rows[] | select(.accountKey == "codex-home")]
    else "ambiguous" end;
def exhausted:
  .runway.status == "exhausted_now" or (.status == "known" and ((.effectivePercentRemaining // 1) <= 0));
scopes as $scopes
| chosen as $rows
| if $rows == "ambiguous" then "ambiguous"
  elif ($rows | length) == 0 then "eligible"
  elif $rows[0].notSetUp == true then "ineligible"
  elif [($rows[0].quotaSemantics.effectiveAvailability // [])[] | select(.scope as $s | $scopes | any(. == $s)) | select(exhausted)] | length > 0 then "ineligible"
  else "eligible" end'

load_snapshot() {
  local raw=""
  if [ -n "$1" ]; then raw=$(cat "$1" 2>/dev/null) || raw=""
  else raw=$(quota-axi --json --max-age 90s 2>/dev/null) || raw=""; fi
  if printf '%s' "$raw" | jq -e 'type == "object" and (.schemaVersion | type == "number")' > /dev/null 2>&1; then
    printf '%s' "$raw"
  else
    echo "QUOTA=unavailable" >&2
  fi
}

opencode_ready() {
  command -v opencode > /dev/null 2>&1 \
    && jq -e 'has("opencode-go")' "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json" > /dev/null 2>&1
}

verdict() {
  local out provider="$1"
  if [ "$1" = opencode ]; then
    opencode_ready || { echo ineligible; return; }
    provider=opencode-go
  fi
  [ -n "$snap" ] || { echo eligible; return; }
  out=$(printf '%s' "$snap" | jq -r --arg provider "$provider" --arg model "$2" "$verdict_program" 2> /dev/null)
  echo "${out:-eligible}"
}

agy_model_check() {
  local suffix
  case "$1" in
    *-low|*-medium|*-high|*-xhigh|*-max)
      suffix="${1##*-}"
      [ "$suffix" = "$2" ] || { echo "agy entry agy:$1:$2: the model id already sets effort $suffix" >&2; exit 2; }
      ;;
  esac
  return 0
}

pick() {
  local snapshot="" skip="" list="" entry harness model effort snap v
  local -a entries
  while [ $# -gt 0 ]; do
    case "$1" in
      --snapshot) snapshot="${2:?}"; shift 2 ;;
      --skip) skip="${2:?}"; shift 2 ;;
      -*) usage ;;
      *) [ -z "$list" ] || usage; list="$1"; shift ;;
    esac
  done
  [ -n "$list" ] || usage
  IFS=, read -ra entries <<< "$list"
  for entry in "${entries[@]}"; do
    [[ $entry =~ $entry_re ]] || usage
    IFS=: read -r harness model effort <<< "$entry"
    [ "$harness" != agy ] || agy_model_check "$model" "$effort"
  done
  snap=$(load_snapshot "$snapshot")
  for entry in "${entries[@]}"; do
    case ",$skip," in *",$entry,"*) continue ;; esac
    IFS=: read -r harness model effort <<< "$entry"
    v=$(verdict "$harness" "$model")
    [ "$v" = ambiguous ] && echo "QUOTA=ambiguous $harness" >&2
    [ "$v" = ineligible ] && continue
    printf '%s %s %s\n' "$harness" "$model" "$effort"
    return 0
  done
  echo none
  return 1
}

quota_error() {
  local f
  for f in "$@"; do
    [ -f "$f" ] && grep -Eiaq -- "$quota_re" "$f" && return 0
  done
  return 1
}

unavailable_error() {
  local f text=""
  for f in "$@"; do
    [ -f "$f" ] || continue
    case "$f" in
      *.jsonl) text+=$(jq -r 'select(.type == "error") | .error | if type == "object" then (.data.message // .message // .name // empty) else tostring end' "$f" 2> /dev/null)$'\n' ;;
      *.json) text+=$(jq -r '.error? // empty | if type == "object" then (.message // empty) else tostring end' "$f" 2> /dev/null)$'\n' ;;
      *) text+=$(cat "$f")$'\n' ;;
    esac
  done
  printf '%s' "$text" | grep -Eia -- "$unavailable_re" > /dev/null
}

cmd="${1:-}"
[ $# -gt 0 ] && shift
case "$cmd" in
  pick) pick "$@" ;;
  quota-error) quota_error "$@" ;;
  unavailable-error) unavailable_error "$@" ;;
  agy-model-check) [ $# -eq 2 ] || usage; agy_model_check "$@" ;;
  *) usage ;;
esac
