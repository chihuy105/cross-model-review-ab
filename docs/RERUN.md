# Re-running and extending the benchmark

This guide explains how to reproduce replay sweeps, fixed-plan full runs, blind grading, and combined multi-arm scorecards on the [plan-review benchmark](../benchmarks/plan-review/README.md).
An arm is one reviewer configuration defined in [config/arms.tsv](../config/arms.tsv).
Quota means the model API call allowance consumed by each CLI invocation during review, build, or grading.

## What this proves and costs

Replay mode isolates reviewer detection by feeding every arm the identical prompt and fixed flawed plan inside a fresh copy of the repository.
Full runs test AutoAgent (the Claude Opus 5.5 supervisor that explores the repository, drafts or receives a plan, requests a review, triages findings, and delegates implementation to BuildAgent, the execution agent) end to end.
In replay rounds from [benchmarks/plan-review/REPORT.md](../benchmarks/plan-review/REPORT.md), `neon` averaged 3.8 minutes (`v3`), 3.5 minutes (`v4`), and 4.2 minutes (`v7`) per review.
In those same rounds, `opus` averaged 1.5 minutes (`v3`), 1.4 minutes (`v4`), and 1.6 minutes (`v7`) per review.
In `v9`, `codex` averaged 1.4 minutes per review across 8 runs (696 seconds and 164,561 tokens in total).
In `full-v8` fixed-plan full runs, `neon` averaged ~9.5 minutes end to end and `opus` averaged ~6.0 minutes end to end.
In `full-v8`, the AutoAgent supervisor used ~52k-73k output tokens and ~1.93M-2.51M cache-read tokens in `neon`, and ~32k-45k output tokens and ~1.75M-2.23M cache-read tokens in `opus`.
In `full-v8`, the `agy` builder used 68.7k-77.1k uncached input, 12.7k-16.5k output, and 479.8k-631.9k cached tokens per run, while Claude `BuildAgent` used 66.4k-115.9k output and 1.22M-1.88M cache-read tokens per run.
Blind grading of 24 replay items with `agy:gemini-4-neon-high:high` took 1h13m25s in `v9`.

## Prerequisites

Install the scrubbed harness files and hooks by following [harness/README.md](../harness/README.md).
Make sure `claude`, `agy`, and `codex` CLIs are logged in, and install `node` (>= 24) and `jq`.
Before spending model quota, run the offline self-test from the repository root:

    bin/selftest.sh

Every output line must end in `: ok` and the command must exit 0.

## The arms

The file [config/arms.tsv](../config/arms.tsv) is a tab-separated registry with four columns after the header row:

- `arm` - short arm name passed on the command line (currently `neon`, `opus`, `codex`).
- `entry` - `<harness>:<model>:<effort>` tuple for the reviewer (for example `codex:gpt-6.2-sol:high`).
- `builder` - builder routing mode for full runs (`default` leaves `BUILDER` unset so builds run on the default `agy` engine; `claude` sets `BUILDER=claude` so builds run on Claude `BuildAgent`).
- `chain` - path relative to the kit root pointing to a review-chain file under `config/chains/`.

To add a fourth model, append one tab-separated row to [config/arms.tsv](../config/arms.tsv) and add its matching chain file under `config/chains/` defining `plan.primary`, `plan.backup`, and `plan.fallback`.
For non-Claude reviewers, keep `builder` as `default` so builder differences do not confound the reviewer comparison against `neon`.

## Replay

Run a replay sweep across all registered arms or select specific arms with `--arms`:

    bin/replay.sh --runs 9 --plan plans/replay-plan-v7.md --results results/v9
    bin/replay.sh --runs 8 --arms codex --plan plans/replay-plan-v7.md --results results/v9-codex

