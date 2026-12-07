# Full-run orchestration helpers

These four scripts under `benchmarks/plan-review/tools/full-run/` are run-specific helpers from the v8 fixed-plan sweep that automate launching and monitoring two `AutoAgent` panes via `herdr`.
They are provided as a reference for how the v8 pairs were driven.
You do not need `herdr` or these scripts to reproduce full runs - starting `claude --agent AutoAgent` interactively in each arm folder (using the `LAUNCH=` command printed by `bin/preflight.sh`) works identically.
These helpers drive the `neon` and `opus` pair only; other arms (such as `codex`) follow [docs/RERUN.md](../../../docs/RERUN.md).

## Scripts

- `pair8.sh <pair-number>` - creates two randomized arm repos, runs `bin/preflight.sh --fixed-plan plans/replay-plan-v7.md` for `neon` and `opus`, splits two `herdr` panes in the arm directories, verifies `BUILDER` is unset, and launches both `AutoAgent` sessions. (Scrubbed to default `C` to `${ARM_PARENT:-$HOME/ab-review-arms}`, `W` to `${WORK_DIR:-/tmp/ab-v8}`, and the kit root via `git rev-parse --show-toplevel`; `wE:p23` is the parent pane handle from the author's `herdr` session.)
- `trustwait.sh <neon-pane> <opus-pane> [timeout-seconds]` - polls both `herdr` panes until the Claude Code folder-trust prompt clears and both panes show their effort indicator.
- `go8.sh <pair-number>` - verifies `"with medium effort"` in each pane's status line, writes `results/full-v8/effort/<arm>.observed`, and sends `/goal <request>` to both `AutoAgent` sessions.
- `poll8.sh <neon-pane> <opus-pane> [slice-seconds]` - polls `herdr agent get` and `herdr pane read` until both agents stop working or a permission/question prompt appears.
