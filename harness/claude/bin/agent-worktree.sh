#!/usr/bin/env bash
set -uo pipefail

bin=$(cd "$(dirname "$0")" && pwd -P)

die() { echo "agent-worktree: $*" >&2; exit 1; }
usage() { echo "usage: agent-worktree.sh busy | shared <pid> | wait [--max <seconds>] | lock <agent> <pid> [<account> <data>] [--exclusive] | unlock <pid> | hold <agent> [<account> <data>] [--ttl <seconds>] | release <pid> | create | remove <worktree> | conv <conversation> [worktree]" >&2; exit 2; }
gitdir() { git rev-parse --absolute-git-dir 2>/dev/null || die "not a git repository"; }
common_dir() { (cd "${1:-.}" && cd "$(git rev-parse --git-common-dir)" && pwd -P); }
started() { ps -o lstart= -p "$1" 2>/dev/null | awk '{$1=$1; print}'; }
field() { printf '%s\n' "$1" | tr '|' '\n' | sed -n "s/^$2=//p"; }
live() { local pid; pid=$(field "$1" pid); [ -n "$pid" ] && [ "$(started "$pid")" = "$(field "$1" start)" ]; }
e2e() { case "$1" in E2EAgent|E2EMobileAgent) return 0 ;; esac; return 1; }
valid() { [ -z "$1" ] || [[ $1 =~ ^[A-Za-z0-9._-]+$ ]] || die "invalid account or data area: $1"; }

owners() {
  local gd e cur
  gd=$(gitdir)
  for e in "$gd/agent-busy" "$gd/agent-busy.d"/*; do
    [ -L "$e" ] || continue
    cur=$(readlink "$e") || continue
    if live "$cur"; then
      printf '%s\n' "$cur"
    elif [ "$(readlink "$e" 2>/dev/null)" = "$cur" ]; then
      rm -f "$e"
    fi
  done
}

others() {
  local skip="${1:-}" cur
  while IFS= read -r cur; do
    [ -n "$skip" ] && [ "$(field "$cur" pid)" = "$skip" ] && continue
    printf '%s\n' "$cur"
  done < <(owners)
}

fits() {
  local rule="$1" skip="${2:-}"
  case "$rule" in
    always) return 0 ;;
    exclusive) [ -z "$(others "$skip")" ] ;;
    *) return 1 ;;
  esac
}

take() {
  local agent="$1" pid="$2" account="$3" data="$4" rule="$5" start entry d
  valid "$account"
  valid "$data"
  start=$(started "$pid")
  [ -n "$start" ] || die "no such process: $pid"
  entry="pid=$pid|start=$start|agent=$agent|account=$account|data=$data|since=$(date +%s)|cwd=$(pwd -P)"
  d="$(gitdir)/agent-busy.d"
  mkdir -p "$d"
  owners >/dev/null
  ln -s "$entry" "$d/$pid" 2>/dev/null || return 1
  fits "$rule" "$pid" && return 0
  rm -f "$d/$pid"
  return 1
}

cmd_busy() {
  local all
  all=$(owners | tr '|' ' ' | awk 'NR > 1 { printf " ; " } { printf "%s", $0 }')
  if [ -n "$all" ]; then echo "busy $all"; else echo free; fi
}

cmd_shared() {
  others "${1:?pid}" | tr '|' ' ' | awk 'NR > 1 { printf " ; " } { printf "%s", $0 }'
  echo
}

cmd_wait() {
  local max=3600 poll="${AGENT_WAIT_POLL:-10}" t0=$SECONDS
  while [ $# -gt 0 ]; do
    case "$1" in
      --max) [ $# -ge 2 ] || usage; max="$2"; shift 2 ;;
      *) usage ;;
    esac
  done
  case "$max" in ''|*[!0-9]*) usage ;; esac
  gitdir >/dev/null
  until fits exclusive; do
    [ $((SECONDS - t0)) -ge "$max" ] && { echo "still busy after ${max}s: $(cmd_busy)"; return 1; }
    sleep "$poll"
  done
  echo free
}

cmd_lock() {
  local agent="${1:?agent}" pid="${2:?pid}" account="" data="" rule=exclusive
  shift 2
  if [ $# -ge 2 ] && [ "${1#--}" = "$1" ]; then account="$1"; data="$2"; shift 2; fi
  e2e "$agent" && rule=always
  while [ $# -gt 0 ]; do
    case "$1" in
      --exclusive) rule=exclusive; shift ;;
      *) usage ;;
    esac
  done
  take "$agent" "$pid" "$account" "$data" "$rule"
}

cmd_unlock() {
  local pid="${1:?pid}" gd cur
  gd=$(gitdir)
  rm -f "$gd/agent-busy.d/$pid"
  cur=$(readlink "$gd/agent-busy" 2>/dev/null) || return 0
  [ "$(field "$cur" pid)" = "$pid" ] && rm -f "$gd/agent-busy"
  return 0
}

cmd_hold() {
  local agent="${1:-}" account="" data="" ttl=7200 pid
  case "$agent" in BuildAgent|E2EAgent|E2EMobileAgent) shift ;; *) usage ;; esac
  if [ $# -ge 2 ] && [ "${1#--}" = "$1" ]; then account="$1"; data="$2"; shift 2; fi
  while [ $# -gt 0 ]; do
    case "$1" in
      --ttl) [ $# -ge 2 ] || usage; ttl="$2"; shift 2 ;;
      *) usage ;;
    esac
  done
  case "$ttl" in ''|*[!0-9]*) usage ;; esac
  if [ "$agent" = BuildAgent ]; then [ -z "$account$data" ] || usage; fi
  valid "$account"
  valid "$data"
  gitdir >/dev/null
  nohup /usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "agent-worktree: exec failed: $!\n"' sleep "$ttl" </dev/null >/dev/null 2>&1 &
  pid=$!
  if take "$agent" "$pid" "$account" "$data" always; then echo "$pid"; return 0; fi
  kill "$pid" 2>/dev/null
  cmd_busy
  return 1
}

cmd_release() {
  local pid="${1:?pid}" gd cur
  gd=$(gitdir)
  cur=$(readlink "$gd/agent-busy.d/$pid" 2>/dev/null || readlink "$gd/agent-busy" 2>/dev/null)
  cmd_unlock "$pid"
  [ -n "$cur" ] && [ "$(field "$cur" pid)" = "$pid" ] && live "$cur" || return 0
  case "$(ps -o comm= -p "$pid" 2>/dev/null | awk '{$1=$1; print}')" in sleep|*/sleep) kill "$pid" 2>/dev/null ;; esac
  return 0
}

