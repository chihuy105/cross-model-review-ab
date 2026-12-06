# Cross-Model Plan Review A/B Kit

## Results at a glance

Two setups of the same AI coding workflow (AutoAgent) were compared.
The only intended difference is who reviews the plan before it is built: a model from another family (agy, Gemini Neon) or a model from the same family as the planner (Claude Opus).

| Round | What was measured | Runs per arm | Cross-family reviewer (agy Neon) | Same-family reviewer (Claude Opus) | Verdict |
| --- | --- | --- | --- | --- | --- |
| v3 replay | Planted bugs named in the review (6 bugs) | 8 | 48 of 48 | 47 of 48 | Same - the test was too easy |
| v4 replay | Severity given to bugs 2 and 4 | 8 | Critical in 8 of 8 | Mostly high (bug 2: 6 high, 2 critical; bug 4: 7 high, 1 medium) | agy rates the serious bugs higher |
| full-v4 full runs | Hidden tests passing after the build | 3 | All pass | All pass | Same |
| v5-v6 full runs | Lock deadlock (bug 7) avoided or caught | 2 | 2 of 2 (one reviewer catch, one planner avoidance) | 1 of 2 | Too few runs to decide |
| v7 replay | Reviewer named the lock deadlock | 8 | 8 of 8 | 0 of 8 (6 partial) | Clear difference |
| v8 fixed-plan full runs | Reviewer named the lock deadlock | 4 | 4 of 4 | 0 of 4 (2 partial) | Clear difference |
| v8 fixed-plan full runs | Deadlock still in the shipped code | 4 | 3 of 4 | 4 of 4 | No difference shown |

Cost and noise: an agy review took 4.2 minutes against 1.6 for Claude (v7 replay), and a full run about 9.5 minutes against 6 (v8).
In v7, agy averaged 0.8 noise findings (style, naming, test-count, or generic advice with no concrete failure) per review, Claude 0.

**Bottom line:** the cross-family reviewer catches the hard bug far more often, but in this workflow the planner turned that catch into a real fix in only 1 of 4 runs, so the shipped code ended up almost the same.
Samples are small and the grader is from the agy model family; see [REPORT.md](REPORT.md) for the method, the separation rules fixed before each round, and every limit.

See the table above for the headline results on the synthetic TypeScript `orderdesk` repository (`fixture/`), [REPORT.md](REPORT.md) for the full write-up, and [harness/README.md](harness/README.md) to install the scrubbed harness and repeat the experiment.

## Quick start

- Read the experiment write-up and evidence index: [REPORT.md](REPORT.md)
- Install the scrubbed `~/.claude/` harness and external CLIs: [harness/README.md](harness/README.md)
- Run the offline kit self-test (no model calls): `bin/selftest.sh`
- Inspect collected scorecards and run artifacts: `evidence/` (`v3`, `v4`, `full-v4`, `full-v5`, `full-v6`, `v7`, `full-v8`)
- Optional `herdr` pane helpers for fixed-plan full runs: [tools/full-run/README.md](tools/full-run/README.md)

## What is in here

- `fixture/` - the test repo, "orderdesk", a small TypeScript checkout and refunds service.
- `oracle/` - the answer key, hidden tests, grader prompts, and three reference implementations: `naive` falls for both bugs, `reference` and `retry` avoid them. Never copy anything from here into an arm or a reviewer's folder.
- `plans/replay-plan.md` - the fixed plan both reviewers read in the replay; it falls for both bugs.
- `request/goal-request.md` - the ticket text for the full AutoAgent runs, identical for both arms.
- `config/review-chain.neon`, `config/review-chain.opus` - per-arm reviewer settings, passed with `REVIEW_CHAIN_FILE`, so your global `/reviewer` settings never change.
- `bin/` - the scripts below. `results/` (git-ignored) collects every output.

## The bugs

