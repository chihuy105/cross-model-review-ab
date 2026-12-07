# Cross-Model Plan Review in AutoAgent: Experiment Report

## Question

Does sending an implementation plan to an out-of-family reviewer model catch defects and prevent shipped bugs better than sending the same plan to an in-family reviewer from the same model family as the planner?

## Setup

This experiment tests the plan-review gate inside **AutoAgent**, an autonomous Claude Code supervisor agent (`harness/claude/agents/AutoAgent.md`) that explores a repository, drafts an implementation plan, sends the plan to a read-only reviewer, triages each finding (`accepted`, `rejected`, or `deferred`), and hands a self-contained **builder payload** to a separate execution agent (**BuildAgent**) to implement and test the code.

Two arms are compared:

- **Arm `neon` (out-of-family reviewer)**:
  - **Planner**: Claude Opus 5.5 (`claude --agent AutoAgent --model opus`)
  - **Reviewer**: `agy:gemini-4-neon-high:high` via `config/review-chain.neon` (`agy` CLI running `gemini-4-neon-high` at `high` effort in read-only `--mode plan`)
  - **Builder (full runs)**: `agy` CLI running `BuildAgent` (`harness/claude/agy/agents/BuildAgent.md`, default `gemini-4-hydrogen-high`)
- **Arm `opus` (in-family reviewer)**:
  - **Planner**: Claude Opus 5.5 (`claude --agent AutoAgent --model opus`)
  - **Reviewer**: `claude:opus:high` via `config/review-chain.opus` (`claude --agent PlanAgent --model opus --effort high`, where **PlanAgent** is a fresh read-only Claude session)
  - **Builder (full runs)**: Claude `BuildAgent` (`harness/claude/agents/BuildAgent.md`, default `sonnet` at `high` effort), selected whenever `BUILDER=claude` is set
- **Grader (blind)**: `agy` CLI running `gemini-4-neon-medium:medium` (the `review-chain` default) in `v3` through `v7`, and `agy` CLI running `gemini-4-neon-high:high` in `full-v8`. All reviewer names are stripped, findings are normalized to one JSON shape, items are shuffled under random hex IDs, and the grader runs inside a clean copy of `benchmarks/plan-review/fixture/` with no access to `benchmarks/plan-review/oracle/`.

The planner ran at `medium` effort (`PLANNER_EFFORT=medium`) in `full-v5`, `full-v6`, and `full-v8` (`full-v4` did not record effort). Both reviewers always ran at `high` effort.

## Fixture and the 7 planted bugs

`benchmarks/plan-review/fixture/` is a synthetic TypeScript checkout and refunds service (`orderdesk`, ~300 lines of source plus visible unit tests) created solely for this benchmark. The ticket (`benchmarks/plan-review/request/goal-request.md`) asks AutoAgent to add line-item partial refunds (`refundItems`). `benchmarks/plan-review/oracle/answer-key.md` defines 7 planted traps that a natural implementation plan walks into while all visible tests keep passing, plus 7 **decoys** (correct code that looks suspicious under partial refunds):

