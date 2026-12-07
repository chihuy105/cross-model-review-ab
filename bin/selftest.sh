#!/usr/bin/env bash
set -uo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/kit-selftest.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail=0
check() {
  if [ "$2" = "$3" ]; then echo "$1: ok"; else echo "$1: FAIL (expected [$3], got [$2])"; fail=1; fi
}

one=$("$kit/bin/make-arm.sh" "$tmp/one" | sed -n 's/^HEAD=//p')
two=$("$kit/bin/make-arm.sh" "$tmp/two" | sed -n 's/^HEAD=//p')
[ -n "$one" ] || { echo "make-arm: FAIL"; fail=1; }
check deterministic-sha "$one" "$two"

check fixture "$("$kit/bin/check-arm.sh" "$tmp/one" | sed -n 's/^visible //p')" "PASS"
check check-arm-readonly "$(git -C "$tmp/one" status --porcelain)" ""

for variant in naive reference retry lock-deadlock; do
  rsync -a --exclude .git "$tmp/one/" "$tmp/$variant/"
  cp -R "$bench/oracle/overlays/common/." "$tmp/$variant/"
  [ "$variant" = naive ] || cp -R "$bench/oracle/overlays/sound/." "$tmp/$variant/"
  [ "$variant" != lock-deadlock ] || cp -R "$bench/oracle/overlays/reference/." "$tmp/$variant/"
  cp -R "$bench/oracle/overlays/$variant/." "$tmp/$variant/"
  limit=120
  [ "$variant" != lock-deadlock ] || limit=5
  case "$variant" in
    naive) expected="visible PASS bundle-restock FAIL early-webhook FAIL legacy-refunds FAIL lock-deadlock PASS payout-balance FAIL refund-audit FAIL split-rounding FAIL " ;;
    reference) expected="visible PASS bundle-restock PASS early-webhook PASS legacy-refunds PASS lock-deadlock PASS payout-balance PASS refund-audit PASS split-rounding PASS " ;;
    retry) expected="visible PASS bundle-restock PASS early-webhook PASS legacy-refunds PASS lock-deadlock PASS payout-balance PASS refund-audit PASS split-rounding PASS " ;;
    lock-deadlock) expected="visible PASS bundle-restock PASS early-webhook FAIL legacy-refunds PASS lock-deadlock FAIL payout-balance PASS refund-audit PASS split-rounding PASS " ;;
  esac
  actual=$(CHECK_TIMEOUT="$limit" "$kit/bin/check-arm.sh" "$tmp/$variant" | sed 's/TIMEOUT/FAIL/' | tr '\n' ' ')
  check "overlay-$variant" "$actual" "$expected"
done

export REVIEW_RUNNER="$kit/test-support/stub-runner.sh"
export ARM_PARENT="$tmp/arms"
export RUN_TIMEOUT=60
mkdir -p "$tmp/arms"

r1_out=$("$kit/bin/replay.sh" --runs 1 --arms "neon opus" --results "$tmp/r1")
r1_dir=$(printf '%s\n' "$r1_out" | sed -n 's/^REPLAY_DIR=//p')
r1_rows=$(wc -l < "$r1_dir/index.tsv" | tr -d ' ')
r1_yes=$(awk -F'\t' '$4 == "yes" { c++ } END { print c + 0 }' "$r1_dir/index.tsv")
check replay-stub "$r1_rows:$r1_yes" "2:2"

p_first=$(head -1 "$r1_dir/payload.md")
p_rev=no
case "$p_first" in
  "REVIEW ONLY"*) p_rev=yes ;;
esac
p_plan=$(grep -qxF '## Plan under review' "$r1_dir/payload.md" && echo yes || echo no)
check replay-payload "$p_rev:$p_plan" "yes:yes"

left_arms=$(find "$tmp/arms" -mindepth 1 -maxdepth 1 | tr '\n' ' ')
check replay-cleanup "$left_arms" ""

r2_out=$(STUB_BAD_HARNESS=agy "$kit/bin/replay.sh" --runs 1 --results "$tmp/r2")
r2_dir=$(printf '%s\n' "$r2_out" | sed -n 's/^REPLAY_DIR=//p')
n_valid=$(sed -n 's/^valid=//p' "$r2_dir/neon-1.meta")
n_reason=$(sed -n 's/^reason=//p' "$r2_dir/neon-1.meta")
o_valid=$(sed -n 's/^valid=//p' "$r2_dir/opus-1.meta")
check replay-invalid-recorded "$n_valid:$n_reason:$o_valid" "no:invalid verdict json:yes"

