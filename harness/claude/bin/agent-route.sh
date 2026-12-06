#!/bin/sh
case "${1:-}" in build|e2e|review) ;; *) echo "usage: agent-route.sh <build|e2e|review>" >&2; exit 2 ;; esac

role="$1"
fail() { echo "ROUTE_ERROR: $1" >&2; exit 3; }
emit() { if [ "$role" = review ]; then echo codex; elif [ "$1" = opencode ] && [ "$role" = e2e ]; then echo agy; else echo "$1"; fi; }
real() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }

nl='
'
routes="${AGENT_ROUTES:-$HOME/.claude/agent-routes.conf}"
rules=""
if [ -e "$routes" ]; then
  rules=$(awk -v home="$HOME" -v file="$routes" '
    { sub(/\r$/, "") }
    /^[[:space:]]*(#.*)?$/ { next }
    {
      where = file ":" NR ": "
      if (NF != 3) { print "ERR " where "expected <path|remote> <prefix> <codex|agy|opencode|claude>"; exit }
      kind = $1; prefix = $2; engine = $3
      if (kind != "path" && kind != "remote") { print "ERR " where "unknown kind " kind; exit }
      if (engine != "codex" && engine != "agy" && engine != "opencode" && engine != "claude") { print "ERR " where "unknown engine " engine; exit }
      if (kind == "path") {
        if (substr(prefix, 1, 2) == "~/") prefix = home substr(prefix, 2)
        if (substr(prefix, 1, 1) != "/") { print "ERR " where "path prefix must be absolute"; exit }
      } else {
        prefix = tolower(prefix)
        if (prefix ~ /:\/\// || prefix ~ /@/) { print "ERR " where "remote prefix must be host/path, no scheme or user"; exit }
      }
      while (length(prefix) > 1 && substr(prefix, length(prefix)) == "/") prefix = substr(prefix, 1, length(prefix) - 1)
      if ((kind " " prefix) in seen) { print "ERR " where "duplicates line " seen[kind " " prefix]; exit }
      seen[kind " " prefix] = NR
      print kind " " prefix " " engine
    }' "$routes") || fail "cannot read $routes"
  case "$rules" in *"ERR "*) fail "${rules##*ERR }" ;; esac
fi

cwd=$(pwd -P)
top=""
main=""
if t=$(git rev-parse --show-toplevel 2>/dev/null); then
  top=$(real "$t")
  m=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  [ -n "$m" ] && main=$(real "$m")
fi

if [ -n "$top" ]; then dirs="$top$nl$main"; else dirs="$cwd"; fi
IFS=$nl
for d in $dirs; do
  for f in "$d/AGENTS.md" "$d/CLAUDE.md"; do
    [ -f "$f" ] || continue
    n=$(grep -n -i -E -m1 '^[-*[:space:]]*builder[[:space:]]*:' "$f" | cut -d: -f1)
    [ -n "$n" ] && fail "$f:$n carries a Builder line; engine routing lives in $routes - delete the line and add a rule there"
  done
done
unset IFS

builder_pick=""
if [ -n "${BUILDER:-}" ]; then
  case "$BUILDER" in
    codex|agy|opencode) builder_pick="$BUILDER" ;;
    claude) echo "claude env"; exit 0 ;;
    *) fail "BUILDER=$BUILDER is not codex, agy, opencode, or claude" ;;
  esac
fi

remotes=""
[ -n "$top" ] && remotes=$(git config --get-regexp '^remote\..*\.url$' 2>/dev/null | awk '{print $2}' | tr 'A-Z' 'a-z' | sed -E -e 's#/+$##' -e 's#\.git$##' -e 's#^[a-z][a-z0-9+.-]*://##' -e 's#^[^@/]*@##' -e 's#^([^/:]+):[0-9]+/#\1/#' -e 's#^([^/:]+):#\1/#')
paths="$cwd$nl$top$nl$main"

best=""
tie=""
score=-1
IFS=$nl
for rule in $rules; do
  kind=${rule%% *}
  rest=${rule#* }
  prefix=${rest%% *}
  engine=${rest#* }
  if [ "$kind" = path ]; then p=$(real "$prefix"); list=$paths; weight=2; else p=$prefix; list=$remotes; weight=1; fi
  for c in $list; do
    case "$c/" in
      "${p%/}/"*)
        s=$((weight * 100000 + ${#p}))
        if [ "$s" -gt "$score" ]; then score=$s; best=$engine; tie=""
        elif [ "$s" -eq "$score" ] && [ "$engine" != "$best" ]; then tie=$engine; fi
        break ;;
    esac
  done
done
unset IFS

[ -n "$tie" ] && fail "two rules of equal length pick $best and $tie for $cwd - lengthen one prefix or remove one"
[ -n "$builder_pick" ] && [ "$best" != claude ] && { emit "$builder_pick"; exit 0; }
case "$best" in
  claude) echo "claude registry" ;;
  "")
    state_file="${AGENT_ENGINE_FILE:-$HOME/.claude/state/engine}"
    default_engine=""
    [ -f "$state_file" ] && default_engine=$(tr -d '[:space:]' < "$state_file")
    case "$default_engine" in
      ""|agy) emit agy ;;
      codex) emit codex ;;
      opencode) emit opencode ;;
      *) fail "$state_file holds '$default_engine', not codex, agy, or opencode - run /engine to set it again" ;;
    esac ;;
  *) emit "$best" ;;
esac
