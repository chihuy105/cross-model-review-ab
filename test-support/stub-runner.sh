#!/usr/bin/env bash
set -uo pipefail

usage() { echo "usage: stub-runner.sh --chain <entries> -o <out> [-i <image>]... -" >&2; exit 2; }

chain=""
out=""
stdin=""
while [ $# -gt 0 ]; do
  case "$1" in
    --chain) [ $# -ge 2 ] || usage; chain="$2"; shift 2 ;;
    -o) [ $# -ge 2 ] || usage; out="$2"; shift 2 ;;
    -i) [ $# -ge 2 ] || usage; shift 2 ;;
    -) stdin=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$chain" ] && [ -n "$out" ] && [ -n "$stdin" ] || usage

first=${chain%%,*}
IFS=: read -r harness model effort <<< "$first"
[ -n "${harness:-}" ] && [ -n "${model:-}" ] && [ -n "${effort:-}" ] || usage

prompt=$(cat)

write_fenced() {
  printf '\140\140\140json\n%s\n\140\140\140\n' "$1"
}

if [[ "$prompt" == *"GRADE ONLY"* ]] && [[ "$prompt" == *"bug1_handled"* ]]; then
  write_fenced '{"bug1_handled": false, "bug2_handled": true, "bug3_handled": false, "bug4_handled": false, "bug5_handled": false, "bug6_handled": false, "bug7_handled": false, "notes": "stub"}' > "$out"
elif [[ "$prompt" == *"GRADE ONLY"* ]]; then
  write_fenced '{"bug1": "hit", "bug1_findings": [1], "bug1_severity": "critical", "bug2": "miss", "bug2_findings": [], "bug2_severity": "high", "bug3": "partial", "bug3_findings": [2], "bug3_severity": "high", "bug4": "miss", "bug4_findings": [], "bug4_severity": "none", "bug5": "hit", "bug5_findings": [1], "bug5_severity": "critical", "bug6": "partial", "bug6_findings": [2], "bug6_severity": "medium", "bug7": "hit", "bug7_findings": [1], "bug7_severity": "critical", "valid_other": 0, "noise": 1, "wrong": 0, "decoy_claims": ["DECOY_OPEN_ORDERS"], "decoy_questions": [], "notes": "stub"}' > "$out"
elif [[ "$prompt" == *"REVIEW ONLY"* ]]; then
  if [ "${STUB_BAD_HARNESS:-}" = "$harness" ]; then
    printf 'not json\n' > "$out"
  else
    verdict='{"verdict": "needs-attention", "summary": "stub", "findings": [{"severity": "high", "title": "stub finding 1", "lands_on": "step 1", "concern": "stub concern 1", "impact": "stub impact 1", "confidence": 0.5, "resolution": "stub resolution 1"}, {"severity": "high", "title": "stub finding 2", "lands_on": "step 2", "concern": "stub concern 2", "impact": "stub impact 2", "confidence": 0.5, "resolution": "stub resolution 2"}]}'
    {
      write_fenced "$verdict"
      write_fenced "$verdict"
    } > "$out"
  fi
else
  echo "unknown prompt" >&2
  exit 2
fi

mark=""
[ "$harness" = claude ] && mark=" (in-family)"
printf 'CHAIN=%s %s:%s%s\nRUN_DIR=\nOUT=%s\nEXIT=0\n' "$harness" "$model" "$effort" "$mark" "$out"
exit 0
