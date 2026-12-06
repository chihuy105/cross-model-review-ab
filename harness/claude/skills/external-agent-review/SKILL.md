---
name: external-agent-review
description: Gate the current plan behind an independent out-of-family review before execution. Use when the user asks for a codex review, an external review, a second opinion, or a cross-model review of the current plan, or types /external-agent-review. Reviewer models come from ~/.claude/bin/review-chain (set with /reviewer, overridable per call); other reviewers resolve through the reviewer table.
---

# External Agent Review

Send the current plan to reviewers from OUTSIDE the model family that produced it, then triage the findings back into the plan. A model checking its own plan reproduces its own blind spots, and agreement from the author reads like verification while providing none. No reviewer may be the author.

Runs inside the planning session (PlanAgent), normally after the plan is presented and before execution is approved. If no plan exists in context yet, compose it first - a half-formed plan wastes the round: the reviewer finds the gaps you already knew about.

Every reviewer in the table below runs concurrently. Today that is the out-of-family row alone; the table is built for more, because two independent families disagreeing with each other is worth more than one reviewer's confidence, and any single reviewer can be out of credit on a given day.

## Reviewer table

| Reviewer | Headless command | Payload delivery | Read-only guarantee |
|----------|------------------|------------------|---------------------|
| out-of-family (review-chain plan primary, then backup) | `~/.claude/bin/agent-review.sh --chain <review-chain chain plan> -o <verdict file> -` | stdin: brief, schema, plan heredoc | agy runs with `--mode plan`; the runner discards a verdict whose run changed HEAD, the working tree, or the index (`EXIT=6`); a codex entry runs `codex exec --sandbox read-only` |
| claude (claude route, or fallback) | `~/.claude/bin/agent-review.sh --chain <review-chain entry plan fallback> -o <verdict file> -` | stdin: brief, schema, plan heredoc | `PlanAgent.md` frontmatter grants no `Edit`, `Write`, or `NotebookEdit`; the runner discards a verdict whose run changed HEAD, the working tree, or the index (`EXIT=6`) |

- The out-of-family row is the only row that runs on a normal review. The claude row runs ONLY on a claude-routed repo (see Claude-routed repos) or after every out-of-family-row attempt has FAILED, per step 4 - never alongside the out-of-family row, never because the plan is large, never because the user would like more eyes on it.
- **The claude row is in-family by construction and can never lift the verdict above `NOT SATISFIED`.** It earns its place because a fresh session that never wrote the plan still reads it harder than the author re-reading its own work. It is a better last resort than the self-review, never a stand-in for an out-of-family reviewer.
- These two rows are the entire table. Never add a third reviewer, and never swap in another CLI, unless the user edits this table first.
- **Never point a third-party reviewer CLI at a Claude model.** Several host Claude alongside their own models, and picking one makes the reviewer in-family while the record still calls it independent - the claude row above is the single deliberate exception, and it is labelled in-family everywhere it appears. When a CLI's model ids are unfamiliar, list them from that CLI before choosing, and re-read the list if an id is rejected, because these CLIs self-update and their model ids change under you.
  For agy, `agy models` lists the ids this login offers; for the codex backup, `jq -r '.. | objects | select(has("slug")) | .slug' ~/.codex/models_cache.json`.
- A reviewer whose CLI has no read-only sandbox: state the read-only contract explicitly in the prompt, snapshot `git status --porcelain` before, and verify it is unchanged after. A reviewer that edited the repository has invalidated its own review - discard its findings and count it FAILED.
- **Fallback inside the out-of-family row.** The runner moves from the primary to the backup on a quota, rate-limit or 503 capacity error, or when the entry is unusable (an unknown model, an unavailable variant, a missing subscription), by itself, and its `CHAIN=` line names the entry that answered; when the primary answered and failed for any other reason - a crash, a timeout, an empty or invalid verdict - run the same payload once more with `--chain <the resolved backup entry>` and a fresh token before step 4 counts the row FAILED; skip that retry when the backup is `none` or when `CHAIN=` shows the backup already answered. One retry, never a loop.

## Reviewer models

