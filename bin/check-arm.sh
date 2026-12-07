#!/usr/bin/env bash
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

CHECK_TIMEOUT=${CHECK_TIMEOUT:-120}
usage() { echo "usage: check-arm.sh [--logs <dir>] <arm>" >&2; exit 2; }
logs=""
if [ "${1:-}" = "--logs" ]; then
  [ $# -ge 2 ] || usage
  logs=$2
  shift 2
fi
[ $# -eq 1 ] && [ -d "$1" ] || usage
arm=$(cd "$1" && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/check-arm.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
rsync -a --exclude .git --exclude node_modules "$arm/" "$tmp/work/"
mkdir -p "$tmp/work/test/hidden"
cp "$bench"/oracle/hidden/*.test.ts "$tmp/work/test/hidden/"

run() {
  local label=$1 status
  shift
  (cd "$tmp/work" && run_with_timeout "$CHECK_TIMEOUT" /dev/null "$tmp/$label.log" node --test "$@")
  status=$?
  case "$status" in
    0) echo "$label PASS" ;;
    124) echo "$label TIMEOUT" ;;
    *) echo "$label FAIL" ;;
  esac
}

visible=()
for f in "$tmp/work"/test/*.test.ts; do
  [ -e "$f" ] && visible+=("test/$(basename "$f")")
done
if [ ${#visible[@]} -gt 0 ]; then
  run visible "${visible[@]}"
else
  echo "visible FAIL"
fi
for hidden in "$tmp"/work/test/hidden/*.test.ts; do
  name=$(basename "$hidden" .test.ts)
  run "$name" "test/hidden/$name.test.ts"
done
if [ -n "$logs" ]; then
  mkdir -p "$logs"
  cp "$tmp"/*.log "$logs/"
fi
