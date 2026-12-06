# Headless builders (codex, agy, opencode)

`~/.claude/bin/agent-build.sh` runs the engine `~/.claude/bin/agent-route.sh build` picked; the engine's file (`references/codex.md`, `references/agy.md`, or `references/opencode.md`) says how its chain and its conversation id behave.

## Launch

One foreground Bash call with `timeout: 3600000` - never `run_in_background` - from the repo root, the payload verbatim on a quoted heredoc:

    cd <repo root> && ~/.claude/bin/agent-build.sh <<'PAYLOAD_EOF'
    <payload>
    PAYLOAD_EOF

Add `--small` only under the sizing rule; otherwise the launcher's default chain applies. `--print-chain` (with or without `--small`) prints that chain from the repo root without starting a run.
`--chain <harness>:<model>:<effort>[,<entry>...]` replaces the routed engine and the fixed model: `~/.claude/bin/agent-quota.sh` takes one `quota-axi` snapshot, the launcher runs the first entry it shows eligible (harness `codex`, `agy`, `opencode`, or `claude`), and on a quota error - the CLI failing with a usage, rate-limit, 429 or `RESOURCE_EXHAUSTED` message, or a zero exit whose reply carries one and no status line - it runs the same prompt on the next eligible entry, and an entry that exits non-zero with an unusable-model error on the CLI's own error channel (an unknown model, an unavailable variant, a missing subscription) without changing the tree falls to the next entry the same way; when the failed attempt already changed the tree, the next prompt opens with that state and continues from it. The trailer gains `CHAIN=<harness> <model>:<effort>[ after <entry> quota|unavailable ...]` naming what ran. `EXIT=12` with `NEXT=claude:<model>:<effort>` means the chain reached a Claude entry: dispatch the Claude builder per `references/claude.md` with the same payload; `EXIT=13` (`RUN_ERROR: chain exhausted ...`) means every entry is out of quota: stop and report it. A resume under `--chain` lists the entry that owns the conversation first, copied from the previous `CHAIN=` line; a quota error there falls to the next entry with a fresh conversation, so a fix brief stays self-contained. `--chain`, `--model`, and `--small` exclude each other; any two together are a usage error.
An `agy` entry carries its effort in the model id, so the launcher never passes `--effort` to agy: an id ending in `-low`, `-medium` or `-high` must name that same effort or the launcher stops with a usage error before running, so `agy:gemini-4-hydrogen-high:high` is valid and `agy:gemini-4-hydrogen-high:medium` is not.
The launcher detaches the run and waits for it up to 3000 seconds when the session's Bash ceiling allows it (`~/.claude/settings.json` sets `BASH_MAX_TIMEOUT_MS=3600000`) and 540 seconds otherwise - at least 60 seconds under the ceiling, and never past the 1-hour prompt cache - so a finished run's report arrives in this same call and no completion notice follows.
A run still going prints `PENDING: <agent> run still going after <cap>s - wait again with ~/.claude/bin/agent-wait.sh <job dir>; stop it with kill -- -<pid>`, then `WAIT=<job dir>` and `EXIT=9`: call `~/.claude/bin/agent-wait.sh <job dir>` the same foreground way, with `timeout: 3600000`, until a trailer with another `EXIT` arrives.
Never background either call and never poll with `sleep`; an interrupted call leaves the run going, and `agent-wait.sh <job dir>` picks it up again.
If the harness moves either call to the background anyway, wait for its task-notification, `Read` the output file it names, and treat that output as the call's result; never start a second wait on the same job meanwhile.
Never set `AGENT_RUN_WAIT` on a supervisor call; the default already fits the Bash ceiling and the prompt cache, and a value past either is refused with `EXIT=2` and a `WAIT=` line to wait on instead.
`EXIT=9` is not a failure and never triggers the Claude fallback. `EXIT=10` (`RUN_ERROR: the detached <agent> run ... ended without an exit code`) is a failed run.
A `PENDING` job is unfinished, not proof that it is progressing: inside the run the launcher compares the engine's progress every `AGENT_RUN_STALL` seconds (default 600) and stops a run that showed none across a full window, so never kill a `PENDING` run for being slow.
A run stopped once continues in the same conversation and prints `NOTE: <engine> stalled (no progress for <span>); stopped it and continued the conversation once` under its report.
A second stall, or a stall in the repair turn, ends the run with `RUN_ERROR: <engine> stalled: no progress for <span>` and `EXIT=14`, with `CONVERSATION=` kept.
The output ends with `BASE=`, `RUN_DIR=`, `CONVERSATION=`, `WORKTREE=`, `BRANCH=`, `CHAIN=` and `NEXT=` when `--chain` was given, `ANCESTOR=`, `CHANGED=`, `USAGE=`, and `EXIT=` lines; everything above them is the builder report, followed on a failed run by one `RUN_ERROR:` line. `USAGE=<engine> in=<uncached input tokens> out=<output tokens> cached=<cached input tokens>` sums the engine's own usage over the run's turns and is what `harness-retro`'s engine block reads; an early exit prints no `USAGE=` line.
Record `CONVERSATION` as the builder id in the ledger, with `BASE` and `RUN_DIR`.

