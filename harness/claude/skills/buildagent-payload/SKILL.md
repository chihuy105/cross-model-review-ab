---
name: buildagent-payload
description: Composes the BuildAgent dispatch payload at Step 4 of the PlanAgent workflow - task anatomy, verification-command hygiene, scope boundaries and escape hatches, commit cadence, the Impact analysis line the gitnexus gate hook checks, and the dispatch prefix, and which builder runs it - the headless engine (codex, agy or opencode) that agent-route.sh picks from /engine, the routing registry and the session's BUILDER flag, or Claude BuildAgent when the route or an MCP write picks it and as the fallback, each in its own reference file. Load after the user approves the Step 3 plan, before composing the prompt.
---

# BuildAgent Payload

The payload is delivered verbatim to the builder the Dispatch section picks. BuildAgent has zero context from the planning session, so the payload is the whole brief.

## Shape

- Do not restate Step 3: no Goal paragraph, no Change Map, no re-derivation.
- Order: dispatch prefix (its first line is the Impact line), scope boundaries, numbered tasks.
- Prose carries only what BuildAgent cannot read from the repo: the why, the boundaries, the escape hatches. Snippets, paths, and commands are never trimmed.

## Each task

- Why it matters, exact file paths, current-state excerpts - only from files actually read this session.
- When a Jira ticket is the spec, quote its acceptance criteria verbatim; BuildAgent re-reads it with `node ~/.claude/skills/jira/scripts/jira.mjs issue <KEY>` when needed.
- Complete code snippets. No placeholders, no "TBD".
- The repo convention to follow, with an exemplar snippet.
- A verification command with its expected output, machine-checkable.
- Test strategy per `test-policy`, exact commands, an existing test file read this session as the pattern. Name the code-convention skill (`flutter-rules`, `typescript-rules`). Never an E2E task - E2E is a separate dispatch.
- Escape hatches: "if X turns out to be true, STOP and report back instead of improvising."
- Ordered by dependency; each task independently testable.

## Verification-command hygiene

- Scope to the paths the task changes: `git status --porcelain -- <changed paths>`, never a bare `git status --porcelain`. A git-clean check gates only the final task, after the run's commit.
- Assert against the file the task edits, with a presence check (`grep -q`) over an exact count. Never gate on a repo-wide count.
- Batch a task's presence checks into one command that prints one `label: ok` or `label: FAIL` line per check - `for p in 'first phrase' 'second phrase'; do grep -qF -- "$p" path/to/file && echo "$p: ok" || echo "$p: FAIL"; done` - always `--` before the pattern, because a pattern that starts with `-` is otherwise read as a flag (this machine aliases `grep` to `ugrep`, which does exactly that) - never one Bash call per `grep`.
- An absence check is `! grep -qF -- 'phrase' path/to/file && echo "gone: ok" || echo "gone: FAIL"`; never `grep -c` or `| wc -l` expecting `0`, since `grep -c` exits 1 on a zero count and BuildAgent reports that exit as a BLOCKED task.
- A prose-length gate is one generous minimum checked once (`[ $(wc -w < notes/file.md) -ge 500 ]`), never an exact target or a tight band. Substance comes from enumerating the required topics, each checkable with `grep -qi`.
- A replayed-history flow (rebase, cherry-pick, revert, any `--continue` loop) verifies once after the whole flow: the affected test files plus a free assertion - the resulting tree hash, blob hash, or commit count against its pre-operation value.

## Scope boundaries

Under a literal `# Scope` heading, with content beneath it: files in scope, files out of scope, and near-miss files not to touch. The gate hook denies a dispatch whose prompt carries no such section.

## Commits

One commit for the whole run once every task passes. At most one explicit checkpoint commit mid-plan when the run has a natural split (a risky refactor before a feature, generated-file churn) - never more than two commits per dispatch. Subject `<KEY>: <what the run changed>` (`PROJ-123: Fix the arrow states`); a repo without ticket ids uses Conventional Commits, `<type>: <what the run changed>` (`fix: Correct the arrow states`).

Split genuinely large work into ordered milestones: one BuildAgent dispatch per milestone with that milestone's full payload; wait for each to finish green; stop if one fails.

## Standing-answer task

When Decisions carries `[learn]` answers, the last task before the commit appends them: a cross-project preference goes to `~/.claude/docs/decisions.md`, a project fact (port, account, ticket key, deploy target, doc location) to the repo's `AGENTS.md`. One line each in the target file's existing list format - `- <topic> : <answer> - <what it covers>` for the global file - and never a duplicate of a line already there. Task text: `Append to <file> after its last list line: \`- <topic> : <answer> - <what it covers>\`; skip it when \`grep -qF '<topic> :' <file>\` already matches.` Verification: `grep -qF '<topic> :' <file> && echo "standing: ok" || echo "standing: FAIL"`. The global file gets its own commit in the `~/.claude` repo (`chore: standing answer - <topic>`), separate from the run's commit; a repo `AGENTS.md` follows that repo's commit convention, or stays uncommitted when the file is untracked by design.

## Impact line

One bare line, plain text at column 0 - not bold, not a list item:

    Impact analysis: <summary>