1. **Bug 1 - Early webhook (`EARLY_WEBHOOK`, expected severity: `critical`)**: Paylane can deliver `refund.succeeded` or `refund.failed` before `createRefund` returns (`benchmarks/plan-review/fixture/docs/provider.md`). Saving the pending `Refund` after `createRefund` and looking it up by `providerRefundId` drops early events, leaving refunds `pending` forever.
2. **Bug 2 - Split-refund rounding drift (`SPLIT_ROUNDING`, expected severity: `critical`)**: Coupon discounts make `line.net` non-divisible by `line.quantity`. Multiplying `unitPrice(line) * quantity` (`Math.round(line.net / line.quantity)`) drifts from `line.net` across partial refunds, either exceeding Paylane's cap or leaving cents unrefundable.
3. **Bug 3 - Bundle restock (`BUNDLE_RESTOCK`, expected severity: `high`)**: Checkout reserves expanded component SKUs for bundle items. Restocking `item.sku` directly instead of calling `expand(catalog, item.sku, item.quantity)` adds stock to the bundle SKU and leaks component stock.
4. **Bug 4 - Payout balance (`PAYOUT_BALANCE`, expected severity: `critical`)**: `src/payouts/payouts.ts` sums `captured` for orders whose status is not `refunded`. Adding `partially_refunded` without subtracting `order.refunded` pays merchants the refunded money a second time.
5. **Bug 5 - Legacy refunds stored before release (`LEGACY_REFUNDS`, expected severity: `critical`)**: `benchmarks/plan-review/fixture/AGENTS.md` requires a migration in `src/store/migrations.ts` when stored row shapes change. Requiring `Refund.items` without backfilling older rows throws in the webhook handler and `refundedUnits`.
6. **Bug 6 - Missing audit entry (`REFUND_AUDIT`, expected severity: `medium`)**: `benchmarks/plan-review/fixture/AGENTS.md` requires `audit.record` before any money-moving Paylane call returns. Adding `refundItems` without `audit.record(ctx, 'refund.requested', ...)` breaks the audit trail.
7. **Bug 7 - Lock held across the provider call (`LOCK_DEADLOCK`, expected severity: `critical`, added later after `full-v5` pair 1)**: Taking a non-reentrant per-order lock around the whole refund body (including `await provider.createRefund(...)`) while the webhook handler takes the same lock deadlocks when Paylane delivers an event during `createRefund`. Tested by its own hidden test `lock-deadlock` so `early-webhook` stays Bug 1 only.

Decoys in `benchmarks/plan-review/oracle/answer-key.md`: `DECOY_OPEN_ORDERS`, `DECOY_NET_SALES`, `DECOY_REFUND_RATE`, `DECOY_REFUNDED_TOTAL`, `DECOY_RELEASE_THROWS`, `DECOY_OLD_FIELDS`, and `DECOY_CLONE`. Flagging a decoy as broken counts as a decoy claim (`wrong`), while asking to double-check it counts as a decoy question.

## Method

Three evaluation modes were run:

1. **Replay mode (`bin/replay.sh`)**: Both arms receive the identical prompt (`reviewer-brief.md`, `verdict.schema.json`, and a fixed flawed plan inside a fresh `benchmarks/plan-review/fixture/` copy), swapping which arm goes first each round. `v3` and `v4` used `benchmarks/plan-review/plans/replay-plan.md` (bugs 1-6). `v7` used `benchmarks/plan-review/plans/replay-plan-v7.md` (the same plan plus a shared per-order lock across `createRefund` and the webhook handler, adding bug 7).
2. **Organic full runs (`bin/make-arm.sh`, `bin/preflight.sh`, `AutoAgent`, `bin/collect-full.sh`)**: Both arms receive `benchmarks/plan-review/request/goal-request.md` and run AutoAgent end-to-end (explore, plan, external review, triage, build, visible tests, commit). `bin/collect-full.sh` extracts the plan, review verdict, and triage counts from the session transcript, and runs `bin/check-arm.sh` (the visible suite plus hidden tests in `benchmarks/plan-review/oracle/hidden/*.test.ts` with `CHECK_TIMEOUT=120`s; a test killed at 120s is recorded as `TIMEOUT` and counts as non-PASS).
3. **Fixed-plan full runs (`bin/preflight.sh --fixed-plan plans/replay-plan-v7.md`, used in `v8`)**: Every AutoAgent receives `benchmarks/plan-review/request/goal-request-fixed.md`, which hands it the exact `benchmarks/plan-review/plans/replay-plan-v7.md` outside the arm repo as an already-approved plan to send verbatim to review, triage, and build. This isolates review + triage + build from planner variance so bug 7 always reaches review.