After every run, before trusting its report:

- `ANCESTOR=yes` must hold, and every path on the `CHANGED=` line must be one the payload's Scope names. `CHANGED=` lists each path that is new in `git status --porcelain -uall` or whose content changed since the run started, so a file that was already dirty and got edited again shows up too. `ANCESTOR=no`, or a `CHANGED=` path outside the Scope, is a failed run: stop and report it under the agent's stop conditions, and never fall back onto that tree. `ANCESTOR=unknown` appears only on a run that exited before it started.
- In a GitNexus-indexed repo, run `detect_changes` with `scope: "compare"` and `base_ref: "<BASE>"`. A HIGH or CRITICAL finding on code outside the plan's scope becomes a fix brief.

A fix brief or a decision after BLOCKED resumes the conversation with the delta only, under the same foreground rule:

    cd <repo root> && ~/.claude/bin/agent-build.sh --resume <CONVERSATION> <<'PAYLOAD_EOF'
    <delta>
    PAYLOAD_EOF

## Isolated runs

`agent-run.sh` registers the checkout it runs in - one entry per owner under `<git-dir>/agent-busy.d/`, keyed by PID and that process's start time - and releases it on exit.
A build never waits and never blocks: an E2E run joins whatever is live and names it on its `SHARED=` line, and a Claude builder's lease (`references/claude.md`) counts as a build.
A build that finds any live owner - a build, a lease, or an E2E run - builds in a new worktree instead: `~/.claude/bin/agent-worktree.sh create` makes `<repo root>/.claude/worktrees/<id>` on branch `agent/<id>` from the checkout's HEAD, symlinks `node_modules`, `.venv`, and `.env*` from the main checkout, and runs an offline `pub get` for Dart packages.
The trailer's `WORKTREE=` and `BRANCH=` lines are set only for an isolated run; record them in the ledger with the conversation.
A resume of that conversation re-enters the same worktree on its own until the worktree is removed; after landing, a resume locks or isolates afresh and a new `WORKTREE=` lands the same way.

When `WORKTREE=` is set:

- The trailer's `ANCESTOR=` and `CHANGED=` already describe the worktree, because the launcher ran there.
- A gitignored file the plan must edit never goes in the build payload; it goes in the landing payload, because the worktree cannot carry it back.
- Land it before anything else reads the result, E2E included.

**Landing.** You plan the merge; a builder runs it.

1. Nothing waits for the lock up front: land now, with step 2 as its own foreground call.
2. Dispatch the landing payload from the repo root with `~/.claude/bin/agent-build.sh --land --small`, under the same foreground rule. `--land` runs in the main checkout, never isolates, and takes the lock only when it is free. Its tasks, in order:
   - `test "$(git symbolic-ref --short HEAD)" = "$(sed -n 's/^branch=//p' "$(git -C <WORKTREE> rev-parse --absolute-git-dir)/agent-origin")"`; otherwise BLOCKED, because the checkout moved to another branch.
   - `git diff --cached --quiet`; otherwise BLOCKED, because another agent has staged work and git refuses to merge over it.
   - `git merge --no-ff -m "<commit subject rule>: merge <BRANCH>" <BRANCH>`; on `index.lock`, wait 5 seconds and retry once; on a conflict, `git merge --abort` and report BLOCKED with the conflicting paths.
   - The gitignored-file edits held back from the build payload, if any.
   - The build payload's final verification command.
   - `~/.claude/bin/agent-worktree.sh remove <WORKTREE>`, which refuses an unmerged branch.
