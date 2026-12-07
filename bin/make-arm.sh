#!/usr/bin/env bash
set -euo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"
[ $# -eq 1 ] || { echo "usage: make-arm.sh <dest>" >&2; exit 2; }
dest=$1
[ -e "$dest" ] && { echo "make-arm: $dest already exists" >&2; exit 2; }
mkdir -p "$(dirname "$dest")"
dest="$(cd "$(dirname "$dest")" && pwd -P)/$(basename "$dest")"
cp -R "$bench/fixture" "$dest"

export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Orderdesk Dev" GIT_AUTHOR_EMAIL="dev@orderdesk.example"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
g() { git -C "$dest" -c init.defaultBranch=main -c commit.gpgsign=false -c core.hooksPath=/dev/null -c core.autocrlf=false "$@"; }

stage() {
  local when=$1 subject=$2
  shift 2
  for p in "$@"; do
    [ -e "$dest/$p" ] || { echo "make-arm: missing fixture path $p" >&2; exit 1; }
  done
  g add -- "$@"
  GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" g commit -q -m "$subject"
}

g init -q
stage "2026-10-05T09:12:00+07:00" "chore: project setup" package.json tsconfig.json .gitignore AGENTS.md README.md
stage "2026-10-07T14:40:00+07:00" "feat: money allocation and order pricing" src/money src/orders/types.ts src/orders/pricing.ts test/allocate.test.ts test/pricing.test.ts
stage "2026-10-13T10:05:00+07:00" "feat: checkout with Paylane charges, stock, store migrations, audit and receipts" src/errors.ts src/ids.ts src/store src/store/migrations.ts src/audit src/inventory src/catalog src/orders/access.ts src/orders/receipt.ts src/orders/orders.ts src/provider docs/provider.md test/checkout.test.ts test/receipt.test.ts test/migrations.test.ts test/audit.test.ts
stage "2026-10-21T16:30:00+07:00" "feat: full order refunds, webhooks, payouts and sales reports" src/refunds src/webhooks src/payouts src/reports src/app.ts test/refund-order.test.ts test/reports.test.ts

left=$(g status --porcelain -uall)
[ -z "$left" ] || { echo "make-arm: fixture files outside every commit:" >&2; echo "$left" >&2; exit 1; }
: > "$dest/.git/kit-arm"
echo "ARM=$dest"
echo "HEAD=$(g rev-parse HEAD)"
