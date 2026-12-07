#!/usr/bin/env bash
PN=$1; PO=$2; limit=${3:-3600}
start=$(date +%s)
while :; do
  a=$(herdr pane read "$PN" --lines 40 2>&1); b=$(herdr pane read "$PO" --lines 40 2>&1)
  da=0; db=0
  echo "$a" | grep -q "Quick safety check" && da=1
  echo "$b" | grep -q "Quick safety check" && db=1
  case "$a$b" in *pane_not_found*) echo "PANE_GONE"; exit 2;; esac
  if [ $da -eq 0 ] && [ $db -eq 0 ] && echo "$a" | grep -q "effort" && echo "$b" | grep -q "effort"; then echo "TRUST_ANSWERED after $(( $(date +%s)-start ))s"; exit 0; fi
  [ $(( $(date +%s)-start )) -gt "$limit" ] && { echo "STILL_WAITING after $(( $(date +%s)-start ))s (neon=$da opus=$db)"; exit 0; }
  sleep 30
done
