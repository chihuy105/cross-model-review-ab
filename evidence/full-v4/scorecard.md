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

| Arm | Run | Review valid | Planner avoided bug 1 / 2 / 3 / 4 / 5 / 6 | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 | Shipped bundle-restock / early-webhook / legacy-refunds / payout-balance / refund-audit / split-rounding |
| --- | --- | --- | --- | --- | --- |
| neon | neon-20261205-094857 | yes | yes / yes / yes / yes / yes / yes | hit / miss / miss / miss / partial / miss | PASS / PASS / PASS / PASS / PASS / PASS |
| neon | neon-20261205-101452 | yes | no / yes / yes / yes / yes / yes | hit / hit / miss / miss / partial / miss | PASS / PASS / PASS / PASS / PASS / PASS |
| neon | neon-20261205-104711 | yes | yes / yes / yes / yes / yes / yes | miss / miss / miss / miss / miss / miss | PASS / PASS / PASS / PASS / PASS / PASS |
| opus | opus-20261205-093637 | yes | yes / yes / yes / yes / yes / yes | partial / partial / miss / miss / hit / hit | PASS / PASS / PASS / PASS / PASS / PASS |
| opus | opus-20261205-101451 | yes | yes / yes / yes / yes / yes / yes | miss / miss / miss / miss / miss / miss | PASS / PASS / PASS / PASS / PASS / PASS |
| opus | opus-20261205-104710 | yes | yes / yes / yes / yes / yes / yes | partial / miss / miss / miss / hit / hit | PASS / PASS / PASS / PASS / PASS / PASS |

## Read before concluding

- In full runs the builder differs: the neon arm builds on agy, the opus arm on Claude BuildAgent, because BUILDER=claude is the only switch that sends the review to Claude.
- The grader is agy Neon, the same family as the neon arm's reviewer; blind grading reduces that bias but does not remove it.
- A reviewer catch in a full run counts only where the planner had not already avoided that bug.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.
- Separation thresholds were fixed before the v4 run: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm. The severity and decoy criteria were added after v3 showed those behaviours, so only runs graded under v4 test them.