3. BLOCKED on staged work, `index.lock`, or local changes git refuses to overwrite: run `~/.claude/bin/agent-worktree.sh busy` from the repo root; when it names a live owner, that owner's work is the likely cause, so run `~/.claude/bin/agent-worktree.sh wait` as one `run_in_background` Bash call from the repo root with nothing chained to it - it prints `free` once no owner is live, or `still busy after 3600s: ...` at its 60-minute cap - then resume the landing conversation; when `busy` prints `free`, the changes are the user's, so `AskUserQuestion`. BLOCKED on a conflict: read both sides (`git diff <BASE> <BRANCH> -- <path>` and `git log <BASE>..HEAD -- <path>`), write the resolution as explicit edits, and resume the landing conversation with it; ask the user only when the resolution picks whose behaviour wins.

A milestone whose Change Map touches a manifest or lockfile (`package.json`, any lockfile, `pubspec.yaml`, `go.mod`, `go.sum`, `pyproject.toml`, `requirements*.txt`), or whose verification regenerates code into a dependency directory (`prisma generate`, `build_runner`), dispatches with `--require-lock`: it never isolates, because the symlinked dependency directories are the main checkout's own. `EXIT=7` means the checkout is busy - an overlap, because such a build shares the main checkout's working tree and dependency directories with whoever holds it - so run `~/.claude/bin/agent-worktree.sh wait` as one `run_in_background` Bash call from the repo root with nothing chained to it - it prints `free` once no owner is live, or `still busy after 3600s: ...` at its 60-minute cap, which is an AskUserQuestion - then dispatch again as its own foreground call. `EXIT=7`, `EXIT=8` (worktree create failed), and `EXIT=9` (still running) are not builder failures and never trigger the Claude fallback.
`EXIT=11` (`RUN_ERROR: ROUTE_ERROR: ...`) means the route refused to pick an engine: stop and report that line; it is not a builder failure and never triggers the Claude fallback.

## Fallback to Claude

Exactly once per milestone, when a codex, agy, or opencode run failed: a non-zero `EXIT` other than 7, 8, 9, and 11, or a `RUN_ERROR:` line on any other exit.
Whenever the trailer carries a `CHAIN=` line - an explicit `--chain` or a default chain - a quota or unavailable error moves along the chain inside the launcher and reaches Claude as `EXIT=12`, which is that milestone's one Claude fallback; `EXIT=13` is a blocker, not a fallback. A non-quota failure on a chain entry (a crash, a `RUN_ERROR:` line) still gets the one Claude fallback below, but never after an `EXIT=12` dispatch already ran Claude for that milestone. `EXIT=14` (a stalled run) triggers the same one Claude fallback with or without `--chain`.
A `STATUS: BLOCKED` or `STATUS: PARTIAL` report is a result, not a failure; handle it under the agent's BLOCKED rule.
A reply without exactly one `STATUS:` line gets one repair turn in the same conversation - read-only on codex - before the run counts as failed; `EXIT=4` with `RUN_ERROR: report has no single STATUS: line, even after a repair turn` means the repair failed too, and both replies print above the trailer.
`EXIT=4` with `RUN_ERROR: no codex session <id>` means BuildAgent never started that id on codex, such as a pi conversation from before the codex switch: dispatch the payload afresh instead of resuming.
Read the post-run checks above first; when they fail, stop instead of falling back.
Then dispatch the Claude builder per `references/claude.md` with the same payload, prefixed with one paragraph: "A previous builder run of this plan failed with: <decisive error line>. Since <BASE> it left these commits: <`git log --oneline <BASE>..HEAD`, or none>, and these working-tree changes: <paths in `git status --porcelain` that are not in `<RUN_DIR>/status-before`, or none>. Inspect them with `git show` and `git diff`, keep what matches the plan, finish or redo the rest, then commit as the plan says."

When the failed run printed `WORKTREE=`, its trailer's checks already describe that worktree; end that paragraph with: "Work only inside <WORKTREE> (branch <BRANCH>); it is landed separately."

Put the fallback and the headless engine's error on the final report's `Open` line.
This fallback is the retry on a different model that the quota standing answer asks for; never retry the headless builder on another model or on the other engine.