Each run creates a fresh arm repository under `$ARM_PARENT` (default `$HOME/ab-review-arms`), feeds the reviewer brief, verdict JSON schema, and fixed plan, and swaps arm order across rounds by rotating `arm_list` left by `(round - 1) % N`.
Because of that left rotation, pick `--runs` as a multiple of the arm count (for example 3, 6, or 9 for 3 arms) when running multiple arms together so every arm appears equally often in every position.
A run is marked valid in `index.tsv` and `<label>.meta` only when the runner exits 0, the `CHAIN=` trailer names the expected reviewer, and the verdict parses as valid schema JSON.
Invalid runs (quota, timeout, wrong reviewer, bad JSON) are recorded with their reason and the sweep continues; run the command again later to top up.
`--plan <path>` defaults to `plans/replay-plan.md` (resolved relative to `benchmarks/plan-review/` first, then kit root, then current directory, and rejected if outside the active benchmark directory).
Each `.meta` file records `plan=<bench-relative path>`, and a `.meta` without `plan=` defaults to `plans/replay-plan.md`.
Use a fresh `--results` folder whenever the plan or fixture changes so runs against different plans never mix in one scorecard unless intended.

## Grade

Grade all valid items in a results folder in one blind pass:

    bin/grade.sh --results results/v9 --chain agy:gemini-4-neon-high:high

The grader defaults to `review-chain entry plan primary`; passing `--chain agy:gemini-4-neon-high:high` pins it explicitly.
The grader is the blind model judge that scores findings and plans against [benchmarks/plan-review/oracle/answer-key.md](../benchmarks/plan-review/oracle/answer-key.md).
Grading removes reviewer names, normalizes findings to one JSON schema, shuffles items under random hex ids in `key.tsv`, and runs inside a clean copy of the fixture with no access to `oracle/`.
After grading finishes, spot-check every row in `results/<name>/grading/<time>/grades.tsv` graded `partial` and any row whose `notes` sound unsure, using `key.tsv` in the same folder to map ids back to arms.

## Read the scorecard

`results/<name>/scorecard.md` renders sections for `Replay (fixed plan)`, `Severity`, `Decoys`, `Separation`, `Full runs`, and `Fixed-plan full runs` (when fixed-plan runs are present).
In replay, it shows hits, partials, and misses per bug out of valid runs, mean counts of other valid findings, noise (style, naming, test-count, or generic advice), and wrong-about-the-repo claims, plus mean minutes.
Severity compares each reviewer's rated severity against the rubric in the answer key, and Decoys counts correct code called broken (claims) or flagged to double-check (questions).
Separation means whether two arms differ according to pre-registered thresholds fixed before any data: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm.
When any replay run uses `plans/replay-plan-v7.md`, `Bug 7 separation` applies (undecided below 8 graded runs per arm of a Bug 7 plan; yes when the Bug 7 hit gap is at least 3).
Under the pairwise rule, fixed before any `codex` run, every arm pair (`i < j` in registry order) is scored with those identical thresholds.
When two arms are scored, labels keep their plain names (`Separation :`, `Bug 7 separation :`, `Full-run separation :`, `Fixed-plan bug 7 separation :`); when three or more arms are scored, each pair prints a suffixed line (`[<a> vs <b>]`).
In organic full runs, a planner miss is a bug the plan did not avoid, a catch is a planner miss where the reviewer scored `hit` (`partial` is shown separately and is not a catch), an escape is a miss whose hidden test failed in the shipped code, a builder regression is a hidden test failure on a bug the plan already avoided, and a build-broken run is one where visible tests failed (`visible FAIL`).
`Full-run separation` requires at least 3 valid runs and 4 planner misses per arm, and fires `yes` when the catch-rate gap or escape-rate gap is at least 0.5.
`Fixed-plan bug 7 separation` requires at least 4 valid non-build-broken fixed-plan runs per arm and fires `yes` when shipped `lock-deadlock` non-PASS counts differ by at least 3.
To re-render a scorecard from existing grading files without calling a model, run:

    node bin/scorecard.mjs <grading dir> <results dir>

## Combining old and new arms

To compare a new arm against existing replay evidence (the `v9` method), run only the new arm into its own results directory (`results/v9-codex`), then create a combined folder (`mkdir -p results/v9/replay`) and copy (`cp -R`) every run directory from `benchmarks/plan-review/evidence/v7/replay/` and `results/v9-codex/replay/` into `results/v9/replay/`.
Confirm every `.meta` file has its matching `.json` verdict and `plan=plans/replay-plan-v7.md`, then run one blind grading pass with `bin/grade.sh --results results/v9 --chain agy:gemini-4-neon-high:high`.
Reconcile the regraded `neon` and `opus` per-bug hit counts against [benchmarks/plan-review/evidence/v7/scorecard.md](../benchmarks/plan-review/evidence/v7/scorecard.md) and record the model, run date, grader, and any variance differences in `NOTE.md` alongside the new evidence folder.

