#!/usr/bin/env bash
# Symlink a repo's agent-facing files into a linked git worktree.
#
# AGENTS.md and .agents/ are often deliberately untracked, so they exist only in
# the main checkout and a worktree starts without them. An agent working there
# then concludes the project has no skills. This points them back at the main
# checkout with absolute symlinks, which survive any cwd.
#
# Usage: link-worktree-agent-files.sh [worktree-path]    (default: cwd)
set -euo pipefail

target="${1:-$PWD}"
cd "$target"

if ! common=$(git rev-parse --git-common-dir 2>/dev/null); then
  printf 'not a git repository: %s\n' "$target" >&2
  exit 1
fi
common=$(cd "$common" && pwd -P)
main=$(dirname "$common")
# Link at the worktree's top level: from a subdirectory the files would land beside the code.
top=$(cd "$(git rev-parse --show-toplevel)" && pwd -P)

if [ "$main" = "$top" ]; then
  printf 'this is the main checkout, nothing to link\n'
  exit 0
fi
cd "$top"

link() { # $1 = path relative to the repo root
  local rel="$1" src="$main/$1"
  [ -e "$src" ] || return 0
  if [ -e "$rel" ] || [ -L "$rel" ]; then
    printf 'skip   %s (already present)\n' "$rel"
    return 0
  fi
  mkdir -p "$(dirname "$rel")"
  ln -s "$(cd "$(dirname "$src")" && pwd -P)/$(basename "$src")" "$rel"
  printf 'linked %s\n' "$rel"
}

link AGENTS.md
link CLAUDE.md
link .agents
link .claude/skills
link .claude/rules
# Hooks and permissions live here, so a worktree without it starts with neither.
link .claude/settings.local.json
