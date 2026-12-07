#!/usr/bin/env bash
W=${WORK_DIR:-/tmp/ab-v8}
R="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/results/full-v8/effort"
read NA PNE OA POE < "$W/pair8-$1.txt"
for x in "$NA $PNE" "$OA $POE"; do set -- $x
  line=$(herdr pane read "$2" --lines 40 --source recent-unwrapped | grep -m1 "with medium effort")
  if [ -n "$line" ]; then printf 'observed=medium\n%s\n' "$line" > "$R/$(basename "$1").observed"; echo "$1: $line"; else echo "$1: NO medium evidence"; exit 1; fi
done
grep -c "$NA\|$(basename $NA)" "$W/req8-n.txt" "$W/req8-o.txt"
herdr agent prompt "$PNE" "/goal $(cat $W/req8-n.txt)" > /dev/null; herdr agent prompt "$POE" "/goal $(cat $W/req8-o.txt)" > /dev/null
date +%s > "$W/pairstart.txt"; date
