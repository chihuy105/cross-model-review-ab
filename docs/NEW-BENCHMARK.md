# Adding a new benchmark

Only the `plan-review` benchmark exists in this repository today.
This document defines the contract a new benchmark (such as UI or code review) must meet to sit next to [benchmarks/plan-review/](../benchmarks/plan-review/).

## Folder layout

Each benchmark lives under `benchmarks/<name>/` with the following directories and files:

- `fixture/` - clean repository template copied into each arm repo by `bin/make-arm.sh`.
- `oracle/` - answer key (`answer-key.md`), `hidden/*.test.ts` checks, and blind grader prompt files (`grader-findings.md` and `grader-plan.md`).
- `plans/` or `tasks/` - fixed plans or task payloads fed to arms during replay and fixed-plan runs.
- `request/` - goal request templates for full runs (`goal-request.md` and `goal-request-fixed.md`).
- `evidence/` - committed round folders holding `scorecard.md`, `grading/<id>/{key.tsv,grades.tsv}`, `NOTE.md`, and run artifacts.
- `README.md` - short tour of the benchmark fixture, defects, and folders.
- `REPORT.md` - experiment write-up and evidence index for the benchmark.

Shared infrastructure stays at the repository root:

- `bin/` - kit scripts (`lib.sh`, `make-arm.sh`, `check-arm.sh`, `replay.sh`, `preflight.sh`, `collect-full.sh`, `grade.sh`, `scorecard.mjs`, `selftest.sh`).
- `config/arms.tsv` and `config/chains/` - shared registry of reviewer arms and chain files.
- `harness/` - scrubbed `~/.claude/` agent definitions, scripts, skills, and hooks.
- `test-support/` - offline unit tests (`scorecard.test.mjs`) and stub runner (`stub-runner.sh`).

## What the shared scripts provide

Two files read `BENCH` directly from the environment (`BENCH=${BENCH:-plan-review}`): [bin/lib.sh](../bin/lib.sh) and [bin/scorecard.mjs](../bin/scorecard.mjs).
Seven scripts source `bin/lib.sh` and automatically resolve `$bench` (`<kit>/benchmarks/$BENCH`): `bin/make-arm.sh`, `bin/check-arm.sh`, `bin/replay.sh`, `bin/preflight.sh`, `bin/collect-full.sh`, `bin/grade.sh`, and `bin/selftest.sh`.
With `BENCH=<name>`, those scripts copy `$bench/fixture`, read `$bench/oracle/hidden/*.test.ts`, resolve plans inside `$bench`, read `$bench/request/goal-request-fixed.md`, and pass `$bench/oracle/answer-key.md` and grader prompts to the grader.

Be aware of one current limit: `bin/scorecard.mjs` presently hard-codes the `plan-review` scoring logic (seven bugs, decoys, and the `lock-deadlock` / `early-webhook` attribution rules).
A new benchmark with a different metric or rubric must add its own scorecard script under `benchmarks/<name>/bin/` or extend `bin/scorecard.mjs` rather than assuming generic scoring already exists.

## What a new benchmark must supply

- A self-contained `fixture/` repository with visible unit tests and deterministic git commit history compatible with `bin/make-arm.sh` (or its own arm-setup helper if commits differ).
- A machine-checkable `oracle/answer-key.md` with numbered items and unique uppercase ids (the grader and scorecard match ids to hidden test filenames).
- Hidden tests under `oracle/hidden/*.test.ts` or an automated checker that emits `<label> PASS|FAIL|TIMEOUT` lines.
- Blind grader prompts (`oracle/grader-findings.md` and `oracle/grader-plan.md`) that strip reviewer names and work inside a clean fixture copy.
- A scorecard script or `bin/scorecard.mjs` extension that renders tables for any number of arms using pairwise `[<a> vs <b>]` separation lines.
- A pre-registered separation rule written into the scorecard script before collecting any run under that benchmark.

## Models and arms

Adding a reviewer model takes one row in [config/arms.tsv](../config/arms.tsv) and one chain file under `config/chains/`.
All shared scripts read the arm list, entry string, builder setting, and chain file from that registry.

## Pre-registration rule

Fix separation thresholds and inclusion criteria in code and documentation before running models against the benchmark.
If you add a bug, test, or threshold change after seeing data, report it as a new rule and exclude or mark prior runs rather than rewriting earlier criteria retroactively.

## Checklist to merge

- Offline checks in `bin/selftest.sh` (or benchmark-specific self-tests) pass with `BENCH=<name>` and end every line with `: ok`.
- At least one full stub run using `test-support/stub-runner.sh` completes replay, grade, and scorecard generation end to end.
- Any committed evidence folder includes `scorecard.md`, `grading/<id>/{key.tsv,grades.tsv}`, and a `NOTE.md` stating the models, date, grader, and any variance or caveats.