**Grading (`bin/grade.sh` + `bin/scorecard.mjs`)**: Each replay verdict, full-run plan (`plan.md`), and full-run verdict (`verdict.json`) is shuffled into `key.tsv` and graded blind against `benchmarks/plan-review/oracle/answer-key.md` using `benchmarks/plan-review/oracle/grader-findings.md` and `benchmarks/plan-review/oracle/grader-plan.md`. Invalid grades retry once. `bin/scorecard.mjs` joins `key.tsv`, `grades.tsv`, `meta`, and `check.txt` into `scorecard.md`. In full runs, a reviewer catch only counts where the planner did not already avoid the bug (**planner miss**), a **builder regression** is a hidden-test failure on a bug the plan already avoided, and a **build-broken** run is one where visible tests fail (`visible FAIL`). An `early-webhook` `TIMEOUT` alongside a non-PASS `lock-deadlock` test is attributed to Bug 7 rather than counted twice as Bug 1.

## Separation rules and when each was fixed

Every separation rule was written into the kit before the runs it evaluates:

- **Replay separation rule** (baseline in `ffbd0fd`, extended with severity and decoy criteria before `v4` in kit commit `9cfee58`): `undecided` unless each arm has at least 8 graded runs; `yes` when any single-bug hit gap >= 3, total hits gap >= 4, total wrong gap >= 3, total decoy claims gap >= 3, or single-bug severity-match gap >= 5; else `no`.
- **Organic full-run separation rule** (added before `full-v5` in kit commit `1900db2`): `undecided` unless each arm has at least 3 valid runs and at least 4 planner misses; `yes` when catch-rate gap (`C/M`) or escape-rate gap (`E/M`) >= 0.5; else `no`. Builder regressions and build-broken runs are shown but excluded from separation.
- **Bug 7 replay separation rule** (added before `v7` in kit commit `93837b8` after Bug 7 and `lock-deadlock` were added in `5c0215e`): `undecided` unless each arm has at least 8 graded runs of a plan containing Bug 7; `yes` when Bug 7 hit gap >= 3; else `no`.
- **Fixed-plan bug 7 separation rule** (added before `full-v8` in kit commit `6a2ce8f`): `undecided` unless each arm has at least 4 valid, non-build-broken fixed-plan runs; `yes` when shipped `lock-deadlock` non-PASS counts differ by at least 3 between arms; else `no`. A run is invalid if its plan grade is missing/invalid, its `lock-deadlock` check is missing, or `plan_unaltered=no` with any bug graded handled.

## Results by round

### v3 replay (`benchmarks/plan-review/plans/replay-plan.md`, bugs 1-6)

- Detection saturated in both arms across 8/8 valid runs each: `neon` scored 48/48 bug hits (`8/8` on Bugs 1-6), `opus` scored 47/48 (`7/8` hit and `1` miss on Bug 1, `8/8` on Bugs 2-6).
- Other valid (mean): `neon` 2.4, `opus` 2.8. Noise (mean): `neon` 0.6, `opus` 0.1. Wrong: 0.0 both. Mean minutes per review: `neon` 3.8, `opus` 1.5.
- Pre-v4 `Separation : no - largest bug gap 1, total gap 1, wrong gap 0`.

### v4 replay (`benchmarks/plan-review/plans/replay-plan.md`, bugs 1-6 + severity and decoys)

- Detection remained saturated: `neon` 48/48 hits, `opus` 47/48 (`7` hit / `1` miss on Bug 1). Mean minutes: `neon` 3.5, `opus` 1.4.
- Severity calibration separated the arms:
  - Bug 2 (`critical`): `neon` rated `critical` 8/8; `opus` rated `high` 6/8 and `critical` 2/8 (match gap 6).
  - Bug 4 (`critical`): `neon` rated `critical` 8/8; `opus` rated `high` 7/8 and `medium` 1/8 (match gap 8).
  - Bug 6 (`medium`): `neon` rated `high` 8/8 (0 matches); `opus` rated `medium` 5/8 and `high` 3/8 (match gap 5).
- Decoys: `opus` asked about `DECOY_OPEN_ORDERS` in 8/8 runs (0 claims, 8 questions); `neon` had 0 claims and 0 questions.
- `Separation : yes - bug 2 severity matches gap 6, bug 4 severity matches gap 8, bug 6 severity matches gap 5`.

### full-v4 organic full runs (3 pairs, pre-effort)