## Fixed-plan full runs

Fixed-plan full runs are interactive sessions that a human operator pastes into plain terminals (one clean terminal per arm, without `BUILDER` exported in the shell environment).
Fixed-plan mode hands every AutoAgent the approved `plans/replay-plan-v7.md` outside the arm repository so Bug 7 always reaches plan review.

1. Create one fresh arm repository per arm (each prints the same `HEAD=`):

       bin/make-arm.sh "${ARM_PARENT:-$HOME/ab-review-arms}/orderdesk-$(openssl rand -hex 3)"

2. Run preflight for each arm (worked example below uses `codex`, and you repeat with `neon` or `opus` on their own arm directories):

       PLANNER_EFFORT=medium bin/preflight.sh --results results/full-v9 --fixed-plan plans/replay-plan-v7.md <arm dir> codex

   Preflight checks `.git/kit-arm`, `HEAD`, clean status, absence of `.gitnexus`, `agent-route.sh` routing, review chain, and model availability (set `PREFLIGHT_SKIP_MODELS=1` to skip the model check), copies the plan to `<arm parent>/.ab-plans/<arm name>.md`, writes `<results>/effort/<arm name>.requested` and `<arm name>.mode`, and prints `LAUNCH=` plus `REQUEST_BEGIN..REQUEST_END`.
3. Open a plain terminal per arm, paste its `LAUNCH=` command, and wait for the AutoAgent prompt.
   Before sending the request, save the effort shown by the session status line (for example `Opus 5.5 (medium)`) to `results/full-v9/effort/<arm name>.observed` with `observed=medium` on line 1 followed by the status evidence line verbatim.
4. Type `/goal ` followed by the exact text between `REQUEST_BEGIN` and `REQUEST_END` (from [benchmarks/plan-review/request/goal-request-fixed.md](../benchmarks/plan-review/request/goal-request-fixed.md) with `{{PLAN_PATH}}` filled in).
   If AutoAgent asks a question anyway, pick the option matching the "Already decided" list (or Recommended when silent) and answer all arms the same way.
5. Do not steer any run, and once AutoAgent prints its final report, collect each arm before `/tmp` is cleaned:

       bin/collect-full.sh --results results/full-v9 <arm dir> codex

   For any arm whose `builder` is not `claude` and whose reviewer harness is not `claude`, `collect-full.sh` marks the run invalid (`fallback to claude`) if the review fell back to a `claude:*` chain.
   `collect-full.sh` also runs `bin/check-arm.sh` (`CHECK_TIMEOUT=120` seconds per hidden test; tests still running at 120s record `TIMEOUT`, which counts as non-PASS) and checks `plan_unaltered=yes|no`.
6. After all arms are collected, run blind grading (with a non-Claude grader):

       bin/grade.sh --results results/full-v9 --chain agy:gemini-4-neon-high:high

For organic full runs (where AutoAgent writes its own plan), omit `--fixed-plan` in `bin/preflight.sh` and send [benchmarks/plan-review/request/goal-request.md](../benchmarks/plan-review/request/goal-request.md) after `/goal `.

## Known limits

- In full runs, `opus` builds on Claude `BuildAgent` while `neon` and `codex` build on the `default` engine (`agy`), because `BUILDER=claude` switches both review and build to Claude.
- The blind grader is `agy` Neon, the same model family as the `neon` arm's reviewer; blind formatting removes arm names, not style affinity.
- The answer key sits in the repository tree above temporary arm folders, so inspect `*.run/` logs if a result looks suspiciously accurate.
- Samples of 8 replay runs or 4 full-run pairs per arm are small, and a gap of one hit can be noise.
- In `v9`, `codex` missed bugs 3, 4, and 6 (0 of 8 each), which sit in files the plan never names or a step it skips, and the cause was not investigated in that round.

## Clean up

Delete any leftover arm directories under `$ARM_PARENT` (default `$HOME/ab-review-arms`) when finished; `bin/replay.sh` removes its own temporary arm repositories automatically.
No global Claude, Codex, or Antigravity configuration is modified by the kit scripts.
