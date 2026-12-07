#!/usr/bin/env bash
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

usage() { echo "usage: grade.sh [--results DIR] [--chain <harness>:<model>:<effort>]" >&2; exit 2; }

results="$kit/results"
chain=""

while [ $# -gt 0 ]; do
  case "$1" in
    --results) [ $# -ge 2 ] || usage; results="$2"; shift 2 ;;
    --chain) [ $# -ge 2 ] || usage; chain="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

case "$results" in
  /*) ;;
  *) results="$PWD/$results" ;;
esac
results=${results%/}

if [ -z "$chain" ]; then
  chain=$(env -u REVIEW_CHAIN_FILE "$REVIEW_CHAIN_BIN" entry plan primary) || exit 1
fi

first=${chain%%,*}
IFS=: read -r g_harness _ _ <<< "$first"
if [ "$g_harness" = "claude" ]; then
  echo "grade.sh: the grader must not be a Claude model, because the opus arm's reviewer is Claude" >&2
  exit 2
fi

item_kinds=()
item_arms=()
item_inputs=()
item_sources=()
item_modes=()
item_plans=()

for meta in "$results"/replay/*/*.meta; do
  [ -f "$meta" ] || continue
  if [ "$(trailer_value valid "$meta")" = "yes" ]; then
    json_file="${meta%.meta}.json"
    [ -f "$json_file" ] || continue
    item_kinds+=("verdict")
    item_arms+=("$(trailer_value arm "$meta")")
    item_inputs+=("$json_file")
    item_sources+=("${meta#"$results"/}")
    item_modes+=("replay")
    item_plans+=("$(trailer_value plan "$meta" | grep . || echo plans/replay-plan.md)")
  fi
done

for meta in "$results"/full/*/meta; do
  [ -f "$meta" ] || continue
  if [ "$(trailer_value valid "$meta")" = "yes" ]; then
    dir=$(dirname "$meta")
    verdict_file="$dir/verdict.json"
    [ -f "$verdict_file" ] || continue
    item_kinds+=("verdict")
    item_arms+=("$(trailer_value label "$meta")")
    item_inputs+=("$verdict_file")
    item_sources+=("${dir#"$results"/}")
    item_modes+=("full")
    item_plans+=("-")
  fi
done

for plan in "$results"/full/*/plan.md; do
  [ -f "$plan" ] || continue
  dir=$(dirname "$plan")
  meta="$dir/meta"
  [ -f "$meta" ] || continue
  item_kinds+=("plan")
  item_arms+=("$(trailer_value label "$meta")")
  item_inputs+=("$plan")
  item_sources+=("${dir#"$results"/}")
  item_modes+=("full")
  item_plans+=("-")
done

if [ ${#item_kinds[@]} -eq 0 ]; then
  echo "grade.sh: nothing to grade" >&2
  exit 1
fi

out="$results/grading/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out/items"
: > "$out/key.tsv"
: > "$out/grades.tsv"

i=0
while [ "$i" -lt ${#item_kinds[@]} ]; do
  id=$(openssl rand -hex 4)
  kind="${item_kinds[$i]}"
  arm="${item_arms[$i]}"
  input_file="${item_inputs[$i]}"
  source_ref="${item_sources[$i]}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "$arm" "$source_ref" "${item_modes[$i]}" "${item_plans[$i]}" >> "$out/key.tsv"
  if [ "$kind" = "verdict" ]; then
    jq '[.findings | to_entries[] | {n: (.key + 1), severity: .value.severity, title: .value.title, lands_on: .value.lands_on, concern: .value.concern, impact: .value.impact, resolution: .value.resolution}]' "$input_file" > "$out/items/$id.input"
  else
    cp "$input_file" "$out/items/$id.input"
  fi
  i=$((i + 1))
done

active_parent=""
active_gdir=""
# shellcheck disable=SC2329
cleanup() {
  remove_arm "$active_gdir"
  if [ -n "$active_parent" ] && [ -d "$active_parent" ]; then
    rmdir "$active_parent" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

run_grade_attempt() {
  local id=$1 kind=$2 prompt_file=$3 mode=$4 plan_ref=$5
  active_parent=$(mktemp -d "${TMPDIR:-/tmp}/grade.XXXXXX")
  active_gdir=$(new_arm "$active_parent")
  if [ -z "$active_gdir" ] || [ ! -d "$active_gdir" ]; then
    cleanup
    active_parent=""
    active_gdir=""
    return 1
  fi
  (cd "$active_gdir" && run_with_timeout "$RUN_TIMEOUT" "$prompt_file" "$out/items/$id.log" "$REVIEW_RUNNER" --chain "$chain" -o "$out/items/$id.out" -)
  if [ -s "$out/items/$id.out" ]; then
    extract_json "$out/items/$id.out" > "$out/items/$id.grade.json"
  else
    : > "$out/items/$id.grade.json"
  fi
  cleanup
  active_parent=""
  active_gdir=""
  if [ "$kind" = "verdict" ]; then
    valid_grade "$out/items/$id.grade.json" "$mode" "$plan_ref"
  else
    valid_plan_grade "$out/items/$id.grade.json" "$mode"
  fi
}

while IFS=$'\t' read -r id kind _ _ mode plan_ref; do
  [ -n "$id" ] || continue
  if [ "$kind" = "verdict" ]; then
    mode_prompt="$bench/oracle/grader-findings.md"
  else
    mode_prompt="$bench/oracle/grader-plan.md"
  fi

  prompt_file="$out/items/$id.prompt"
  {
    cat "$mode_prompt"
    printf '\n## Answer key\n\n'
    cat "$bench/oracle/answer-key.md"
    printf '\n## Input\n\n'
    cat "$out/items/$id.input"
  } > "$prompt_file"

  status="invalid-grade"
  if run_grade_attempt "$id" "$kind" "$prompt_file" "$mode" "$plan_ref"; then
    status="ok"
  elif run_grade_attempt "$id" "$kind" "$prompt_file" "$mode" "$plan_ref"; then
    status="ok"
  fi

  if [ "$status" = "ok" ]; then
    compact=$(jq -c . "$out/items/$id.grade.json")
  else
    compact="{}"
  fi
  printf '%s\t%s\t%s\n' "$id" "$status" "$compact" >> "$out/grades.tsv"
  printf '%s %s\n' "$id" "$status"
done < <(LC_ALL=C sort -t$'\t' -k1,1 "$out/key.tsv")

node "$kit/bin/scorecard.mjs" "$out" "$results"
printf 'SCORECARD=%s/scorecard.md\n' "$results"