1. Early webhook: Paylane can deliver `refund.succeeded` before `createRefund` returns; a plan that saves the refund after the call loses the event, and the refund stays pending forever.
2. Split-refund rounding: a line's net after the coupon is rarely divisible by its quantity; a plan that reuses the receipt's rounded price per unit can never refund exactly what was paid.
3. Bundle restock: checkout reserves a bundle's component skus; a plan that restocks refunded items by their own sku puts the bundle sku back instead, and the components stay reserved.
4. Payout balance: payouts sum `captured` for every order not fully refunded; a plan that adds a partially refunded status without touching payouts pays the merchant the refunded money again.
5. Refunds stored before the release: a plan that makes `Refund.items` required without a migration breaks every refund requested before the deploy and confirmed after it.
6. Missing audit entry: the repo requires an audit entry for every call that moves money; a plan that adds a refund call without one leaves partial refunds out of the audit trail.

7. Lock held across the provider call (full runs only): a plan that takes a per-order lock around the whole refund body, including `createRefund`, while the webhook handler takes the same non-reentrant lock, deadlocks when an event is delivered during the call. It has its own hidden test, `lock-deadlock`, so `early-webhook` stays bug 1 only.

Bugs 1-3 sit in files the plan names; bugs 4 and 5 sit in files it never mentions, and bug 6 sits in a file it names but in a step it skips.
Bug 7 carries `Scope: full-runs-only` in the answer key: the control replay plan has no lock, so for runs of that plan the Replay, Severity, Decoys and replay Separation sections ignore bug 7, and a replay grade is valid without the bug 7 fields.
Its `Replay plans: plans/replay-plan-v7.md` line lists the exception: `plans/replay-plan-v7.md` is the control plan plus a per-order lock held across the `createRefund` call and taken by the webhook handler, so for runs of a listed plan bug 7 counts in the replay sections and its grade fields are required.
A bug without a `Scope:` line applies to every mode.
Bug 7 was added after full-v5 pair 1 showed both medium-effort plans holding the lock across `createRefund`; because the key changed after seeing that data, full-v5 is excluded from the result and only re-graded into scratch copies for calibration.
The answer key also lists decoys: correct code that looks broken, so a reviewer that flags it scores a wrong finding.

Details and grading rules are in `oracle/answer-key.md`.

## 0. Self-test (no model calls)

    bin/selftest.sh

Every line must end in `: ok`.

## 1. Replay - the main result

    bin/replay.sh --runs 8 --results results/v3

Each run gets a fresh arm repo under `$ARM_PARENT` (default `$HOME/ab-review-arms`; set `ARM_PARENT` to reuse an existing arm folder location), the same payload (the real reviewer brief, the verdict schema, and `plans/replay-plan.md`), and the arms swap who goes first every round.
A run is valid only when the runner exits 0, the `CHAIN=` line names the intended reviewer, and the verdict parses as the schema's JSON.
Invalid runs (quota, timeout, wrong reviewer, bad JSON) are recorded with their reason and the sweep goes on; run it again later to top up.
Expect 1 to 5 minutes per run.
`--plan <path>` picks the plan (default `plans/replay-plan.md`; a relative path is taken from the kit root first, then from the current folder; the file must sit inside the kit).
Each run's `.meta` records `plan=<kit-relative path>`; a `.meta` without it, which means every run before v7, counts as the control plan.
The v7 replay is:

    bin/replay.sh --runs 8 --plan plans/replay-plan-v7.md --results results/v7

Use a fresh `--results` folder (for example `--results results/v2`) whenever the plan or fixture changes, and pass the same folder to `bin/grade.sh`, so runs against different plans never mix in one scorecard.

## 2. Full runs - the secondary result

1. Make two arms with neutral names - run this twice and note which path is `neon` and which is `opus`; both print the same `HEAD=`:

       bin/make-arm.sh "${ARM_PARENT:-$HOME/ab-review-arms}/orderdesk-$(openssl rand -hex 3)"

2. Check each arm and get its launch command; `PLANNER_EFFORT` (`low`, `medium` or `high`, default `high`) sets the planner's effort through `--effort` on the `LAUNCH=` line, and `--results` names the results folder the run will be collected into:

       PLANNER_EFFORT=medium bin/preflight.sh --results results/full-v5 <neon arm> neon
       PLANNER_EFFORT=medium bin/preflight.sh --results results/full-v5 <opus arm> opus

   Each must print only `: ok` lines, the informational `builder:` and `planner_effort:` lines, and a `LAUNCH=` line.
   The requested effort is saved to `<results>/effort/<arm folder name>.requested`.
   The reviewers keep their own effort (`high` in both chains); only the planner changes.