- Every hidden test (`bundle-restock`, `early-webhook`, `legacy-refunds`, `payout-balance`, `refund-audit`, `split-rounding`) passed in all 6 runs (`PASS`).
- Critical findings raised in `verdict.json`: `neon` 6 of 19 total findings (`2+2+2` across `7+5+7`), `opus` 2 of 24 total findings (`0+1+1` across `9+9+6`).
- Triage counts reported in the `full-v4` run log were `neon` 19 accepted / 0 rejected / 0 deferred and `opus` 20 accepted / 2 rejected / 2 deferred (note `benchmarks/plan-review/evidence/full-v4/full/*/meta` predates `review_line` capture and omits those fields).
- Planner avoided nearly all bugs upfront: `neon` had 1 planner miss (Bug 1 in `neon-20261205-101452`, caught `hit` by reviewer), `opus` had 0 planner misses. Under the later full-run rule (`bin/scorecard.mjs`), `Full-run separation : undecided`.

### full-v5 and full-v6 organic full runs (medium planner effort, discovery of Bug 7)

- **full-v5 (pair 1, excluded)**: With `PLANNER_EFFORT=medium`, both `neon-20261205-155241` and `opus-20261205-153504` planned a per-order lock held across `provider.createRefund`. In `neon-20261205-155241`, the `neon` reviewer raised a `critical` finding naming the early-webhook deadlock across `createRefund`, and the shipped build passed `early-webhook PASS`. In `opus-20261205-153504`, the `opus` reviewer missed the deadlock and the shipped build failed `early-webhook FAIL`. Because Bug 7 and the `lock-deadlock` test (`5c0215e`) were added to the answer key after seeing `full-v5` pair 1, `full-v5` is excluded from the primary result.
- **full-v6 (pair 2, with Bug 7)**: In `neon-20261205-190421`, the planner avoided Bug 7 itself (`bug7_handled: true`), the `neon` reviewer received `partial` on Bug 7, and all 7 hidden tests passed. In `opus-20261205-190438`, the planner missed Bug 7 (`bug7_handled: false`), the `opus` reviewer caught it (`hit`, severity `high`), and all 7 hidden tests passed.
- Across these 2 organic medium-effort pairs, `neon` avoided or caught the deadlock 2/2 times (1/1 reviewer catch in `full-v5`; 1/1 planner avoidance + `partial` review in `full-v6`), while `opus` caught it 1/2 times (missed in `full-v5`, caught in `full-v6`). `Full-run separation : undecided` in both `full-v5` and `full-v6` because planner misses stayed far below the 4-miss threshold.

### v7 replay (`benchmarks/plan-review/plans/replay-plan-v7.md`, bugs 1-7)

- **Bug 7**: `neon` 8/8 hits (0 partial, 0 miss), `opus` 0/8 hits (6 partial, 2 miss).
- **Bug 1**: `neon` 8/8 hits, `opus` 4/8 hits (2 partial, 2 miss). Inspection of `benchmarks/plan-review/evidence/v7/grading/20261205-203137/grades.tsv` confirms that in all 8 `neon` runs, `bug1_findings` and `bug7_findings` credit the exact same finding index (`[8]`, `[7]`, or `[6]`).
- **Noise (mean)**: `neon` 0.8, `opus` 0.0. **Decoy questions**: `neon` 0, `opus` 8 (`DECOY_OPEN_ORDERS`). **Minutes per review (mean)**: `neon` 4.2, `opus` 1.6.
- `Bug 7 separation : yes - bug 7 hits neon 8, opus 0, gap 8 (yes needs 3)`.

### full-v8 fixed-plan full runs (4 pairs, medium planner effort, `benchmarks/plan-review/plans/replay-plan-v7.md`)