cmd_create() {
  local root common branch id wt rel dir tool
  root=$(git rev-parse --show-toplevel 2>/dev/null) || die "not a git repository"
  root=$(cd "$root" && pwd -P)
  common=$(common_dir "$root")
  branch=$(git -C "$root" symbolic-ref --short -q HEAD) || die "detached HEAD: no branch to merge back into"
  id="$(date +%Y%m%d-%H%M%S)-$$"
  wt="$root/.claude/worktrees/$id"
  mkdir -p "$common/info"
  grep -qxF '/.claude/worktrees/' "$common/info/exclude" 2>/dev/null || printf '\n/.claude/worktrees/\n' >> "$common/info/exclude"
  git -C "$root" worktree add -q -b "agent/$id" "$wt" HEAD >&2 || die "git worktree add failed"
  printf 'root=%s\nbranch=%s\nbase=%s\n' "$root" "$branch" "$(git -C "$root" rev-parse HEAD)" > "$(git -C "$wt" rev-parse --absolute-git-dir)/agent-origin"
  "$bin/link-worktree-agent-files.sh" "$wt" >&2
  (cd "$root" && {
    find . -maxdepth 4 \( -path ./.git -o -path ./.claude/worktrees \) -prune -o \( -name node_modules -o -name .venv \) -type d -prune -print
    find . -maxdepth 3 \( -path ./.git -o -path ./.claude/worktrees -o -name node_modules \) -prune -o -name '.env*' -type f -print
  }) | while IFS= read -r rel; do
    rel=${rel#./}
    [ -d "$wt/$(dirname "$rel")" ] && [ ! -e "$wt/$rel" ] && [ ! -L "$wt/$rel" ] && ln -s "$root/$rel" "$wt/$rel"
  done
  (cd "$root" && find . -maxdepth 3 \( -path ./.git -o -path ./.claude/worktrees -o -name node_modules \) -prune -o -name pubspec.yaml -type f -print) | while IFS= read -r rel; do
    rel=${rel#./}
    dir=$(dirname "$rel")
    [ -d "$root/$dir/.dart_tool" ] || continue
    tool=dart
    grep -q 'sdk: flutter' "$root/$rel" && tool=flutter
    (cd "$wt/$dir" && "$tool" pub get --offline >&2) || echo "agent-worktree: $tool pub get --offline failed in $dir" >&2
  done
  printf '%s\n' "$wt"
}

cmd_remove() {
  local wt="${1:?worktree}" gd root branch l f dir
  [ -d "$wt" ] || die "no such worktree: $wt"
  wt=$(cd "$wt" && pwd -P)
  gd=$(git -C "$wt" rev-parse --absolute-git-dir 2>/dev/null) || die "not a worktree: $wt"
  root=$(sed -n 's/^root=//p' "$gd/agent-origin" 2>/dev/null)
  [ -n "$root" ] || die "refusing: $wt was not made by agent-worktree.sh create"
  branch=$(git -C "$wt" symbolic-ref --short -q HEAD) || die "worktree has no branch: $wt"
  git -C "$root" merge-base --is-ancestor "$branch" HEAD || die "refusing: $branch is not merged into $root"
  find "$wt" -maxdepth 5 -type l | while IFS= read -r l; do
    case "$(readlink "$l")" in "$root"/*) rm -f "$l" ;; esac
  done
  git -C "$root" worktree remove --force "$wt" || die "git worktree remove failed"
  git -C "$root" branch -d "$branch" >/dev/null || die "git branch -d $branch failed"
  dir="$(common_dir "$root")/agent-conv"
  for f in "$dir"/*; do
    [ -f "$f" ] && [ "$(cat "$f")" = "$wt" ] && rm -f "$f"
  done
  return 0
}

cmd_conv() {
  local id="${1:?conversation}" dir
  dir="$(common_dir)/agent-conv"
  if [ $# -ge 2 ]; then mkdir -p "$dir" && printf '%s\n' "$2" > "$dir/$id"; return; fi
  [ -f "$dir/$id" ] && [ -d "$(cat "$dir/$id")" ] && cat "$dir/$id"
  return 0
}

case "${1:-}" in
  busy) cmd_busy ;;
  shared) shift; cmd_shared "$@" ;;
  wait) shift; cmd_wait "$@" ;;
  lock) shift; cmd_lock "$@" ;;
  unlock) shift; cmd_unlock "$@" ;;
  hold) shift; cmd_hold "$@" ;;
  release) shift; cmd_release "$@" ;;
  create) cmd_create ;;
  remove) shift; cmd_remove "$@" ;;
  conv) shift; cmd_conv "$@" ;;
  *) usage ;;
esac