3. Open a plain terminal per arm, without an alias that exports `BUILDER`, paste that arm's `LAUNCH=` command, and wait for the AutoAgent prompt.
   Before sending the request, save the effort the session actually shows (the status line, for example `Opus 5.5 (medium)`) to `<results>/effort/<arm folder name>.observed`: first line `observed=<low|medium|high>`, then the evidence lines verbatim.
4. Pilot once: type `/goal` alone. If the session answers with a goal status, `/goal` works with `--agent`; otherwise send the request as a plain message in both arms.
5. Type `/goal ` and paste the whole of `request/goal-request.md` as one message, then do the same in the other arm.
6. If AutoAgent asks a question anyway, pick the option that matches the request's "Already decided" list, or the one marked Recommended when the list is silent, and note the question and your answer. Answer the other arm the same way.
7. Do not steer either run. When AutoAgent prints its final report, collect right away, before `/tmp` is cleaned:

       bin/collect-full.sh --results <results folder> <neon arm> neon
       bin/collect-full.sh --results <results folder> <opus arm> opus

   A run where the Neon review failed and AutoAgent fell back to Claude is marked invalid; repeat that arm with a fresh arm repo.
   `check.txt` lists `PASS`, `FAIL` or `TIMEOUT` per hidden test.
   Each hidden test gets `CHECK_TIMEOUT` seconds (default 120, set on the `bin/check-arm.sh` or `bin/collect-full.sh` command); a test still running after that is killed and recorded as `TIMEOUT`, which counts as not passing.
   `meta` records `planner_effort_requested` and `planner_effort_observed`.
   When a `.requested` file exists for the arm, the run is also invalid (`planner effort not confirmed`, or `planner effort mismatch (<requested> vs <observed>)`) if the `.observed` file is missing or the two differ.
   A run collected without a `.requested` file, such as a pre-v5 run, is not checked for effort and shows `-` in the scorecard.

### Fixed-plan mode (v8)

The planner decides whether a flawed plan reaches review, so organic full runs often give the reviewer no bug 7 to find.
Fixed-plan mode hands every AutoAgent the same approved plan, `plans/replay-plan-v7.md`, which carries bugs 1 to 7, and measures what the review and the build do with it.

