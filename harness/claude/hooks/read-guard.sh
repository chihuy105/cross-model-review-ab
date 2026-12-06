#!/bin/bash
input=$(cat)
[ "${READ_GUARD_OFF:-}" = 1 ] && exit 0
[ -n "${FM_TASK_ID:-}" ] && exit 0
eval "$(jq -r '@sh "agent_id=\(.agent_id // "") session=\(.session_id // "") tool=\(.tool_name // "") cwd=\(.cwd // "") cmd=\(.tool_input.command // "") fp=\(.tool_input.file_path // "") sub=\(.tool_input.subagent_type // "")"' <<<"$input" 2>/dev/null)" || exit 0
[ -n "${agent_id:-}" ] && exit 0
[[ ${session:-} =~ ^[A-Za-z0-9._-]+$ ]] || exit 0
dir="${READ_GUARD_DIR:-${TMPDIR:-/tmp}/read-guard}"
marker="$dir/$session"
[ -n "${cwd:-}" ] || cwd=$PWD
parser="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/shell-commands.awk"

log() { mkdir -p "$dir" 2>/dev/null; printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$session" "$tool" "$1" >> "$dir/decisions.log" 2>/dev/null; }
mark() { mkdir -p "$dir" 2>/dev/null && : > "$marker" && log "marker $1"; }
deny() {
  log "deny $1"
  jq -cn --arg r "[read-guard] Not a permission problem and not for the user: $1 is product code, and this session already dispatched a builder, so the supervisor reads no product code (AutoAgent Step 4.5, Blocked calls). Send the question to ExploreAgent with a self-contained brief, or put the claim into the fix brief as 'confirm <claim> at <path>; fix it only when confirmed'. Never retry the read reworded. READ_GUARD_OFF=1 lifts this guard for the session." '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

case "$tool" in
  Agent)
    [ "$sub" = BuildAgent ] && mark agent
    exit 0 ;;
  Bash|Read) ;;
  *) exit 0 ;;
esac

marked=0
[ -f "$marker" ] && marked=1
parsed=
if [ "$tool" = Bash ]; then
  if [ "$marked" = 1 ] || [[ $cmd == *agent-build.sh* || $cmd == *agent-run.sh* ]]; then
    parsed=$(printf '%s\n' "$cmd" | awk -f "$parser" 2>/dev/null)
  fi
  case $'\n'"$parsed" in
    *$'\n'build$'\t'*|*$'\n'resume$'\t'*) mark bash ;;
  esac
fi
[ "$marked" = 1 ] || exit 0

canon() {
  local p=$1
  [ -e "$p" ] || return 1
  if [ -d "$p" ]; then (cd "$p" 2>/dev/null && pwd -P)
  else (cd "$(dirname "$p")" 2>/dev/null && printf '%s/%s\n' "$(pwd -P)" "$(basename "$p")"); fi
}
home_claude=$(canon "$HOME/.claude" 2>/dev/null || true)

repo_root() {
  local d=$1 out
  [ -d "$d" ] || d=$(dirname "$d")
  if out=$(git -C "$d" rev-parse --show-toplevel 2>&1); then
    canon "$out" || echo "?"
    return 0
  fi
  case "$out" in *"not a git repository"*) return 1 ;; esac
  echo "?"
}

allowed() {
  local p=$1 r
  [ -n "$home_claude" ] && case "$p" in "$home_claude"|"$home_claude"/*) return 0 ;; esac
  r=$(repo_root "$p") || return 0
  [ "$r" = "?" ] && return 1
  case "$p" in
    "$r") return 1 ;;
    "$r"/docs|"$r"/docs/*|"$r"/.claude|"$r"/.claude/*|"$r"/.e2e-captures|"$r"/.e2e-captures/*|"$r"/.gitnexus|"$r"/.gitnexus/*) return 0 ;;
    "$r"/*/*) return 1 ;;
    "$r"/*.md) return 0 ;;
    "$r"/*) return 1 ;;
  esac
  return 0
}

resolve() {
  local t=$1 base=$2
  t=${t#\'}; t=${t%\'}; t=${t#\"}; t=${t%\"}
  case "$t" in
    ''|-*|*'$'*|*'`'*) return 1 ;;
    '~'|'~/'*) t="$HOME${t#\~}" ;;
    /*) ;;
    *) t="$base/$t" ;;
  esac
  canon "$t"
}

if [ "$tool" = Read ]; then
  [ -n "$fp" ] || exit 0
  c=$(resolve "$fp" "$cwd") || exit 0
  allowed "$c" && exit 0
  deny "$fp"
fi

ecwd=$cwd
while IFS=$'\t' read -ra toks; do
  case "${toks[1]:-}" in
    cd) d=$(resolve "${toks[3]:-}" "$ecwd") && ecwd=$d; continue ;;
    cat|sed|head|tail|grep|egrep|fgrep|rg|awk|less|more|bat) ;;
    *) continue ;;
  esac
  j=3
  while [ $j -lt ${#toks[@]} ]; do
    c=$(resolve "${toks[$j]}" "$ecwd") && ! allowed "$c" && deny "${toks[$j]}"
    j=$((j+1))
  done
done <<<"$parsed"
exit 0
