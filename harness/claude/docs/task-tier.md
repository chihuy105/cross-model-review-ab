# Task tier

AutoAgent fixes one tier per task at plan time, right after the Change Map, from this file.
One rule keeps both agents on the same review depth for the same kind of change.

## Rule

The tier is `risk` when the plan has any of: a change to backend or server-side code, a change to an AI or model service, an architectural change (a new service, module boundary, queue or data flow), a database schema change or migration, money (pricing, billing, credits or payments), auth, permissions or security, a change to a public or cross-service API contract, a new user flow, work across more than one service, or a bug whose root cause is not yet confirmed.
Otherwise it is `docs` when every file in the Change Map is documentation (docs, a README, or other Markdown that no build ships), `small` when the change is copy, config or style, or its Change Map has at most 3 files, and `default` for everything else.
The risk conditions are checked first, so a two-file payment change is `risk`, never `small`.

## Effects

- Plan review: a `risk` task resolves its reviewers with `~/.claude/bin/review-chain chain plan --tier risk` (external-agent-review's `tier=risk` argument), which raises the primary and backup reviewer one effort step; an agy reviewer never goes past high and a `none` backup stays none. Every other tier reviews on the plain chain.
- Build, E2E and capture review: the same routed chains at every tier - `~/.claude/bin/agent-build.sh`, `~/.claude/bin/agent-run.sh --agent E2EAgent`, `~/.claude/bin/review-chain chain ui`. The builder's small form follows `buildagent-payload`'s sizing rule, not the tier.
