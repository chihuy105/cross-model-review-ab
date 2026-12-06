#!/usr/bin/env bash
set -uo pipefail

usage() { echo "usage: agent-review.sh --chain <harness>:<model>:<effort>[,<entry>...] -o <out file> [-i <image>]... [--claude-agent <name>] - < prompt" >&2; [ $# -gt 0 ] && echo "$1" >&2; exit 2; }

bin=${AGENT_REVIEW_BIN:-$(cd "$(dirname "$0")" && pwd -P)}

chain=""
out=""
claude_agent=""
stdin=""
images=()
while [ $# -gt 0 ]; do
  case "$1" in
    --chain) [ $# -ge 2 ] || usage; chain="$2"; shift 2 ;;
    -o) [ $# -ge 2 ] || usage; out="$2"; shift 2 ;;
    -i)
      [ $# -ge 2 ] || usage
      [ -f "$2" ] || usage "no such image: $2"
      images+=("$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")")
      shift 2 ;;
    --claude-agent)
      [ $# -ge 2 ] || usage
      [[ $2 =~ ^[A-Za-z0-9_-]+$ ]] || usage "bad agent name: $2"
      claude_agent="$2"
      shift 2 ;;
    -) stdin=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$chain" ] && [ -n "$out" ] && [ -n "$stdin" ] || usage
[ -d "$(dirname "$out")" ] || usage "no such directory: $(dirname "$out")"
"$bin/agent-quota.sh" pick --snapshot /dev/null "$chain" > /dev/null 2>&1
[ $? -eq 2 ] && usage

prompt=$(cat)
[[ $prompt =~ [^[:space:]] ]] || usage

run=$(mktemp -d /tmp/agent-review.XXXXXX) || exit 1
chmod 700 "$run"

fingerprint() {
  git rev-parse HEAD 2>/dev/null
  printf '%s\t(index)\n' "$(git diff --cached --no-ext-diff --binary 2>/dev/null | git hash-object --stdin)"
  git status --porcelain -uall 2>/dev/null | cut -c4- | sed 's/.* -> //' | LC_ALL=C sort -u | while IFS= read -r p; do
    printf '%s\t%s\n' "$(git hash-object --no-filters -- "$p" 2>/dev/null || echo gone)" "$p"
  done
}
fingerprint > "$run/tree-before"

chain_line=""
written=""
trailer() { printf 'CHAIN=%s\nRUN_DIR=%s\nOUT=%s\nEXIT=%s\n' "$chain_line" "$run" "$written" "$1"; }
finish() { [ -n "$2" ] && echo "RUN_ERROR: $2"; trailer "$1"; exit "$1"; }

changed_paths() {
  { LC_ALL=C sort "$run/tree-before"; LC_ALL=C sort "$run/tree-after-$n"; } | LC_ALL=C sort | uniq -u | awk -F'\t' 'NF > 1 { print $2 }' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'
}

instructions=""
if [ ${#images[@]} -gt 0 ]; then
  agent_file="$bin/../agents/CaptureReviewAgent.md"
  ux_file="$bin/../skills/ux-review/SKILL.md"
  for f in "$agent_file" "$ux_file"; do
    [ -f "$f" ] || finish 2 "missing review instructions $f"
  done
  body_of() { awk 'c >= 2 { print; next } /^---$/ { c++ }' "$1"; }
  {
    body_of "$agent_file"
    printf '\n## ux-review checklist\n\n'
    body_of "$ux_file"
    printf '\n## Headless run\n\nThis run is headless: there is no Skill tool, the ux-review checklist is the section above, a project review skill the brief names is a file you read with your file tools, and the captures are attached to this message or listed at the end of the brief for your file tools. End with the machine lines the report format requires.\n'
  } > "$run/instructions.md"
  instructions=$(cat "$run/instructions.md")
fi
dev_args=()
[ -n "$instructions" ] && dev_args=(-c "developer_instructions=$instructions")

image_args=()
for img in ${images[@]+"${images[@]}"}; do image_args+=(-i "$img"); done

body="$prompt"
if [ ${#images[@]} -gt 0 ]; then
  body="$prompt"$'\n\n'"Captures to open with your file tools, in this order:"
  for img in "${images[@]}"; do body+=$'\n'"$img"; done
fi

tried=""
fallen=""
n=0
while :; do
  n=$((n + 1))
  entry=$("$bin/agent-quota.sh" pick ${tried:+--skip "$tried"} "$chain")
  case "$entry" in
    ""|none) finish 13 "chain exhausted after ${tried:-none}" ;;
  esac
  read -r harness model effort <<< "$entry"
  attempt="$run/attempt-$n.txt"
  err="$run/attempt-$n.stderr"
  case "$harness" in
    codex)
      printf '%s' "$prompt" | codex exec --sandbox read-only --skip-git-repo-check --ignore-user-config -m "$model" -c "model_reasoning_effort=\"$effort\"" ${dev_args[@]+"${dev_args[@]}"} -o "$attempt" ${image_args[@]+"${image_args[@]}"} - > "$run/attempt-$n.jsonl" 2> "$err"
      code=$? ;;
    agy)
      agy_body="$body"
      [ -n "$instructions" ] && agy_body="$instructions"$'\n\n--- Brief ---\n\n'"$body"
      agy -p "$agy_body" --model "$model" --mode plan --output-format json --dangerously-skip-permissions > "$run/attempt-$n.json" 2> "$err"
      code=$?
      jq -r '.response // empty' "$run/attempt-$n.json" > "$attempt" 2> /dev/null ;;
    claude)
      name=${claude_agent:-$( [ ${#images[@]} -gt 0 ] && echo CaptureReviewAgent || echo PlanAgent )}
      printf '%s' "$body" | env -u CLAUDECODE claude --agent "$name" --model "$model" --effort "$effort" -p --output-format text > "$attempt" 2> "$err"
      code=$? ;;
  esac
  [ -f "$attempt" ] || : > "$attempt"

  mark=""
  [ "$harness" = claude ] && mark=" (in-family)"
  chain_line="$harness $model:$effort$mark${fallen:+ after $fallen}"

  if [ "$harness" != codex ]; then
    fingerprint > "$run/tree-after-$n"
    if ! cmp -s "$run/tree-before" "$run/tree-after-$n"; then
      finish 6 "$harness review changed the working tree: $(changed_paths)"
    fi
  fi

  if { [ "$code" -ne 0 ] || [ ! -s "$attempt" ]; } && "$bin/agent-quota.sh" quota-error "$err" "$attempt"; then
    tried="${tried:+$tried,}$harness:$model:$effort"
    fallen="${fallen:+$fallen, }$harness $model:$effort quota"
    chain_line=""
    continue
  fi

  if [ "$code" -ne 0 ] && "$bin/agent-quota.sh" unavailable-error "$err" "$run/attempt-$n.json" "$run/attempt-$n.jsonl"; then
    tried="${tried:+$tried,}$harness:$model:$effort"
    fallen="${fallen:+$fallen, }$harness $model:$effort unavailable"
    chain_line=""
    continue
  fi

  if [ ${#images[@]} -gt 0 ] && [ "$code" -eq 0 ] && [ -s "$attempt" ] && ! grep -qE '^(PASS |DEFECT |ACCEPTED |BLOCKED )' "$attempt"; then
    tried="${tried:+$tried,}$harness:$model:$effort"
    fallen="${fallen:+$fallen, }$harness $model:$effort unmarked"
    chain_line=""
    continue
  fi

  if [ "$code" -ne 0 ]; then
    last=$(grep -v '^[[:space:]]*$' "$err" | tail -1)
    finish "$code" "${last:-exit $code}"
  fi
  [ -s "$attempt" ] || finish 4 "empty verdict"

  if [ ${#images[@]} -gt 0 ] && grep -q '^DEFECT ' "$attempt" && grep -q '^PASS ' "$attempt"; then
    grep -v '^PASS ' "$attempt" > "$attempt.kept" && mv "$attempt.kept" "$attempt"
  fi

  cp "$attempt" "$out" || finish 1 "cannot write $out"
  written="$out"
  finish 0 ""
done