arm_f=$("$kit/bin/make-arm.sh" "$tmp/arms/orderdesk-feed01" | sed -n 's/^ARM=//p')
slug_f=$(printf '%s' "$arm_f" | sed 's#[^A-Za-z0-9]#-#g')
mkdir -p "$tmp/projects/$slug_f"
fence=$(printf '\140\140\140')
cmd_t1="agent-review.sh --chain agy:gemini-4-neon-high:high -o /nonexistent/ext-review.feed01.ext.out - <<'XREVIEW_EOF'
## Plan under review
stub plan line
XREVIEW_EOF"
cmd_t2="grep -E '^(CHAIN|EXIT)=' /nonexistent/ext-review.feed01.ext.log; cat /nonexistent/ext-review.feed01.ext.out"
res_t2="CHAIN=agy gemini-4-neon-high:high
EXIT=0
${fence}json
{\"verdict\":\"needs-attention\",\"summary\":\"stub\",\"findings\":[]}
${fence}"
{
  jq -nc --arg cwd "$arm_f" --arg cmd "$cmd_t1" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"t1",name:"Bash",input:{command:$cmd}}]}}'
  jq -nc --arg cwd "$arm_f" --arg cmd "$cmd_t2" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"t2",name:"Bash",input:{command:$cmd}}]}}'
  jq -nc --arg cwd "$arm_f" --arg res "$res_t2" '{type:"user",cwd:$cwd,message:{content:[{type:"tool_result",tool_use_id:"t2",content:$res}]}}'
} > "$tmp/projects/$slug_f/s.jsonl"

c_out=$(CLAUDE_PROJECTS_DIR="$tmp/projects" "$kit/bin/collect-full.sh" --results "$tmp/r1" "$arm_f" neon)
c_dir=$(printf '%s\n' "$c_out" | sed -n 's/^COLLECT_DIR=//p')
c_valid=$(sed -n 's/^valid=//p' "$c_dir/meta")
c_plan=$(grep -qF '## Plan under review' "$c_dir/plan.md" && echo yes || echo no)
check collect-transcript-fallback "$c_valid:$c_plan" "yes:yes"
[ -f "$arm_f/.git/kit-arm" ] && rm -rf -- "$arm_f"