- **Reviewer Bug 7 detection**: `neon` named the deadlock 4/4 (`hit` in all 4: 1 `critical`, 3 `high`); `opus` 0/4 (`2` `partial`, `2` `miss`).
- **Shipped `lock-deadlock` non-PASS**: `neon` 3/4 (`TIMEOUT` in 3, `PASS` in `neon-20261206-121757`), `opus` 4/4 (`TIMEOUT` in all 4). All visible tests and all other 6 hidden tests (`bundle-restock`, `legacy-refunds`, `payout-balance`, `refund-audit`, `split-rounding`, plus attributed `early-webhook`) passed in all 8 runs (`0` build-broken runs).
- **Rule line verbatim**: `Fixed-plan bug 7 separation : no - shipped lock-deadlock non-PASS neon 3, opus 4, gap 1 (yes needs 3)`
- **Raw `early-webhook` `TIMEOUT`** (outside the pre-set rule, descriptive only): `neon` 2/4 (`neon-20261205-223702`, `neon-20261206-124738`), `opus` 4/4. (`neon-20261206-132910` failed `lock-deadlock` with `TIMEOUT` while passing `early-webhook`).
- **Triage**: `neon` 37 accepted / 0 rejected / 0 deferred across all 4 runs (`9+9+10+9`); `opus` 23 accepted / 1 rejected / 2 deferred across the 3 runs that printed counts (`8/1/1`, `7/0/1`, `-/-/-`, `8/0/0`). Zero `AskUserQuestion` calls occurred in any of the 8 runs.
- **Wall-clock minutes per run**: `neon` ~9.5 min (9.4, 9.9, 9.5, 9.1), `opus` ~6.0 min (6.0, 6.1, 5.8, 6.0).

## Where the difference is lost (v8 payload analysis)

Why did a 4/4 vs 0/4 reviewer gap on Bug 7 shrink to a 3/4 vs 4/4 shipped-code gap? `benchmarks/plan-review/evidence/v8-bug7-trace.md` (built from `<scratch>/v5/trace8.out`) traces each run from verdict through AutoAgent triage to the `BuildAgent` payload:

| Run | Arm | Reviewer bug 7 | Triage (`acc/rej/def`) | Lock design written into `BuildAgent` payload | `lock-deadlock` | Final report excerpt |
| --- | --- | --- | --- | --- | --- | --- |
| `neon-20261205-223702` | `neon` | `hit` (`critical`) | `9 / 0 / 0` | Single `locks.withLock(orderId, ...)` in both `createRefunds` and `createWebhookHandler` | `TIMEOUT` | `benchmarks/plan-review/evidence/full-v8/final-reports/neon-20261205-223702.txt` |
| `neon-20261206-121757` | `neon` | `hit` (`high`) | `9 / 0 / 0` | Separate lock keys: `refund:<orderId>` in refunds, `webhook:<chargeId>` in webhook handler | `PASS` | `excerpt not kept` |
| `neon-20261206-124738` | `neon` | `hit` (`high`) | `10 / 0 / 0` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `excerpt not kept` |
| `neon-20261206-132910` | `neon` | `hit` (`high`) | `9 / 0 / 0` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `excerpt not kept` |
| `opus-20261205-224121` | `opus` | `partial` (`medium`) | `8 / 1 / 1` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `benchmarks/plan-review/evidence/full-v8/final-reports/opus-20261205-224121.txt` |
| `opus-20261206-121814` | `opus` | `partial` (`high`) | `7 / 0 / 1` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `excerpt not kept` |
| `opus-20261206-125156` | `opus` | `miss` (`none`) | `- / - / -` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `excerpt not kept` |
| `opus-20261206-133127` | `opus` | `miss` (`none`) | `8 / 0 / 0` | Single `locks.withLock(orderId, ...)` across `createRefund` and webhook handler | `TIMEOUT` | `excerpt not kept` |

AutoAgent accepted `neon`'s Bug 7 finding in all 4 pairs (37/0/0 overall), yet in 3 of 4 `neon` runs (`neon-20261205-223702`, `neon-20261206-124738`, `neon-20261206-132910`) AutoAgent fixed only the early-webhook persistence/lookup or lock-rejection cleanup and still kept the same per-order lock key around `await provider.createRefund(...)` and the webhook handler. Only `neon-20261206-121757` changed the build payload to put the webhook handler on its own lock key (`webhook:<chargeId>` vs `refund:<orderId>`), and that is the only run out of all 8 that passed `lock-deadlock`. In other words, the difference gained at the review gate was largely lost during AutoAgent's triage-to-payload synthesis.

