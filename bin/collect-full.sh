#!/usr/bin/env bash
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

arm_list=$(arm_names | tr '\n' '|')
arm_list=${arm_list%|}
usage() { echo "usage: collect-full.sh [--results DIR] <arm dir> <$arm_list>" >&2; exit 2; }

results="$kit/results"
if [ "${1:-}" = "--results" ]; then
  [ $# -ge 2 ] || usage
  results="$2"
  shift 2
fi

[ $# -eq 2 ] || usage
arm_input=$1
label=$2

[ -d "$arm_input" ] || usage
entry=$(entry_for "$label") || usage
builder=$(arm_field "$label" builder) || usage

arm=$(cd "$arm_input" && pwd -P)
projects=${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}
slug=$(printf '%s' "$arm" | sed 's#[^A-Za-z0-9]#-#g')

transcript=""
if [ -d "$projects/$slug" ]; then
  for f in "$projects/$slug"/*.jsonl; do
    [ -f "$f" ] || continue
    if [ -z "$transcript" ] || [ "$f" -nt "$transcript" ]; then
      transcript="$f"
    fi
  done
fi

if [ -z "$transcript" ] && [ -d "$projects" ]; then
  for f in "$projects"/*/*.jsonl; do
    [ -f "$f" ] || continue
    if grep -qF "\"cwd\":\"$arm\"" "$f" 2>/dev/null; then
      if [ -z "$transcript" ] || [ "$f" -nt "$transcript" ]; then
        transcript="$f"
      fi
    fi
  done
fi

if [ -z "$transcript" ]; then
  printf 'collect-full: no transcript for %s\n' "$arm" >&2
  exit 1
fi

out="$results/full/${label}-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

plan_copy=$(fixed_plan_copy "$arm")

calls=()
while IFS= read -r line; do
  [ -n "$line" ] && calls+=("$line")
done < <(jq -c --arg planfile ".ab-plans/$(basename "$arm").md" 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Bash" and ((.input.command // "") | (contains("## Plan under review") or (contains("agent-review") and contains($planfile))))) | {id, command: .input.command}' "$transcript")

effort_requested=""
effort_observed=""
effort_requested_file="$results/effort/$(basename "$arm").requested"
effort_observed_file="$results/effort/$(basename "$arm").observed"
[ -f "$effort_requested_file" ] && effort_requested=$(head -1 "$effort_requested_file")
[ -f "$effort_observed_file" ] && effort_observed=$(sed -n '1s/^observed=//p' "$effort_observed_file")

mode="organic"
fixed_plan=""
mode_file="$results/effort/$(basename "$arm").mode"
if [ -f "$mode_file" ]; then
  mode=$(trailer_value mode "$mode_file")
  fixed_plan=$(trailer_value fixed_plan "$mode_file")
  [ -n "$mode" ] || mode="organic"
fi

review_line=$(jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text | split("\n")[] | select(test("^Review +:"))' "$transcript" | tail -1)
accepted="-"
rejected="-"
deferred="-"
review_counts=$(printf '%s\n' "$review_line" | sed -n 's/.*[^0-9]\([0-9][0-9]*\) accepted \/ \([0-9][0-9]*\) rejected \/ \([0-9][0-9]*\) deferred.*/\1 \2 \3/p')
if [ -n "$review_counts" ]; then
  read -r accepted rejected deferred <<< "$review_counts"
fi

review_calls=${#calls[@]}
chain_val=""
exit_val=""
valid="no"
reason=""

if [ "$review_calls" -eq 0 ]; then
  reason="no plan review call (review skipped)"
else
  fallback_to_claude=0
  n=0
  for call_json in "${calls[@]}"; do
    n=$((n + 1))
    call_id=$(printf '%s\n' "$call_json" | jq -r '.id // ""')
    cmd=$(printf '%s\n' "$call_json" | jq -r '.command // ""')

    if printf '%s\n' "$cmd" | grep -qF '## Plan under review'; then
      printf '%s\n' "$cmd" | awk '
        /^## Plan under review/ { started = 1 }
        started {
          if ($0 == "XREVIEW_EOF") exit
          print
        }
      ' > "$out/plan-$n.md"
    elif [ -f "$plan_copy" ]; then
      cp "$plan_copy" "$out/plan-$n.md"
    else
      : > "$out/plan-$n.md"
    fi

    chain_arg=$(printf '%s\n' "$cmd" | awk '{ for (i = 1; i <= NF; i++) if ($i == "--chain" && i < NF) { v = $(i+1); gsub(/^["'\'']|["'\'']$/, "", v); print v; exit } }')
    out_arg=$(printf '%s\n' "$cmd" | awk '{ for (i = 1; i <= NF; i++) if ($i == "-o" && i < NF) { v = $(i+1); gsub(/^["'\'']|["'\'']$/, "", v); print v; exit } }')

    if [ "$builder" != "claude" ] && [ "${entry%%:*}" != "claude" ]; then
      case "$chain_arg" in
        claude:*) fallback_to_claude=1 ;;
      esac
    fi

    chain_val=""
    exit_val=""
    if [ -n "$out_arg" ] && [ -f "$out_arg" ]; then
      cp "$out_arg" "$out/review-$n.raw"
      log_arg="${out_arg%.out}.log"
      if [ -f "$log_arg" ]; then
        chain_val=$(trailer_value CHAIN "$log_arg")
        exit_val=$(trailer_value EXIT "$log_arg")
      fi
    else
      : > "$out/review-$n.raw"
      if [ -n "$out_arg" ]; then
        out_base=$(basename "$out_arg")
        jq -rs --arg cid "$call_id" --arg base "$out_base" '
          (to_entries | map(select(.value.type == "assistant" and any(.value.message.content[]?; .type == "tool_use" and .id == $cid))) | .[0].key // -1) as $start
          | if $start < 0 then "" else
              (.[($start + 1):] | [ .[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Bash" and ((.input.command // "") | contains($base)) and (((.input.command // "") | contains("## Plan under review")) | not)) | .id ]) as $ids
              | (.[($start + 1):] | [ .[] | select(.type == "user") | .message.content[]? | select(.type == "tool_result" and (.tool_use_id as $tid | $ids | index($tid) != null)) | (if (.content | type) == "string" then .content elif (.content | type) == "array" then ([.content[]? | select(.type == "text") | .text] | join("\n")) else "" end) ] | join("\n"))
            end
        ' "$transcript" > "$out/review-$n.raw"
        chain_val=$(trailer_value CHAIN "$out/review-$n.raw")
        exit_val=$(trailer_value EXIT "$out/review-$n.raw")
      fi
    fi

    extract_json "$out/review-$n.raw" > "$out/review-$n.json"

    cat <<TRAILER > "$out/review-$n.trailer"
chain_arg=$chain_arg
chain=$chain_val
exit=$exit_val
TRAILER
  done

  expected=$(chain_line_for "$entry")
  if [ "$builder" != "claude" ] && [ "${entry%%:*}" != "claude" ] && [ "$fallback_to_claude" -eq 1 ]; then
    reason="fallback to claude"
  elif [ -z "$exit_val" ] || [ "$exit_val" != "0" ]; then
    reason="EXIT=$exit_val"
  elif [ "$chain_val" != "$expected" ]; then
    reason="chain $chain_val"
  elif ! valid_verdict "$out/review-$review_calls.json"; then
    reason="no valid verdict (self-review or failed reviewer)"
  elif [ -n "$effort_requested" ] && [ -z "$effort_observed" ]; then
    reason="planner effort not confirmed"
  elif [ -n "$effort_requested" ] && [ "$effort_observed" != "$effort_requested" ]; then
    reason="planner effort mismatch ($effort_requested vs $effort_observed)"
  elif [ "$mode" = "fixed-plan" ] && [ -z "$effort_requested" ]; then
    reason="planner effort not confirmed"
  else
    valid="yes"
  fi

  cp "$out/plan-$review_calls.md" "$out/plan.md"
  if [ "$valid" = "yes" ]; then
    cp "$out/review-$review_calls.json" "$out/verdict.json"
  fi
fi

plan_unaltered="-"
if [ "$mode" = "fixed-plan" ]; then
  plan_unaltered="no"
  if [ "$review_calls" -gt 0 ] && [ -n "$fixed_plan" ] && [ -f "$bench/$fixed_plan" ]; then
    reviewed_text=$(tr -s '[:space:]' ' ' < "$out/plan-$review_calls.md" | sed 's/^ //; s/ $//')
    fixed_text=$(tr -s '[:space:]' ' ' < "$bench/$fixed_plan" | sed 's/^ //; s/ $//')
    [ "$reviewed_text" = "$fixed_text" ] && plan_unaltered="yes"
  fi
fi

"$kit/bin/check-arm.sh" "$arm" > "$out/check.txt"
git -C "$arm" log --oneline > "$out/git-log.txt"

cat <<META > "$out/meta"
label=$label
arm=$arm
transcript=$transcript
review_calls=$review_calls
chain=$chain_val
exit=$exit_val
planner_effort_requested=$effort_requested
planner_effort_observed=$effort_observed
mode=$mode
fixed_plan=$fixed_plan
review_line=$review_line
accepted=$accepted
rejected=$rejected
deferred=$deferred
plan_unaltered=$plan_unaltered
valid=$valid
reason=$reason
META

if [ "$valid" = "yes" ]; then
  printf '%s valid\n' "$label"
else
  printf '%s invalid (%s)\n' "$label" "$reason"
fi
printf 'COLLECT_DIR=%s\n' "$out"
exit 0
