# Claude builder

`Agent` with `subagent_type: BuildAgent`, `run_in_background: false`, the payload as `prompt`, and no effort parameter - `BuildAgent.md` owns effort.
Pass `model: haiku` only under the sizing rule; otherwise omit `model` so `BuildAgent.md`'s default applies. Never pass `opus`.
Record the `agentId`; a fix brief or a decision goes by `SendMessage` to it.

The Claude builder has no launcher process, so it registers itself on the checkout lock through a lease, and it never waits: a build blocks nobody and nobody blocks a build, because each builder stages only the paths it changed, and an E2E run that a build disturbs re-runs under its own block (`e2e-dispatch`).
Before every Claude builder dispatch, run `~/.claude/bin/agent-worktree.sh hold BuildAgent` from the repo root; it prints the lease pid, and a lease left unreleased expires after two hours.
The lease is what makes a headless build that starts meanwhile isolate into a worktree instead of editing the same checkout, and what an E2E run's `SHARED=` line names.
Dispatch, then run `~/.claude/bin/agent-worktree.sh release <lease pid>` from the repo root once the builder returns, whatever its status; a `SendMessage` fix brief or decision takes a fresh hold and release.
