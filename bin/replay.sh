#!/usr/bin/env bash
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

default_arms=$(arm_names | tr '\n' ' ')
default_arms=${default_arms% }
usage() { echo "usage: replay.sh [--runs N] [--arms \"$default_arms\"] [--results DIR] [--plan PATH]" >&2; exit 2; }

runs=3
arms=$default_arms
results="$kit/results"
plan_arg="plans/replay-plan.md"

while [ $# -gt 0 ]; do
  case "$1" in
    --runs) [ $# -ge 2 ] || usage; runs="$2"; shift 2 ;;
    --arms) [ $# -ge 2 ] || usage; arms="$2"; shift 2 ;;
    --results) [ $# -ge 2 ] || usage; results="$2"; shift 2 ;;
    --plan) [ $# -ge 2 ] || usage; plan_arg="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

case "$results" in
  /*) ;;
  *) results="$PWD/$results" ;;
esac

case "$runs" in
  ""|*[!0-9]*) usage ;;
esac
[ "$runs" -ge 1 ] || usage

read -r -a arm_list <<< "$arms"
[ ${#arm_list[@]} -ge 1 ] || usage
for arm in "${arm_list[@]}"; do
  entry_for "$arm" > /dev/null || usage
done

brief_file="$REVIEW_BRIEF_DIR/reviewer-brief.md"
schema_file="$REVIEW_BRIEF_DIR/verdict.schema.json"
plan_file=$(resolve_plan "$plan_arg") || { echo "replay: plan must be a file inside the benchmark: $plan_arg" >&2; exit 1; }
plan_rel=$(plan_rel "$plan_file")
for f in "$brief_file" "$schema_file" "$plan_file"; do
  if [ ! -f "$f" ]; then
    echo "replay: missing required file: $f" >&2
    exit 1
  fi
done

out="$results/replay/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
cat "$brief_file" "$schema_file" "$plan_file" > "$out/payload.md"
payload_sha=$(shasum -a 256 "$out/payload.md" | awk '{print $1}')
printf '%s\n' "$payload_sha" > "$out/payload.sha"
: > "$out/index.tsv"

current_arm=""
# shellcheck disable=SC2329
cleanup() {
  remove_arm "$current_arm"
}
trap cleanup EXIT INT TERM

round=1
n=${#arm_list[@]}
while [ "$round" -le "$runs" ]; do
  ordered=()
  shift=$(( (round - 1) % n ))
  i=0
  while [ "$i" -lt "$n" ]; do
    ordered+=("${arm_list[$(((i + shift) % n))]}")
    i=$((i + 1))
  done

  for arm in "${ordered[@]}"; do
    label="${arm}-${round}"
    entry=$(entry_for "$arm")
    expected=$(chain_line_for "$entry")
    armdir=$(new_arm "$ARM_PARENT")
    current_arm="$armdir"

    chain=""
    exit_val=""
    valid="no"
    reason=""
    seconds=0

    if [ -z "$armdir" ] || [ ! -d "$armdir" ]; then
      reason="make-arm failed"
      armdir=""
    else
      start=$(date +%s)
      (cd "$armdir" && run_with_timeout "$RUN_TIMEOUT" "$out/payload.md" "$out/$label.log" "$REVIEW_RUNNER" --chain "$entry" -o "$out/$label.out" -)
      rc=$?
      end=$(date +%s)
      seconds=$((end - start))

      chain=$(trailer_value CHAIN "$out/$label.log")
      exit_val=$(trailer_value EXIT "$out/$label.log")
      run_dir=$(trailer_value RUN_DIR "$out/$label.log")
      if [ -n "$run_dir" ] && [ -d "$run_dir" ]; then
        cp -R "$run_dir" "$out/$label.run"
      fi

      if [ "$rc" -eq 124 ]; then
        reason="timeout"
      elif [ -z "$exit_val" ] || [ "$exit_val" != "0" ]; then
        reason="EXIT=$exit_val"
      elif [ "$chain" != "$expected" ]; then
        reason="chain $chain"
      elif [ ! -s "$out/$label.out" ]; then
        reason="no verdict"
      else
        extract_json "$out/$label.out" > "$out/$label.json"
        if valid_verdict "$out/$label.json"; then
          valid="yes"
        else
          reason="invalid verdict json"
        fi
      fi
    fi

    cat <<META > "$out/$label.meta"
arm=$arm
round=$round
entry=$entry
expected=$expected
chain=$chain
exit=$exit_val
valid=$valid
reason=$reason
seconds=$seconds
arm_dir=$armdir
payload_sha=$payload_sha
plan=$plan_rel
META

    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$label" "$arm" "$round" "$valid" "$seconds" "$reason" >> "$out/index.tsv"

    if [ "$valid" = "yes" ]; then
      printf '%s valid %ss\n' "$label" "$seconds"
    else
      printf '%s invalid %ss (%s)\n' "$label" "$seconds" "$reason"
    fi

    remove_arm "$armdir"
    current_arm=""
  done

  round=$((round + 1))
done

printf 'REPLAY_DIR=%s\n' "$out"
exit 0