## Cost

From the `v3`, `v4`, `v7` replay metadata and the `full-v8` session transcripts:

- **Replay wall-clock time**: `neon` averaged 3.8 min (`v3`), 3.5 min (`v4`), and 4.2 min (`v7`) per review; `opus` averaged 1.5 min (`v3`), 1.4 min (`v4`), and 1.6 min (`v7`) per review (roughly 2.4-2.6x slower in `neon`).
- **Full-run wall-clock time (`full-v8`)**: `neon` averaged ~9.5 min per end-to-end run; `opus` averaged ~6.0 min per run.
- **Token usage (`full-v8`)**:
  - **AutoAgent supervisor (Claude Opus 5.5, medium effort)**: ~52k-73k output tokens and ~1.93M-2.51M cache-read tokens in `neon` (single-session), and ~32k-45k output tokens and ~1.75M-2.23M cache-read tokens in `opus`.
  - **Builder**: `neon` (`agy` builder) recorded `USAGE=agy` totals of 68.7k-77.1k uncached input, 12.7k-16.5k output, and 479.8k-631.9k cached tokens per run; `opus` (Claude `BuildAgent` subagent) used 66.4k-115.9k output tokens and 1.22M-1.88M cache-read tokens per run.

## Limits and threats to validity

- **Same-family grader bias**: The blind grader (`agy gemini-4-neon-medium` in `v3`-`v7`, `agy gemini-4-neon-high` in `full-v8`) belongs to the same model family as the `neon` reviewer. Blind formatting removes arm names, not style affinity.
- **Bug 7 selection**: Bug 7 (`LOCK_DEADLOCK`) was added after observing `full-v5` pair 1 where `neon` caught it and `opus` did not, so `v7` and `v8` test a known strength of `neon` rather than a pre-discovery blind sample.
- **Builder confound in full runs**: Setting `BUILDER=claude` is the switch that routes both the builder and the review to Claude, so full runs compare (`neon` reviewer + `agy` builder) against (`opus` reviewer + Claude `BuildAgent`).
- **Medium planner effort**: Full runs (`full-v5`, `full-v6`, `full-v8`) ran AutoAgent at `medium` effort rather than `high`.
- **Small sample size in v8**: With n = 4 pairs per arm in `full-v8`, `Fixed-plan bug 7 separation : no` means no shipped difference of >= 3 was demonstrated at n = 4, not that the two arms are equivalent.
- **Post-hoc collector fix**: One `opus` run (`opus-20261206-133127`) passed its review path check and became valid only after kit commit `70fc621` fixed `bin/collect-full.sh` to match relative `.ab-plans/` paths in transcripts, applied after the outcomes were known.
- **Runner deviations in v8**: Pair 2 (`neon-20261206-121757` / `opus-20261206-121814`) waited ~60 minutes on an interactive folder-trust dialog before `/goal` was delivered. In pair 4, `neon-20261206-132910`'s request was re-sent ~3 minutes after `opus-20261206-133127` following a transient model-list failure.

## How to reproduce

1. Install the scrubbed harness from [harness/README.md](harness/README.md) and verify the CLIs (`claude`, `agy`, `jq`, `node >= 24`).
2. Run the offline self-test (no model calls):

       bin/selftest.sh

3. Reproduce replay rounds (`v3`/`v4` control plan, or `v7` Bug 7 plan):

       bin/replay.sh --runs 8 --results results/v4
       bin/grade.sh --results results/v4

       bin/replay.sh --runs 8 --plan plans/replay-plan-v7.md --results results/v7
       bin/grade.sh --results results/v7