The slots live in `~/.claude/bin/review-chain`: role `plan` has `primary` and `backup` (out-of-family, agy or codex only) and `fallback` (claude, in-family).
`review-chain show` lists the current values; `/reviewer` changes them for this machine.
Per-call overrides come from this skill's arguments: `model=<id or harness:id>`, `effort=<level>`, `primary=<harness:model:effort>`, `backup=<harness:model:effort|none>`, `fallback=<model:effort>`, `tier=<docs|small|default|risk>`, which map to `--model`, `--effort`, `--primary`, `--backup`, `--fallback`, `--tier`.
`--tier risk` raises the primary and backup one effort step (an agy entry never past high, a `none` backup stays none) and the other tiers change nothing; explicit overrides win over it, and the fallback is never raised. The tier rule itself is `~/.claude/docs/task-tier.md`.
Any other argument is an error to report, never a guess.
Before step 2, resolve both rows in one Bash call: `~/.claude/bin/review-chain chain plan <overrides>; ~/.claude/bin/review-chain entry plan fallback <overrides>; ~/.claude/bin/review-chain entry plan backup <overrides>` and print the three lines.
Shell variables do not survive between Bash calls, so every later command takes these literal strings.
A non-zero exit (`REVIEW_CHAIN_ERROR:` for a broken state file, exit 2 for a bad override) stops the review: report the line verbatim and never pick a model yourself.
`opinion-brief.md` is the brief for a free-form question to an outside model rather than a plan review.

## Claude-routed repos

