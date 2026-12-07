#!/usr/bin/env bash
# poll8.sh paneN paneO seconds
s=$(date +%s)
st() { herdr agent get "$1" | grep -o '"agent_status":"[a-z]*"' | cut -d'"' -f4; }
while :; do
  for p in "$1" "$2"; do herdr pane read "$p" --lines 25 2>&1 | grep -qi "pane_not_found" && { echo "PANE_GONE $p"; exit 2; }
    herdr pane read "$p" --lines 25 | grep -qi "Enter to select\|Do you want\|Esc to cancel" && { echo "PROMPT $p"; herdr pane read "$p" --lines 20; exit 3; }; done
  a=$(st "$1"); b=$(st "$2")
  if [ "$a" != working ] && [ "$b" != working ]; then sleep 45; a=$(st "$1"); b=$(st "$2"); [ "$a" != working ] && [ "$b" != working ] && { echo "BOTH_STOPPED $a $b"; exit 0; }; fi
  [ $(( $(date +%s)-s )) -gt "$3" ] && { echo "SLICE $a $b"; exit 0; }
  sleep 30
done
