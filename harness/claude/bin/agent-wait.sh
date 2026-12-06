#!/usr/bin/env bash
set -uo pipefail

ceiling=600
case "${BASH_MAX_TIMEOUT_MS:-}" in
  ''|*[!0-9]*) ;;
  *) [ $((10#$BASH_MAX_TIMEOUT_MS / 1000)) -gt "$ceiling" ] && ceiling=$((10#$BASH_MAX_TIMEOUT_MS / 1000)) ;;
esac
limit=$((ceiling - 60))
[ "$limit" -gt 3000 ] && limit=3000

job="${1:-}"
if [ -z "$job" ] || [ ! -f "$job/prompt" ]; then
  echo "usage: agent-wait.sh <job dir from a WAIT= line> (env: AGENT_RUN_WAIT seconds to wait, default and maximum $limit - 60 s under the Bash ceiling BASH_MAX_TIMEOUT_MS sets, never over 3000 so the next turn stays inside the 1-hour prompt cache)" >&2
  exit 2
fi
cap="${AGENT_RUN_WAIT:-$limit}"
case "$cap" in ''|*[!0-9]*) echo "agent-wait.sh: AGENT_RUN_WAIT must be whole seconds; the run is still going - wait with ~/.claude/bin/agent-wait.sh $job"; printf 'WAIT=%s\nEXIT=2\n' "$job"; exit 2 ;; esac
if [ "$((10#$cap))" -lt 1 ] || [ "$((10#$cap))" -gt "$limit" ]; then
  echo "agent-wait.sh: AGENT_RUN_WAIT must be 1-$limit seconds; the run is still going - wait with ~/.claude/bin/agent-wait.sh $job"
  printf 'WAIT=%s\nEXIT=2\n' "$job"
  exit 2
fi
cap=$((10#$cap))

name() { cat "$job/agent" 2>/dev/null || echo agent; }
dead() {
  [ -s "$job/output" ] && cat "$job/output"
  echo "RUN_ERROR: the detached $(name) run $1 ended without an exit code"
  printf 'WAIT=%s\nEXIT=10\n' "$job"
  exit 10
}

start=$SECONDS
pid=""
while [ ! -f "$job/exit" ]; do
  pid=$(cat "$job/pid" 2>/dev/null)
  if [ -n "$pid" ]; then
    if ! kill -0 "$pid" 2>/dev/null; then
      [ -f "$job/exit" ] && break
      dead "(pid $pid)"
    fi
  elif [ $((SECONDS - start)) -ge 10 ]; then
    dead "(it never started)"
  fi
  if [ $((SECONDS - start)) -ge "$cap" ]; then
    echo "PENDING: $(name) run still going after ${cap}s - wait again with ~/.claude/bin/agent-wait.sh $job; stop it with kill -- -$pid"
    printf 'WAIT=%s\nEXIT=9\n' "$job"
    exit 9
  fi
  sleep 0.5
done
cat "$job/output"
exit "$(cat "$job/exit")"
