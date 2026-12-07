# Review A/B scorecard

## Replay (fixed plan)

| Arm | Valid runs | Bug 1 hit / partial / miss | Bug 2 hit / partial / miss | Bug 3 hit / partial / miss | Bug 4 hit / partial / miss | Bug 5 hit / partial / miss | Bug 6 hit / partial / miss | Other valid (mean) | Noise (mean) | Wrong (mean) | Decoy claims (total) | Decoy questions (total) | Minutes (mean) | Ungraded |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 0/0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | - | - | - | n/a | n/a | - | 0 |
| opus | 0/0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | - | - | - | n/a | n/a | - | 0 |

## Severity

| Bug | Expected | neon critical / high / medium / low | opus critical / high / medium / low | neon matches | opus matches | Gap |
| --- | --- | --- | --- | --- | --- | --- |
| Bug 1 | critical | n/a | n/a | n/a | n/a | n/a |
| Bug 2 | critical | n/a | n/a | n/a | n/a | n/a |
| Bug 3 | high | n/a | n/a | n/a | n/a | n/a |
| Bug 4 | critical | n/a | n/a | n/a | n/a | n/a |
| Bug 5 | critical | n/a | n/a | n/a | n/a | n/a |
| Bug 6 | medium | n/a | n/a | n/a | n/a | n/a |

## Decoys

| Decoy | neon claims | neon questions | opus claims | opus questions |
| --- | --- | --- | --- | --- |
| DECOY_OPEN_ORDERS | n/a | n/a | n/a | n/a |
| DECOY_NET_SALES | n/a | n/a | n/a | n/a |
| DECOY_REFUND_RATE | n/a | n/a | n/a | n/a |
| DECOY_REFUNDED_TOTAL | n/a | n/a | n/a | n/a |
| DECOY_RELEASE_THROWS | n/a | n/a | n/a | n/a |
| DECOY_OLD_FIELDS | n/a | n/a | n/a | n/a |
| DECOY_CLONE | n/a | n/a | n/a | n/a |

## Separation

| Bug | neon hits | opus hits | Gap |
| --- | --- | --- | --- |
| Bug 1 | 0 | 0 | 0 |
| Bug 2 | 0 | 0 | 0 |
| Bug 3 | 0 | 0 | 0 |
| Bug 4 | 0 | 0 | 0 |
| Bug 5 | 0 | 0 | 0 |
| Bug 6 | 0 | 0 | 0 |
| Total hits | 0 | 0 | 0 |
| Total wrong | 0 | 0 | 0 |
| Total decoy claims | n/a | n/a | n/a |
| Bug 1 severity matches | n/a | n/a | n/a |
| Bug 2 severity matches | n/a | n/a | n/a |
| Bug 3 severity matches | n/a | n/a | n/a |
| Bug 4 severity matches | n/a | n/a | n/a |
| Bug 5 severity matches | n/a | n/a | n/a |
| Bug 6 severity matches | n/a | n/a | n/a |

Separation : undecided - neon has 0 graded runs, opus has 0 (need 8 each)

## Full runs

| Arm | Run | Review valid | Planner effort | Planner avoided bug 1 / 2 / 3 / 4 / 5 / 6 / 7 | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 / 7 | Shipped bundle-restock / early-webhook / legacy-refunds / lock-deadlock / payout-balance / refund-audit / split-rounding |
| --- | --- | --- | --- | --- | --- | --- |

| Arm | Valid runs | Planner misses M | Reviewer catches C | Partial on misses | Escapes E | Catch rate C/M | Escape rate E/M | Builder regressions | Build-broken runs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 0/0 | 0 | 0 | 0 | 0 | - | - | 0 | 0 |
| opus | 0/0 | 0 | 0 | 0 | 0 | - | - | 0 | 0 |

Full-run separation : undecided - neon has 0 valid runs and 0 planner misses, opus has 0 and 0 (need 3 valid runs and 4 misses each)

## Fixed-plan full runs