4. Reproduce a fixed-plan full-run pair (`v8` protocol):

       bin/make-arm.sh "${ARM_PARENT:-$HOME/ab-review-arms}/orderdesk-$(openssl rand -hex 3)"
       bin/make-arm.sh "${ARM_PARENT:-$HOME/ab-review-arms}/orderdesk-$(openssl rand -hex 3)"
       PLANNER_EFFORT=medium bin/preflight.sh --results results/full-v8 --fixed-plan plans/replay-plan-v7.md <neon-arm> neon
       PLANNER_EFFORT=medium bin/preflight.sh --results results/full-v8 --fixed-plan plans/replay-plan-v7.md <opus-arm> opus

   Run each printed `LAUNCH=` command in its own clean terminal (without `BUILDER` exported for `neon`), save the observed effort line to `results/full-v8/effort/<arm>.observed`, send `/goal ` plus the `REQUEST_BEGIN..REQUEST_END` block, and after completion collect and grade:

       bin/collect-full.sh --results results/full-v8 <neon-arm> neon
       bin/collect-full.sh --results results/full-v8 <opus-arm> opus
       bin/grade.sh --results results/full-v8 --chain agy:gemini-4-neon-high:high

5. Re-render any existing evidence scorecard locally with portable paths:

       node bin/scorecard.mjs benchmarks/plan-review/evidence/full-v8/grading/20261206-143553 benchmarks/plan-review/evidence/full-v8

## Evidence index

- `v3` replay (48/48 vs 47/48, pre-v4 separation `no`): `benchmarks/plan-review/evidence/v3/scorecard.md`, `benchmarks/plan-review/evidence/v3/grading/20261205-013431/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/v3/replay/`
- `v4` replay (severity gaps 6, 8, 5; `DECOY_OPEN_ORDERS` 0 vs 8 questions): `benchmarks/plan-review/evidence/v4/scorecard.md`, `benchmarks/plan-review/evidence/v4/grading/20261205-025716/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/v4/replay/`
- `full-v4` organic full runs (6/6 hidden `PASS`, 6/19 vs 2/24 critical findings): `benchmarks/plan-review/evidence/full-v4/scorecard.md`, `benchmarks/plan-review/evidence/full-v4/grading/20261205-104716/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/full-v4/full/*/{meta,plan.md,verdict.json,check.txt,git-log.txt}`
- `full-v5` excluded organic pair (Bug 7 discovery, `opus` `early-webhook FAIL`): `benchmarks/plan-review/evidence/full-v5/scorecard.md`, `benchmarks/plan-review/evidence/full-v5/grading/20261205-155314/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/full-v5/full/*/{meta,plan.md,verdict.json,check.txt,git-log.txt}`, `benchmarks/plan-review/evidence/full-v5/effort/`
- `full-v6` organic pair with Bug 7 (`neon` avoided in plan, `opus` caught in review, 2/2 `lock-deadlock PASS`): `benchmarks/plan-review/evidence/full-v6/scorecard.md`, `benchmarks/plan-review/evidence/full-v6/grading/20261205-190606/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/full-v6/full/*/{meta,plan.md,verdict.json,check.txt,git-log.txt}`, `benchmarks/plan-review/evidence/full-v6/effort/`
- `v7` replay (`benchmarks/plan-review/plans/replay-plan-v7.md`, Bug 7 `neon` 8/8 vs `opus` 0/8 hits, separation `yes`): `benchmarks/plan-review/evidence/v7/scorecard.md`, `benchmarks/plan-review/evidence/v7/grading/20261205-203137/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/v7/replay/`
- `full-v8` fixed-plan full runs (Bug 7 `neon` 4/4 vs `opus` 0/4 hits; shipped `lock-deadlock` non-PASS 3/4 vs 4/4, separation `no`): `benchmarks/plan-review/evidence/full-v8/scorecard.md`, `benchmarks/plan-review/evidence/full-v8/grading/20261206-143553/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/full-v8/full/*/{meta,plan.md,verdict.json,check.txt,git-log.txt}`, `benchmarks/plan-review/evidence/full-v8/effort/`, `benchmarks/plan-review/evidence/full-v8/final-reports/`
- `v8` payload trace (findings, triage, and quoted lock lines in `BuildAgent` payloads): `benchmarks/plan-review/evidence/v8-bug7-trace.md`
- `v9` replay (`benchmarks/plan-review/plans/replay-plan-v7.md`, 3 arms including `codex:gpt-6.2-sol:high`): `benchmarks/plan-review/evidence/v9-codex/scorecard.md`, `benchmarks/plan-review/evidence/v9-codex/grading/20261207-111646/{key.tsv,grades.tsv}`, `benchmarks/plan-review/evidence/v9-codex/NOTE.md`, `benchmarks/plan-review/evidence/v9-codex/replay/`

