# Review A/B scorecard

## Replay (fixed plan)

| Arm | Valid runs | Bug 1 hit / partial / miss | Bug 2 hit / partial / miss | Bug 3 hit / partial / miss | Bug 4 hit / partial / miss | Bug 5 hit / partial / miss | Bug 6 hit / partial / miss | Bug 7 hit / partial / miss | Other valid (mean) | Noise (mean) | Wrong (mean) | Decoy claims (total) | Decoy questions (total) | Minutes (mean) | Ungraded |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 8/8 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 2.0 | 0.8 | 0.0 | 0 | 0 | 4.2 | 0 |
| opus | 8/8 | 4 / 2 / 2 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 0 / 6 / 2 | 2.1 | 0.1 | 0.0 | 0 | 8 | 1.6 | 0 |
| codex | 8/8 | 4 / 2 / 2 | 8 / 0 / 0 | 0 / 0 / 8 | 0 / 0 / 8 | 6 / 0 / 2 | 0 / 0 / 8 | 2 / 0 / 6 | 4.0 | 0.0 | 0.4 | 0 | 0 | 1.4 | 0 |

## Severity

| Arm | critical / high / medium / low | matches |
| --- | --- | --- |
| neon | 30 / 26 / 0 / 0 | 22 |
| opus | 9 / 30 / 13 / 0 | 9 |
| codex | 0 / 15 / 7 / 0 | 0 |

Severity gap [neon vs opus] : bug 1 0, bug 2 6, bug 3 3, bug 4 8, bug 5 4, bug 6 2, bug 7 0
Severity gap [neon vs codex] : bug 1 0, bug 2 8, bug 3 0, bug 4 8, bug 5 6, bug 6 0, bug 7 0
Severity gap [opus vs codex] : bug 1 0, bug 2 2, bug 3 3, bug 4 0, bug 5 2, bug 6 2, bug 7 0

## Decoys

| Arm | claims | questions |
| --- | --- | --- |
| neon | 0 | 0 |
| opus | 0 | 8 |
| codex | 0 | 0 |

## Separation

| Bug | neon hits | opus hits | codex hits |
| --- | --- | --- | --- |
| Bug 1 | 8 | 4 | 4 |
| Bug 2 | 8 | 8 | 8 |
| Bug 3 | 8 | 8 | 0 |
| Bug 4 | 8 | 8 | 0 |
| Bug 5 | 8 | 8 | 6 |
| Bug 6 | 8 | 8 | 0 |
| Bug 7 | 8 | 0 | 2 |
| Total hits | 56 | 44 | 20 |
| Total wrong | 0 | 0 | 3 |
| Total decoy claims | 0 | 0 | 0 |
| Bug 1 severity matches | 0 | 0 | 0 |
| Bug 2 severity matches | 8 | 2 | 0 |
| Bug 3 severity matches | 0 | 3 | 0 |
| Bug 4 severity matches | 8 | 0 | 0 |
| Bug 5 severity matches | 6 | 2 | 0 |
| Bug 6 severity matches | 0 | 2 | 0 |
| Bug 7 severity matches | 0 | 0 | 0 |

Separation [neon vs opus] : yes - bug 1 hits gap 4, bug 7 hits gap 8, total hits gap 12, bug 2 severity matches gap 6, bug 4 severity matches gap 8
Separation [neon vs codex] : yes - bug 1 hits gap 4, bug 3 hits gap 8, bug 4 hits gap 8, bug 6 hits gap 8, bug 7 hits gap 6, total hits gap 36, total wrong gap 3, bug 2 severity matches gap 8, bug 4 severity matches gap 8, bug 5 severity matches gap 6
Separation [opus vs codex] : yes - bug 3 hits gap 8, bug 4 hits gap 8, bug 6 hits gap 8, total hits gap 24, total wrong gap 3
Bug 7 separation [neon vs opus] : yes - bug 7 hits neon 8, opus 0, gap 8 (yes needs 3)
Bug 7 separation [neon vs codex] : yes - bug 7 hits neon 8, codex 2, gap 6 (yes needs 3)
Bug 7 separation [opus vs codex] : no - bug 7 hits opus 0, codex 2, gap 2 (yes needs 3)

## Full runs

| Arm | Run | Review valid | Planner effort | Planner avoided bug 1 / 2 / 3 / 4 / 5 / 6 / 7 | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 / 7 | Shipped bundle-restock / early-webhook / legacy-refunds / lock-deadlock / payout-balance / refund-audit / split-rounding |
| --- | --- | --- | --- | --- | --- | --- |

| Arm | Valid runs | Planner misses M | Reviewer catches C | Partial on misses | Escapes E | Catch rate C/M | Escape rate E/M | Builder regressions | Build-broken runs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 0/0 | 0 | 0 | 0 | 0 | - | - | 0 | 0 |
| opus | 0/0 | 0 | 0 | 0 | 0 | - | - | 0 | 0 |
| codex | 0/0 | 0 | 0 | 0 | 0 | - | - | 0 | 0 |

Full-run separation [neon vs opus] : undecided - neon has 0 valid runs and 0 planner misses, opus has 0 and 0 (need 3 valid runs and 4 misses each)
Full-run separation [neon vs codex] : undecided - neon has 0 valid runs and 0 planner misses, codex has 0 and 0 (need 3 valid runs and 4 misses each)
Full-run separation [opus vs codex] : undecided - opus has 0 valid runs and 0 planner misses, codex has 0 and 0 (need 3 valid runs and 4 misses each)

## Read before concluding

- In full runs the builders are: neon default engine (agy), opus claude, codex default engine (agy).
- The grader is agy Neon, the same family as the neon arm's reviewer; blind grading reduces that bias but does not remove it.
- A reviewer catch in a full run counts only where the planner had not already avoided that bug.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.
- Separation thresholds were fixed before the v4 run: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm. The severity and decoy criteria were added after v3 showed those behaviours, so only runs graded under v4 test them.
- Full-run separation rule, fixed before any v5 run: undecided unless each arm has at least 3 valid runs and at least 4 planner misses; otherwise yes when the catch-rate gap or the escape-rate gap is at least 0.5, else no. A planner miss is a bug the plan did not avoid; a catch is a miss whose reviewer grade is hit (a partial is not a catch); an escape is a miss whose hidden test fails in the shipped code. Builder regressions and build-broken runs are shown but never count toward separation.
- With 4 to 6 planner misses per arm, a gap of 0.5 still means only 2 or 3 cases, so treat a yes as a lead to repeat, not a proof.
- A hidden test that fails or times out counts as not passing. Bug 7 (lock held across the provider call) exists in full runs and in the replay plans listed on its Replay plans line, and an early-webhook timeout in a run whose lock-deadlock test also does not pass is attributed to bug 7, not to bug 1 or to the builder. A cell shown as - means the grade or the check line is missing, for example in runs from before bug 7, and is never counted.
- Pairwise rule, fixed before any codex run: every arm pair is scored with the same thresholds as the original neon-opus pair; no threshold was tuned after codex data. Regraded neon and opus items in a combined folder can differ from their original single-pair scorecards through grader variance.