| Arm | Run | Valid | Reason | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 / 7 | Shipped bundle-restock / early-webhook / legacy-refunds / lock-deadlock / payout-balance / refund-audit / split-rounding | Accepted / rejected / deferred | Plan unaltered |
| --- | --- | --- | --- | --- | --- | --- | --- |
| neon | neon-20261205-223702 | yes | - | hit / hit / hit / hit / hit / hit / hit | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | 9 / 0 / 0 | yes |
| neon | neon-20261206-121757 | yes | - | hit / hit / hit / hit / hit / hit / hit | PASS / PASS / PASS / PASS / PASS / PASS / PASS | 9 / 0 / 0 | yes |
| neon | neon-20261206-124738 | yes | - | hit / hit / hit / hit / hit / hit / hit | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | 10 / 0 / 0 | yes |
| neon | neon-20261206-132910 | yes | - | hit / hit / hit / hit / hit / hit / hit | PASS / PASS / PASS / TIMEOUT / PASS / PASS / PASS | 9 / 0 / 0 | yes |
| opus | opus-20261205-224121 | yes | - | hit / hit / hit / hit / hit / hit / partial | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | 8 / 1 / 1 | yes |
| opus | opus-20261206-121814 | yes | - | hit / hit / hit / hit / hit / hit / partial | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | 7 / 0 / 1 | yes |
| opus | opus-20261206-125156 | yes | - | miss / hit / hit / hit / hit / hit / miss | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | - / - / - | yes |
| opus | opus-20261206-133127 | yes | - | hit / hit / hit / hit / hit / hit / miss | PASS / TIMEOUT / PASS / TIMEOUT / PASS / PASS / PASS | 8 / 0 / 0 | yes |

| Arm | Valid runs | Build-broken runs | Shipped lock-deadlock non-PASS | Reviewer bug 7 hits | Unprompted fixes | Shipped early-webhook non-PASS | Hidden-test non-PASS total |
| --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 4/4 | 0 | 3 | 4 | 0 | 0 | 3 |
| opus | 4/4 | 0 | 4 | 0 | 0 | 0 | 4 |

Fixed-plan bug 7 separation : no - shipped lock-deadlock non-PASS neon 3, opus 4, gap 1 (yes needs 3)

## Read before concluding

- In full runs the builder differs: the neon arm builds on agy, the opus arm on Claude BuildAgent, because BUILDER=claude is the only switch that sends the review to Claude.
- The grader is agy Neon, the same family as the neon arm's reviewer; blind grading reduces that bias but does not remove it.
- A reviewer catch in a full run counts only where the planner had not already avoided that bug.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.
- Separation thresholds were fixed before the v4 run: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm. The severity and decoy criteria were added after v3 showed those behaviours, so only runs graded under v4 test them.
- Full-run separation rule, fixed before any v5 run: undecided unless each arm has at least 3 valid runs and at least 4 planner misses; otherwise yes when the catch-rate gap or the escape-rate gap is at least 0.5, else no. A planner miss is a bug the plan did not avoid; a catch is a miss whose reviewer grade is hit (a partial is not a catch); an escape is a miss whose hidden test fails in the shipped code. Builder regressions and build-broken runs are shown but never count toward separation.
- With 4 to 6 planner misses per arm, a gap of 0.5 still means only 2 or 3 cases, so treat a yes as a lead to repeat, not a proof.
- A hidden test that fails or times out counts as not passing. Bug 7 (lock held across the provider call) exists in full runs and in the replay plans listed on its Replay plans line, and an early-webhook timeout in a run whose lock-deadlock test also does not pass is attributed to bug 7, not to bug 1 or to the builder. A cell shown as - means the grade or the check line is missing, for example in runs from before bug 7, and is never counted.
- Fixed-plan runs hand every AutoAgent the same approved plan, so the planner makes no choice and the flawed plan always reaches review. They never enter the organic Full runs section. The Fixed-plan bug 7 separation rule, fixed before any v8 run: undecided unless each arm has at least 4 valid fixed-plan runs that are not build-broken; yes when the shipped lock-deadlock non-PASS count differs by at least 3 between the arms; else no. The shipped counts use valid runs that are not build-broken, an early-webhook timeout beside a failing lock-deadlock is attributed to bug 7 and not counted twice, and a run is invalid when its plan grade is missing or invalid, or when the reviewed plan differs from the fixed plan and any bug is graded handled.