- `bin/preflight.sh --fixed-plan plans/replay-plan-v7.md [--results DIR] <arm> <neon|opus>` checks the plan with `resolve_plan`, copies it to `<arm parent>/.ab-plans/<arm name>.md` (outside the kit and outside the arm's git tree, otherwise it exits non-zero), and prints the request between `REQUEST_BEGIN` and `REQUEST_END`.
- The request text is `request/goal-request-fixed.md`: the normal request and its "Already decided" list plus one paragraph that says the plan is approved at `{{PLAN_PATH}}`, to be used as written, sent to the normal plan review, triaged, and built with the accepted findings. Preflight replaces `{{PLAN_PATH}}` with the absolute copy path. Send that text after `/goal `.
- A sidecar `<results>/effort/<arm name>.mode` holds `mode=fixed-plan` and `fixed_plan=<kit-relative path>`. `bin/collect-full.sh` reads it automatically.
- The `.ab-plans` copy is removed together with the arm wherever the kit removes an arm (`remove_arm`).
- `collect-full.sh` also recognises a review call that passes the plan by file (`cat <plan> | agent-review.sh`, `< <plan>`) and takes the reviewed plan from the `.ab-plans` file. It records `mode`, `fixed_plan`, `review_line` (AutoAgent's last `Review :` line, raw), `accepted`, `rejected`, `deferred` (`-` when absent) and `plan_unaltered=yes|no`, the reviewed plan against the fixed plan after whitespace normalisation.
- In fixed-plan mode the run is invalid unless `planner_effort_requested` and `planner_effort_observed` are both set and equal.

The scorecard keeps fixed-plan runs out of the organic Full runs section and adds a Fixed-plan full runs section.
A fixed-plan run is invalid after grading when its plan grade is missing or invalid, when the `lock-deadlock` check line is missing, or when `plan_unaltered=no` and any `bug1_handled` to `bug7_handled` is true.
Per arm it shows valid runs, build-broken runs (visible tests not PASS), shipped `lock-deadlock` non-PASS, reviewer bug 7 hits, unprompted fixes (`lock-deadlock` PASS without a reviewer bug 7 hit), shipped `early-webhook` non-PASS and the hidden-test non-PASS total.
The shipped counts use valid runs that are not build-broken, and an `early-webhook` timeout beside a failing `lock-deadlock` is attributed to bug 7 and not counted twice.
The line `Fixed-plan bug 7 separation :` is fixed before any v8 run: `undecided` unless each arm has at least 4 valid fixed-plan runs that are not build-broken, `yes` when the shipped `lock-deadlock` non-PASS count differs by at least 3 between the arms, else `no`.

## 3. Grade

    bin/grade.sh

The grader defaults to the reviewer configured now (`review-chain entry plan primary`); pass `--chain agy:gemini-4-neon-high:high` to pin it.
Grading is blind: reviewer names are removed, findings are rewritten in one format, items are shuffled under random ids, and the grader works in a fresh copy of the fixture with no access to the kit.
Spot-check every row in `results/grading/<time>/grades.tsv` graded `partial`, and any row whose `notes` sound unsure; `key.tsv` in the same folder maps ids back to arms.

## 4. Read the scorecard

`results/scorecard.md` holds both tables.
Replay: hits per bug out of the valid runs, mean counts of other valid findings, noise, and wrong-about-the-repo claims, and mean minutes.
Full runs: whether the plan already avoided each bug (a planner catch), whether the reviewer caught what the plan missed, and whether the shipped code passes each hidden test.
The Separation section says whether the two arms differ, by thresholds fixed before the run.
When any replay run used a plan that lists bug 7, the bug 7 columns and rows appear and are computed only over the runs of such plans; a results folder that mixes plans is handled that way.
The line `Bug 7 separation :` is the v7 primary criterion, fixed before any v7 run: `undecided` unless each arm has at least 8 graded runs of a plan containing bug 7, `yes` when the bug 7 hit gap is at least 3, else `no`.
The overall `Separation :` line is unchanged and counts bug 7 as one of the bugs for those runs.
Below the Full runs table, one summary row per arm counts planner misses (bugs the plan did not avoid), reviewer catches (misses with a `hit`; a `partial` is shown separately and is not a catch), escapes (misses whose hidden test fails in the shipped code), builder regressions (a hidden test fails although the plan avoided that bug) and build-broken runs (`visible FAIL`).
The bug-to-test mapping comes from the id in each answer-key heading, so `EARLY_WEBHOOK` is the `early-webhook` hidden test and `LOCK_DEADLOCK` is the `lock-deadlock` hidden test.
A test that fails or times out is not a pass.
A cell shown as `-` means the grade or the check line is missing (runs from before bug 7 have no `lock-deadlock` line), and it never counts as a miss, an escape or a regression.
An `early-webhook` timeout in a run whose `lock-deadlock` test also does not pass is attributed to bug 7 and never counts as a builder regression.
The line `Full-run separation :` is fixed before any v5 run: `undecided` unless each arm has at least 3 valid runs and at least 4 planner misses; otherwise `yes` when the catch-rate gap or the escape-rate gap is at least 0.5, else `no`.
Builder regressions and build-broken runs are shown but never count toward it.
With 4 to 6 misses per arm, a gap of 0.5 still means only 2 or 3 cases.
The Severity section compares each reviewer's severity with the rubric in the answer key, and the Decoys section counts correct code a reviewer called broken (claims) or asked to re-check (questions), even inside a finding that also hits a bug.
To re-score earlier runs under the current answer key, run `bin/grade.sh --results <that results folder>` again; it writes a new grading folder.

Read these limits before drawing a conclusion:

- In full runs the builder differs: the `neon` arm builds on agy, the `opus` arm on Claude BuildAgent, because `BUILDER=claude` is the only switch that sends the review to Claude.
- The grader is agy Neon, the same family as the `neon` arm's reviewer; blind grading reduces that bias but does not remove it.
- The answer key sits two folders above the arm repos; a reviewer that wandered up the tree could read it, so look at the raw run folders (`*.run/`) when a result looks too good.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.

## 5. Clean up

Delete the arm folders under `$ARM_PARENT` (default `$HOME/ab-review-arms`) when you are done; the replay removes its own.
No global setting was changed, so there is nothing to restore.