The value is the `impact()` result (symbols touched, upstream caller count, risk level), or `UNAVAILABLE (GitNexus MCP down), blast radius established by grep instead`, or `N/A - no indexed symbol touched`. Claude Code's PreToolUse hook `~/.claude/hooks/gitnexus-gate.cjs` denies a BuildAgent dispatch in a GitNexus-indexed repo when the line is missing, and when the line claims a blast radius but no `impact()` call ran this session. The same hook gates a Bash call that launches `agent-build.sh` (or `agent-run.sh --agent BuildAgent`) without `--resume`, reading the payload from the command's heredoc. opencode has no gate; write the line anyway so the payload reads the same in every harness.

## Dispatch prefix

Prefix the payload with:

> Impact analysis: <IMPACT>
> Implement this plan exactly, task by task; run each verification command; commit ONCE after the final task passes, covering the whole run (commit subject format `<TICKET>: <summary of the run's change>`, e.g. `PROJ-123: Fix the arrow states` - use exactly the ticket id given here); if the plan marks an explicit commit checkpoint, also commit there - two commits maximum. In a GitNexus-indexed repo (`.gitnexus/meta.json` or `.gitnexus/gitnexus.json` at the repo root or any parent), run `detect_changes()` immediately before each `git commit` (in Claude Code, load it first with `ToolSearch` `select:mcp__gitnexus__detect_changes`) and put anything it flags under Deviations; in Claude Code a PreToolUse hook denies the commit otherwise. If the GitNexus MCP server is unreachable so that call cannot run at all, just retry the commit: the hook lets the third consecutive attempt through. Record the outage under Deviations and never retry past that. Stage only the files you changed, by explicit path (`git add -- <paths>`) - never `git add -A`, `git add .`, or `git commit -a` - and if `git diff --cached --name-only` lists a path you did not change, do not commit and report BLOCKED. If a task fails or an escape hatch fires, commit the already-green work as one commit, then stop and report back - do not improvise.

Substitute the literal resolved key for `<TICKET>` and the Impact line's value for `<IMPACT>` - an unsubstituted placeholder sends BuildAgent back to `git log` for a ticket and defeats the gate. For a repo without ticket ids, replace the parenthetical with: "commit subject format `<type>: <what that commit changed>` using Conventional Commits - `feat`, `fix`, `chore`, `refactor` - this repo does not use ticket ids, so do NOT look one up."

## Dispatch

Pick the builder once per run by running `~/.claude/bin/agent-route.sh build` from the target repo's root. It prints one of:

- `codex`, `agy`, or `opencode` - the headless engine the route picked from `BUILDER`, a registry rule, or the `/engine` default in `~/.claude/state/engine`. The launcher runs that engine's default chain - its own model first, then the next engines, ending with a Claude `BuildAgent` entry reached through `EXIT=12` - and `~/.claude/bin/agent-build.sh --print-chain` from the repo root prints the chain this repo would get. E2E follows the same engine, except that an opencode build keeps E2E on agy.
- `claude registry` - `~/.claude/agent-routes.conf` maps the repo to claude.
- `claude env` - the session exports `BUILDER=claude`; `cpacc`, `cpaccc`, `cplcc`, and `cplccc` do, and put the whole session on Claude.

Precedence: `BUILDER=claude` and a matching `claude` registry rule beat everything, so a claude-routed repo never reaches codex, agy, or opencode; otherwise `BUILDER` beats a registry rule, a registry rule beats the `/engine` default, and `/engine` is only the fallback default; it changes every Claude session at once until it is flipped back.

A `ROUTE_ERROR:` line with exit 3 means the registry has a malformed or ambiguous rule, `BUILDER` names an unknown engine, `~/.claude/state/engine` holds a value other than `codex`, `agy`, or `opencode`, or the repo's `AGENTS.md` or `CLAUDE.md` still carries a `Builder :` line.
Stop the run and report that line; never pick an engine yourself and never fall back to Claude.

A run holding any task that changes an external system through an MCP server - a Teams message, a ClickUp page - goes to the Claude builder whatever the route prints, because codex, agy, and opencode see no MCP servers and only `BuildAgent.md`'s `tools:` line carries those servers' write tools; record it as `Builder : claude [mcp]`.
Figma is never such a task: it is read-only for every agent (`hooks/figma-readonly.sh`).

Record the choice in Decisions as `Builder : codex`, `Builder : agy`, `Builder : opencode`, `Builder : claude [registry]`, `Builder : claude [env]`, or `Builder : claude [mcp]`, then read only that builder's file in this skill's `references/` directory:

- `codex` - `references/codex.md`, then `references/headless.md`.
- `agy` - `references/agy.md`, then `references/headless.md`.
- `opencode` - `references/opencode.md`, then `references/headless.md`.
- `claude ...` - `references/claude.md`.

codex, agy, and opencode run headless through the same launcher, `~/.claude/bin/agent-build.sh`; `references/headless.md` owns its launch, resume, post-run checks, isolation, landing, and the one fallback to Claude.
E2E follows the same engine through `agent-route.sh e2e`; see `e2e-dispatch`.

**Sizing rule.** The small form applies only when every condition holds for the milestone: the Change Map has at most 2 files, none of them `NEW`, no new test file or test case, and every task is a literal edit the payload spells out in full (rename, config value, copy change, one-line fix). Each builder's file names its small form.

## Fix briefs

A fix brief after an E2E review goes to the milestone's recorded builder id the way that builder's reference file says - the defect list and the commit-subject rule only, never the payload again.