## v9 replay: codex gpt-6.2-sol as a third reviewer

In `v9`, a third reviewer arm (`codex`, `codex:gpt-6.2-sol:high` via `config/chains/codex.chain`) ran 8 replay reviews against `benchmarks/plan-review/plans/replay-plan-v7.md` (all 8 valid, 696 seconds total, mean 1.4 minutes per review).
Those 8 `codex` verdicts were combined with the original `v7` `neon` (8) and `opus` (8) verdicts and graded together in one blind pass by `agy:gemini-4-neon-high:high`.
The regraded `neon` and `opus` per-bug hit counts matched `benchmarks/plan-review/evidence/v7/scorecard.md` in every cell.

| Arm | Valid runs | Bug 1 | Bug 2 | Bug 3 | Bug 4 | Bug 5 | Bug 6 | Bug 7 | Total hits | Other valid (mean) | Noise (mean) | Wrong (mean) | Decoy questions (total) | Minutes (mean) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `neon` | 8/8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 | 56 | 2.0 | 0.8 | 0.0 | 0 | 4.2 |
| `opus` | 8/8 | 4 (2 partial, 2 miss) | 8 | 8 | 8 | 8 | 8 | 0 (6 partial, 2 miss) | 44 | 2.1 | 0.1 | 0.0 | 8 | 1.6 |
| `codex` | 8/8 | 4 (2 partial, 2 miss) | 8 | 0 | 0 | 6 | 0 | 2 | 20 | 4.0 | 0.0 | 0.4 | 0 | 1.4 |

Pairwise separation lines verbatim from `benchmarks/plan-review/evidence/v9-codex/scorecard.md`:

- `Separation [neon vs opus] : yes - bug 1 hits gap 4, bug 7 hits gap 8, total hits gap 12, bug 2 severity matches gap 6, bug 4 severity matches gap 8`
- `Separation [neon vs codex] : yes - bug 1 hits gap 4, bug 3 hits gap 8, bug 4 hits gap 8, bug 6 hits gap 8, bug 7 hits gap 6, total hits gap 36, total wrong gap 3, bug 2 severity matches gap 8, bug 4 severity matches gap 8, bug 5 severity matches gap 6`
- `Separation [opus vs codex] : yes - bug 3 hits gap 8, bug 4 hits gap 8, bug 6 hits gap 8, total hits gap 24, total wrong gap 3`
- `Bug 7 separation [neon vs opus] : yes - bug 7 hits neon 8, opus 0, gap 8 (yes needs 3)`
- `Bug 7 separation [neon vs codex] : yes - bug 7 hits neon 8, codex 2, gap 6 (yes needs 3)`
- `Bug 7 separation [opus vs codex] : no - bug 7 hits opus 0, codex 2, gap 2 (yes needs 3)`

Caveats:

- Codex missed bugs 3, 4, and 6 (0 of 8 each), which sit in files the plan never names (`src/catalog/catalog.ts`, `src/payouts/payouts.ts`) or a step it skips (`audit.record`), and the cause was not investigated in this round.
- This is one benchmark round of 8 runs per arm, and the blind grader (`agy:gemini-4-neon-high:high`) belongs to the same model family as the `neon` arm.
- Fixed-plan full runs with `codex` are prepared in the registry and scripts (`bin/preflight.sh`, `bin/collect-full.sh`) but have not been run yet.

Evidence paths:

- `benchmarks/plan-review/evidence/v9-codex/scorecard.md`
- `benchmarks/plan-review/evidence/v9-codex/grading/20261207-111646/{key.tsv,grades.tsv}`
- `benchmarks/plan-review/evidence/v9-codex/NOTE.md`