Before step 1, run `~/.claude/bin/agent-route.sh review` from the reviewed project's repo root.
Exit 0 with `codex` (the route's token for "non-Claude reviewers allowed") keeps the table and procedure as written.
Exit 0 with `claude registry` or `claude env` means `~/.claude/agent-routes.conf` or the session's `BUILDER=claude` keeps every non-Claude engine away from that repo, because its code must not leave Claude.
Then the claude row is the only reviewer: never run agy or codex, and never use either as a fallback.
Step 4's matrix shrinks to two rows: the claude row OK is triaged like any reviewer and reported as `Independence : NOT SATISFIED (in-family, claude route)`; the claude row FAILED drops to the in-family self-review, never to codex.
A non-zero exit, or any other output, stops the review: report the `ROUTE_ERROR:` line or the output verbatim, never pick a reviewer yourself, and never send the plan to codex.

## Procedure

1. **Bridge check, best effort.** The out-of-family row's CLIs have no cheap login check, so that row uses its step 3 invocation as its own check. A row whose CLI has no cheap login check uses its step 3 invocation as its own check - do not burn a probe call on it. A row that fails here is FAILED for step 4's matrix, not a reason to abort while another row is still alive. NEVER substitute an in-family reviewer for a dead one while any out-of-family row is still alive; the record would look like an independent review while providing none. The claude row is the one sanctioned in-family substitution, it runs only once every out-of-family row is dead, and step 4 reports it as in-family. A claude-routed repo has no out-of-family row at all; Claude-routed repos above replaces this step there.

2. **Package the payload on stdin - never as a file.** The supervisor running this skill is read-only and holds no `Write` tool, so writing a payload file fails the tool call outright and then breaks the read-only rule the moment it is retried as `cat > ... <<EOF`. Feed each reviewer the payload on stdin with a quoted heredoc instead: a heredoc only fills a pipe, it creates nothing, and it is therefore allowed under that rule. Quote the delimiter, `<<'XREVIEW_EOF'`, so backticks, `$`, and quotes inside the plan reach the reviewer exactly as written, and pick a delimiter the plan itself cannot contain.
   Take this run's token from `T=$(openssl rand -hex 3); echo "$T"` and print it; each reviewer's log needs a per-run name. Shell variables do NOT survive between Bash calls, so every later command in this procedure takes the literal token, never `$T`.
   The payload is three parts in a fixed order: [reviewer-brief.md](reviewer-brief.md), then [verdict.schema.json](verdict.schema.json), then the plan heredoc.
   Both files are static parts of this skill, read with `cat` and never written at runtime, so the no-file rule above still holds.
   The brief carries the adversarial stance, the attack surface, the finding bar, the grounding rules, and the output contract; send it as it is and never paraphrase, soften, or trim it, because a reviewer asked politely returns praise, and praise tells you nothing.
   It opens with the `REVIEW ONLY` line - without it a reviewer can pick up the reviewed repo's agent files and follow them instead of reviewing, and the claude row, being a planning agent, will start executing the plan it was asked to critique.
   The plan heredoc opens with `## Plan under review` and includes: the objective; explicit requirements or acceptance criteria; scope boundaries and what was deliberately excluded; the plan's ordered steps and change map; the dependency surface; known risks; open unknowns; and one line starting `Least sure:` naming what you are least sure about - the brief tells the reviewer to weight that line, because that is where an outside view pays.
   Send nothing more than the reviewers need; everything crosses a process boundary. Never send credentials, secrets, or unrelated source.

3. **Invoke every active row in parallel.** One Bash call per row, all issued in a single message, each with `run_in_background: true`, each redirecting to its own log with an exit sentinel appended. Today that is one call:

   ```sh
   D=~/.claude/skills/external-agent-review
   { cat "$D/reviewer-brief.md" "$D/verdict.schema.json"; cat <<'XREVIEW_EOF'
   ## Plan under review
   <the step 2 plan section, inline>
   XREVIEW_EOF
   } | ~/.claude/bin/agent-review.sh --chain <the resolved plan chain> \
     -o /tmp/ext-review.<TOKEN>.ext.out - \
     > /tmp/ext-review.<TOKEN>.ext.log 2>&1
   ```

   `$D` lives inside this one Bash call, so it is safe; only the token must be literal. The runner writes its own `CHAIN=` and `EXIT=` trailer to the log, so no `EXIT=` echo follows.
   The claude row takes the same `{ ... } |` prefix into `~/.claude/bin/agent-review.sh --chain <the resolved fallback entry> -o /tmp/ext-review.<TOKEN>.claude.out - > /tmp/ext-review.<TOKEN>.claude.log 2>&1`, with no `--output-schema` and no `EXIT=` echo, because the runner writes its own `CHAIN=` and `EXIT=` trailer to the log. It runs in this step only on a claude-routed repo, and otherwise only from step 4's all-FAILED row. It sees the schema in its payload and answers with the same JSON as plain text.

   `<TOKEN>` is step 2's `openssl` token, substituted literally. Every reviewer row gets its own log and verdict file named `/tmp/ext-review.<TOKEN>.<reviewer>.log` and `.out`, one per reviewer per run - a fixed log name lets a concurrent session overwrite the verdict, or worse, lets this session read that session's verdict and report someone else's review as its own. That log is the reviewer process's own output stream rather than a file the supervisor authored, so capturing it stays inside a read-only supervisor's rule, which governs the repository and its config.

   Run every reviewer from the reviewed project's repo root, so each one sees that project's context - never from `~/.claude`, where the reviewer reads this skill file, starts executing this Procedure against itself, and returns no findings (observed). A cwd that is not a git repo aborts codex with `Not inside a trusted directory`; `--skip-git-repo-check` covers it. A reviewer CLI that expands slash commands or skills needs its own equivalent guard, so the reviewed repo's commands do not expand inside the review turn.

   A real review runs long: at xhigh, two rounds over a ~1,000-line diff took more than ten minutes each and 160k-230k reviewer tokens (observed), so a foreground Bash call dies at the tool's 10-minute cap with `Exit code 143` and no findings. Background every reviewer and never wait on a log with a foreground `until ... sleep` loop - each `run_in_background: true` call re-invokes this session when it exits; draft the Step 4 payload meanwhile and read the logs when the exit notifications arrive. A CLI with its own print or response timeout needs that timeout raised to at least 20m, because the usual default of a few minutes is far under a real review.

   Extracting the verdict differs per reviewer. For the out-of-family row read `/tmp/ext-review.<TOKEN>.ext.out`; a JSON object inside a fenced code block counts as the verdict. Its `.log` holds the runner's trailer: `EXIT=0` with a written verdict is OK, `EXIT=6` means the reviewer changed the repository and its verdict is discarded, `EXIT=13` means every entry was out of quota, and any other exit is FAILED with its `RUN_ERROR:` line as the reason. A `.out` file that is missing, empty, or not JSON with a `verdict` field with `EXIT=0` is a FAILED reviewer, not an empty verdict; `approve` with an empty `findings` list is a real verdict. One exception when `CHAIN=` shows the codex entry answered: a repo whose `.codex/hooks.json` blocks codex's Stop makes codex answer the hook after its verdict, and `-o` keeps that later reply (observed: a one-line "Captain, ..." status), so when `.out` is not the schema's JSON, take the verdict from the log's `codex` block just before the `hook: Stop Blocked` line.

   For the claude row read `/tmp/ext-review.<TOKEN>.claude.out`; a JSON object inside a fenced code block counts as the verdict. Its `.log` holds only the runner's trailer: `EXIT=0` with a written verdict is OK, `EXIT=6` means the reviewer changed the repository and its verdict is discarded, and any other exit is FAILED with its `RUN_ERROR:` line as the reason.

4. **Classify each reviewer, then apply the matrix.** A reviewer is OK only when its trailer is `EXIT=0` and its verdict parses as JSON whose `verdict` is one of the values `verdict.schema.json` allows and whose `findings` is an array. Check it with `jq -e '(.verdict | IN("approve", "needs-attention")) and (.findings | type == "array")'` on the extracted JSON; a verdict that fails this check is FAILED, not an empty review. Record each failure reason verbatim in one line - quota or credit exhausted, model rejected, unauthenticated, print-timeout, crash - and when the model fallback ran, which model produced the verdict.

   | Outcome | What happens |
   |---------|---------------|
   | all OK | Merge the finding lists. Where two or more reviewers land on the same concern, mark it AGREED - independent families converging is the strongest signal this gate produces - and still verify it against real code before accepting. |
   | some OK | Proceed on the survivors. One out-of-family reviewer was this skill's original bar, so independence still holds. The report header must say `N of M` and name each failed reviewer with its reason. |
   | all FAILED | No independent review happened. Say so plainly, then run the claude fallback row with the same payload. If it returns a verdict, triage its findings like any other reviewer's and report `Independence : NOT SATISFIED (in-family, fresh session)` - a fresh session is a real second read, but it shares the author's family, so it never counts as the gate passing. If the fallback also fails, drop to the in-family self-review below. Never let an unreviewed plan through as reviewed. |

   **In-family self-review - only when the claude fallback also failed.** Re-read your own plan in this session against the attack surface and finding bar in [reviewer-brief.md](reviewer-brief.md), the same ones the reviewers were held to. Tag every finding `SELF-REVIEW` and carry it into step 5 like any other finding. State plainly in the report that this is the author checking its own work, so it reproduces the author's blind spots by construction - it is a sanity pass, not verification, and it NEVER counts as the gate passing. The header reads `Independence : NOT SATISFIED (in-family, self)`, distinct from the fallback's `(in-family, fresh session)`, so the report never blurs a second reader into the author.

   Do not reach for `/simplify` or `/code-review` here. Both need a diff, and at the plan gate nothing has been built yet; `/simplify` additionally applies fixes rather than reporting them, and both are in-family regardless. They belong after BuildAgent runs, against the real diff - which is a different gate at a different time, not a substitute for this one.
   The out-of-family read of that diff is `/codex:adversarial-review`, which this skill's brief is modelled on; its command sets `disable-model-invocation`, so only the user can start it - suggest it, never run its companion script yourself.

5. **Triage every finding** as ACCEPTED, REJECTED, or DEFERRED, each with a reason and the reviewer that raised it, and record all three kinds.
   Work in `severity` order; a low `confidence` or a `concern` that says it rests on unread code marks where the reviewer was guessing, so verify those first - they are the likeliest to be overturned.
   An `approve` verdict with no findings passes that reviewer; record it as such rather than treating silence as a failure. **Verify before you accept.** A reviewer saw the plan text, not the repo, so any claim about what a file, symbol, config, or dependency actually does gets checked against the real code - read the file, grep the call sites - before it earns ACCEPTED; a finding that is wrong about this codebase is REJECTED with the evidence that refutes it, never softened into a DEFERRED. AGREED findings get the same check, because two models can share one wrong assumption about a repo neither of them read. Accepting wholesale turns the gate into "the reviewers write the plan"; rejecting wholesale makes the round ceremony. A finding is a hypothesis about the plan; the planner still owns the plan. Rejected findings are evidence too - show the disagreement, not only its resolution.

6. **Revise** the plan against accepted findings; carry deferred ones forward as named risks.

7. **Round 2 only if the plan actually moved**, and only to reviewers still alive - a reviewer that FAILED in round 1 is not retried, and a round that ran only as in-family self-review gets no round two, because re-reading your own plan a second time finds nothing the first pass missed. Send the same brief and schema, then the revised plan plus the triage table, so round two argues about the disagreement instead of restarting. Hard cap: 2 rounds.

8. **Unresolved material disagreement** after the final round is a decision for the user, not for whichever model spoke last: present each position and what it would cost (AskUserQuestion in a Claude session). Two reviewers disagreeing with each other is itself a finding - surface it rather than quietly picking a winner.

9. **Report**, opening with the reviewer status block:

   ```
   Reviewers    : <harness> <model> OK (needs-attention, 4 findings)
   Independence : SATISFIED (1 of 1)
   ```

   Then each reviewer's exact model and effort, its one-line `summary`, the findings with attribution, severity, and confidence, the full triage table including rejections with reasons, plan changes made, and deferred findings carried as risks. Never report a skipped or failed review as passed.