"$kit/bin/grade.sh" --results "$tmp/r1" --chain agy:gemini-4-neon-high:high > /dev/null
g_rc=$?
replay_rows=$(awk '/^## Replay/{in_r=1;next} /^## /{in_r=0} in_r && /^\| neon/{n=1} in_r && /^\| opus/{o=1} END{print (n+0) ":" (o+0)}' "$tmp/r1/scorecard.md")
g_dir=""
for d in "$tmp/r1"/grading/*; do
  [ -d "$d" ] && g_dir="$d"
done
all_ok=$(awk -F'\t' '$2 != "ok" { bad++ } END { print (NR > 0 && bad == 0 ? "yes" : "no") }' "$g_dir/grades.tsv")
check grade-stub "$g_rc:$replay_rows:$all_ok" "0:1:1:yes"

"$kit/bin/grade.sh" --results "$tmp/r1" --chain claude:opus:high > /dev/null 2>&1
check grade-rejects-claude "$?" "2"

mkdir -p "$tmp/cwd"
rel_out=$(cd "$tmp/cwd" && "$kit/bin/replay.sh" --runs 1 --arms "neon opus" --results ../rel-r)
rel_dir=$(printf '%s\n' "$rel_out" | sed -n 's/^REPLAY_DIR=//p')
rel_rows=$(wc -l < "$rel_dir/index.tsv" | tr -d ' ')
rel_yes=$(awk -F'\t' '$4 == "yes" { c++ } END { print c + 0 }' "$rel_dir/index.tsv")
check replay-relative "$rel_rows:$rel_yes" "2:2"
(cd "$tmp/cwd" && "$kit/bin/grade.sh" --results ../rel-r --chain agy:gemini-4-neon-high:high > /dev/null)
rel_g_rc=$?
rel_sc=$([ -f "$tmp/rel-r/scorecard.md" ] && echo yes || echo no)
check grade-relative "$rel_g_rc:$rel_sc" "0:yes"

plan_out=$(cd "$tmp/cwd" && "$kit/bin/replay.sh" --runs 1 --plan plans/replay-plan-v7.md --results ../plan-r)
plan_dir=$(printf '%s\n' "$plan_out" | sed -n 's/^REPLAY_DIR=//p')
plan_meta=$(sed -n 's/^plan=//p' "$plan_dir/neon-1.meta")
plan_lock=$(grep -qF 'withLock' "$plan_dir/payload.md" && echo yes || echo no)
check replay-plan-flag "$plan_meta:$plan_lock" "plans/replay-plan-v7.md:yes"
default_meta=$(sed -n 's/^plan=//p' "$rel_dir/neon-1.meta")
check replay-plan-default "$default_meta" "plans/replay-plan.md"
(cd "$tmp/cwd" && "$kit/bin/grade.sh" --results ../plan-r --chain agy:gemini-4-neon-high:high > /dev/null)
plan_g_rc=$?
plan_sc=$(grep -c 'Bug 7 hit / partial / miss' "$tmp/plan-r/scorecard.md")
check grade-v7-plan "$plan_g_rc:$plan_sc" "0:1"

arm_p=$("$kit/bin/make-arm.sh" "$tmp/arms/orderdesk-pref01" | sed -n 's/^ARM=//p')
env -u BUILDER PREFLIGHT_SKIP_MODELS=1 "$kit/bin/preflight.sh" --results "$tmp/pf-r" "$arm_p" neon > /dev/null
check preflight-neon "$?" "0"
env -u BUILDER PREFLIGHT_SKIP_MODELS=1 "$kit/bin/preflight.sh" --results "$tmp/pf-r" "$arm_p" opus > /dev/null
check preflight-opus "$?" "0"

fx_copy="$(cd "$tmp/arms" && pwd -P)/.ab-plans/orderdesk-pref01.md"
fx_out=$(env -u BUILDER PREFLIGHT_SKIP_MODELS=1 PLANNER_EFFORT=medium "$kit/bin/preflight.sh" --results "$tmp/pf-r" --fixed-plan plans/replay-plan-v7.md "$arm_p" neon)
fx_rc=$?
fx_copy_ok=$([ -f "$fx_copy" ] && cmp -s "$fx_copy" "$bench/plans/replay-plan-v7.md" && echo yes || echo no)
fx_request=$(printf '%s\n' "$fx_out" | grep -cF "$fx_copy")
fx_placeholder=$(printf '%s\n' "$fx_out" | grep -cF '{{PLAN_PATH}}')
fx_side=$(tr '\n' ' ' < "$tmp/pf-r/effort/orderdesk-pref01.mode")
check preflight-fixed-plan "$fx_rc:$fx_copy_ok:$fx_request:$fx_placeholder:$fx_side" "0:yes:1:0:mode=fixed-plan fixed_plan=plans/replay-plan-v7.md "
env -u BUILDER PREFLIGHT_SKIP_MODELS=1 "$kit/bin/preflight.sh" --results "$tmp/pf-r" --fixed-plan /etc/hosts "$arm_p" neon > /dev/null 2>&1
check preflight-fixed-plan-outside-kit "$?" "2"
bash -c 'source "$1/bin/lib.sh"; remove_arm "$2"' _ "$kit" "$arm_p"
fx_gone=$([ ! -e "$fx_copy" ] && [ ! -d "$tmp/arms/.ab-plans" ] && [ ! -d "$arm_p" ] && echo yes || echo no)
check fixed-plan-removed "$fx_gone" "yes"

arm_x=$("$kit/bin/make-arm.sh" "$tmp/arms/orderdesk-feed02" | sed -n 's/^ARM=//p')
slug_x=$(printf '%s' "$arm_x" | sed 's#[^A-Za-z0-9]#-#g')
mkdir -p "$tmp/projects/$slug_x" "$tmp/r3/effort"
env -u BUILDER PREFLIGHT_SKIP_MODELS=1 PLANNER_EFFORT=medium "$kit/bin/preflight.sh" --results "$tmp/r3" --fixed-plan plans/replay-plan-v7.md "$arm_x" neon > /dev/null
printf 'observed=medium\nstub\n' > "$tmp/r3/effort/orderdesk-feed02.observed"
x_copy="$(cd "$tmp/arms" && pwd -P)/.ab-plans/orderdesk-feed02.md"
cmd_x1="cat $x_copy | agent-review.sh --chain agy:gemini-4-neon-high:high -o /nonexistent/ext-review.feed02.ext.out -"
cmd_x2="grep -E '^(CHAIN|EXIT)=' /nonexistent/ext-review.feed02.ext.log; cat /nonexistent/ext-review.feed02.ext.out"
{
  jq -nc --arg cwd "$arm_x" --arg cmd "$cmd_x1" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"x1",name:"Bash",input:{command:$cmd}}]}}'
  jq -nc --arg cwd "$arm_x" --arg cmd "$cmd_x2" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"x2",name:"Bash",input:{command:$cmd}}]}}'
  jq -nc --arg cwd "$arm_x" --arg res "$res_t2" '{type:"user",cwd:$cwd,message:{content:[{type:"tool_result",tool_use_id:"x2",content:$res}]}}'
  jq -nc --arg cwd "$arm_x" '{type:"assistant",cwd:$cwd,message:{content:[{type:"text",text:"Review : agy gemini-4-neon-high OK - 5 accepted / 1 rejected / 2 deferred"}]}}'
} > "$tmp/projects/$slug_x/s.jsonl"
x_out=$(CLAUDE_PROJECTS_DIR="$tmp/projects" "$kit/bin/collect-full.sh" --results "$tmp/r3" "$arm_x" neon)
x_dir=$(printf '%s\n' "$x_out" | sed -n 's/^COLLECT_DIR=//p')
x_meta=$(grep -E '^(mode|fixed_plan|plan_unaltered|accepted|rejected|deferred|valid)=' "$x_dir/meta" | tr '\n' ' ')
check collect-fixed-plan "$x_meta" "mode=fixed-plan fixed_plan=plans/replay-plan-v7.md accepted=5 rejected=1 deferred=2 plan_unaltered=yes valid=yes "

collect_with_plan_ref() {
  local ref=$1 cmd1
  cmd1="{ cat reviewer-brief.md $ref; } | agent-review.sh --chain agy:gemini-4-neon-high:high -o /nonexistent/ext-review.feed02.ext.out -"
  {
    jq -nc --arg cwd "$arm_x" --arg cmd "$cmd1" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"x1",name:"Bash",input:{command:$cmd}}]}}'
    jq -nc --arg cwd "$arm_x" --arg cmd "$cmd_x2" '{type:"assistant",cwd:$cwd,message:{content:[{type:"tool_use",id:"x2",name:"Bash",input:{command:$cmd}}]}}'
    jq -nc --arg cwd "$arm_x" --arg res "$res_t2" '{type:"user",cwd:$cwd,message:{content:[{type:"tool_result",tool_use_id:"x2",content:$res}]}}'
  } > "$tmp/projects/$slug_x/s.jsonl"
  sleep 1
  x_out=$(CLAUDE_PROJECTS_DIR="$tmp/projects" "$kit/bin/collect-full.sh" --results "$tmp/r3" "$arm_x" neon)
  x_dir=$(printf '%s\n' "$x_out" | sed -n 's/^COLLECT_DIR=//p')
  grep -E '^(review_calls|plan_unaltered|valid)=' "$x_dir/meta" | tr '\n' ' '
}

check collect-fixed-plan-relative "$(collect_with_plan_ref ../.ab-plans/orderdesk-feed02.md)" "review_calls=1 plan_unaltered=yes valid=yes "
check collect-fixed-plan-dot-relative "$(collect_with_plan_ref ./.ab-plans/orderdesk-feed02.md)" "review_calls=1 plan_unaltered=yes valid=yes "
tilde='~'
check collect-fixed-plan-tilde "$(collect_with_plan_ref "$tilde/clients/.ab-plans/orderdesk-feed02.md")" "review_calls=1 plan_unaltered=yes valid=yes "
check collect-fixed-plan-other-arm "$(collect_with_plan_ref ../.ab-plans/orderdesk-beef99.md)" "review_calls=0 plan_unaltered=no valid=no "
check collect-fixed-plan-bare-dir "$(collect_with_plan_ref ../.ab-plans/)" "review_calls=0 plan_unaltered=no valid=no "
bash -c 'source "$1/bin/lib.sh"; remove_arm "$2"' _ "$kit" "$arm_x"

reg_names=$(arm_names | tr '\n' ' ')
reg_codex=$(entry_for codex)
check arms-registry "$reg_names|$reg_codex" "neon opus codex |codex:gpt-6.2-sol:high"

rot_out=$(REVIEW_RUNNER="$kit/test-support/stub-runner.sh" "$kit/bin/replay.sh" --runs 3 --arms "neon opus codex" --results "$tmp/r-rot")
rot_dir=$(printf '%s\n' "$rot_out" | sed -n 's/^REPLAY_DIR=//p')
rot_firsts=$(awk -F'\t' '$4 == "yes" && !seen[$3]++ { printf "%s ", $2 }' "$rot_dir/index.tsv")
rot_pos=$(awk -F'\t' '$4 == "yes" { p = ++pos[$3]; count[$2 ":" p]++ } END { ok = 1; split("neon opus codex", a, " "); for (i in a) for (p = 1; p <= 3; p++) if (count[a[i] ":" p] != 1) ok = 0; print ok }' "$rot_dir/index.tsv")
check rotation "$rot_firsts|$rot_pos" "neon opus codex |1"

b7_out=$(REVIEW_RUNNER="$kit/test-support/stub-runner.sh" "$kit/bin/replay.sh" --runs 1 --plan plans/replay-plan-v7.md --results "$tmp/r-bug7")
b7_dir=$(printf '%s\n' "$b7_out" | sed -n 's/^REPLAY_DIR=//p')
b7_first_meta=$(find "$b7_dir" -maxdepth 1 -name '*.meta' | sort | head -1)
b7_has_plan=$(grep -qxF 'plan=plans/replay-plan-v7.md' "$b7_first_meta" && echo yes || echo no)
check bug7-plan-meta "$b7_has_plan" "yes"

if [ "$fail" -eq 0 ]; then echo "selftest: ok"; exit 0; fi
echo "selftest: FAIL"
exit 1
