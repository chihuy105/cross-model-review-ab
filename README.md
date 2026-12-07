# Cross-Model Plan Review A/B Kit

## Results at a glance

Two setups of the same AI coding workflow (AutoAgent, an autonomous supervisor that plans, requests a review, and delegates implementation to a builder agent) were compared.
The only intended difference is who reviews the plan before it is built: a model from another family (agy, Gemini Neon) or a model from the same family as the planner (Claude Opus).
An arm is one reviewer configuration tested on the same task and code fixture.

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
Samples are small and the grader is from the agy model family; see [benchmarks/plan-review/REPORT.md](benchmarks/plan-review/REPORT.md) for the method, the separation rules fixed before each round, and every limit.

## Round v9: adding a third reviewer (codex gpt-6.2-sol)

Replay mode feeds every reviewer arm the same fixed flawed plan (`plans/replay-plan-v7.md`) inside a fresh copy of the fixture repository.

| What was measured | Runs per arm | agy Neon | Claude Opus | codex gpt-6.2-sol | Verdict |
| --- | --- | --- | --- | --- | --- |
| Bug 1: early webhook | 8 | 8 | 4 (2 partial, 2 miss) | 4 (2 partial, 2 miss) | neon leads opus and codex |
| Bug 2: split-refund rounding | 8 | 8 | 8 | 8 | Same |
| Bug 3: bundle restock | 8 | 8 | 8 | 0 | neon and opus lead codex |
| Bug 4: payout balance | 8 | 8 | 8 | 0 | neon and opus lead codex |
| Bug 5: legacy refunds | 8 | 8 | 8 | 6 | Same (gap 2) |
| Bug 6: missing audit entry | 8 | 8 | 8 | 0 | neon and opus lead codex |
| Bug 7: lock deadlock | 8 | 8 | 0 (6 partial) | 2 | neon beats opus (8 vs 0) and codex (8 vs 2); opus vs codex no separation (gap 2) |
| Total bug hits (out of 56) | 8 | 56 | 44 | 20 | Separation yes for all 3 pairs |

In v9, the codex arm (`codex:gpt-6.2-sol:high`) ran 8 valid replay reviews of `plans/replay-plan-v7.md` and was graded blind together with the original v7 neon and opus runs by agy Neon high.
The regraded neon and opus per-bug hit counts matched the original v7 scorecard in every cell.
Codex reviews averaged 1.4 minutes per run (696 seconds in total across 8 runs), with 4.0 other valid findings and 0.4 wrong claims per run on average.
Pairwise separation lines were computed under the same pre-registered thresholds fixed before any codex run.
In Bug 7 separation, `[neon vs codex]` is yes (neon 8, codex 2, gap 6), `[opus vs codex]` is no (opus 0, codex 2, gap 2), and `[neon vs opus]` is yes (neon 8, opus 0, gap 8).
As a caveat, codex missed bugs 3, 4, and 6 (0 of 8 each), which sit in files the plan never names or a step it skips, and the cause was not investigated in this round.
This result covers one benchmark round of 8 runs per arm, and the blind grader belongs to the same model family as the neon arm.
Full tables and blind grading records sit in [benchmarks/plan-review/evidence/v9-codex/scorecard.md](benchmarks/plan-review/evidence/v9-codex/scorecard.md).

Fixed-plan full runs with the codex arm are prepared but not run yet; see [docs/RERUN.md](docs/RERUN.md).

## Where things are

The benchmark repository holds the experiment results, runner scripts, and guides in these locations:

- Benchmark overview and bug list: [benchmarks/plan-review/README.md](benchmarks/plan-review/README.md)
- Experiment write-up and evidence index: [benchmarks/plan-review/REPORT.md](benchmarks/plan-review/REPORT.md)
- Step-by-step guide to re-run or extend rounds: [docs/RERUN.md](docs/RERUN.md)
- Contract for adding a new benchmark: [docs/NEW-BENCHMARK.md](docs/NEW-BENCHMARK.md)
- Scrubbed harness install and CLI prerequisites: [harness/README.md](harness/README.md)
- Collected scorecards, grades, and artifacts: [benchmarks/plan-review/evidence/](benchmarks/plan-review/evidence/)
- Arm registry mapping arm names to reviewer chains and builders: [config/arms.tsv](config/arms.tsv)
