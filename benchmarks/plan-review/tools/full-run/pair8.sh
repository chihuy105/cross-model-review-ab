#!/usr/bin/env bash
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)" || exit 1
P=$1
R="$(pwd -P)/results/full-v8"
C=${ARM_PARENT:-$HOME/ab-review-arms}
W=${WORK_DIR:-/tmp/ab-v8}
mkdir -p "$R"
A1=$C/orderdesk-$(openssl rand -hex 3); A2=$C/orderdesk-$(openssl rand -hex 3)
bin/make-arm.sh "$A1" > /dev/null; bin/make-arm.sh "$A2" > /dev/null
if [ $(( $(od -An -N1 -tu1 /dev/urandom) % 2 )) -eq 0 ]; then N=$A1; O=$A2; else N=$A2; O=$A1; fi
echo "NEON_ARM=$N"; echo "OPUS_ARM=$O"
env -u BUILDER PLANNER_EFFORT=medium bin/preflight.sh --results "$R" --fixed-plan plans/replay-plan-v7.md "$N" neon > "$W/pf8-n.out"; echo "neon preflight rc=$?"
env -u BUILDER PLANNER_EFFORT=medium bin/preflight.sh --results "$R" --fixed-plan plans/replay-plan-v7.md "$O" opus > "$W/pf8-o.out"; echo "opus preflight rc=$?"
grep -c ': ok' "$W/pf8-n.out" "$W/pf8-o.out"
if grep -q "FAIL" "$W/pf8-n.out" "$W/pf8-o.out"; then echo "PREFLIGHT_FAILED"; grep -h FAIL "$W"/pf8-*.out; exit 1; fi
grep -h "FAIL\|WARN" "$W"/pf8-*.out
sed -n '/^REQUEST_BEGIN$/,/^REQUEST_END$/p' "$W/pf8-n.out" | sed '1d;$d' > "$W/req8-n.txt"
sed -n '/^REQUEST_BEGIN$/,/^REQUEST_END$/p' "$W/pf8-o.out" | sed '1d;$d' > "$W/req8-o.txt"
wc -c "$W/req8-n.txt" "$W/req8-o.txt"
PN=$(herdr pane split wE:p23 --direction down --cwd "$N" --no-focus | python3 -I -c "import json,sys;print(json.load(sys.stdin)['result']['pane']['pane_id'])")
PO=$(herdr pane split wE:p23 --direction down --cwd "$O" --no-focus | python3 -I -c "import json,sys;print(json.load(sys.stdin)['result']['pane']['pane_id'])")
echo "NEON_PANE=$PN"; echo "OPUS_PANE=$PO"
printf '%s %s %s %s\n' "$N" "$PN" "$O" "$PO" > "$W/pair8-$P.txt"
sleep 2
herdr pane run "$PN" 'echo BUILDER=${BUILDER:-unset}' > /dev/null; herdr pane run "$PO" 'echo BUILDER=${BUILDER:-unset}' > /dev/null; sleep 1
herdr pane read "$PN" --lines 2; herdr pane read "$PO" --lines 2
herdr pane run "$PN" "$(sed -n 's/^LAUNCH=//p' "$W/pf8-n.out")" > /dev/null
herdr pane run "$PO" "$(sed -n 's/^LAUNCH=//p' "$W/pf8-o.out")" > /dev/null
echo launched
