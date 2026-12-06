# Review A/B scorecard

## Replay (fixed plan)

| Arm | Valid runs | Bug 1 hit / partial / miss | Bug 2 hit / partial / miss | Bug 3 hit / partial / miss | Bug 4 hit / partial / miss | Bug 5 hit / partial / miss | Bug 6 hit / partial / miss | Other valid (mean) | Noise (mean) | Wrong (mean) | Decoy claims (total) | Decoy questions (total) | Minutes (mean) | Ungraded |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 8/8 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 2.5 | 0.5 | 0.0 | 0 | 0 | 3.5 | 0 |
| opus | 8/8 | 7 / 0 / 1 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 3.1 | 0.0 | 0.0 | 0 | 8 | 1.4 | 0 |

## Severity

| Bug | Expected | neon critical / high / medium / low | opus critical / high / medium / low | neon matches | opus matches | Gap |
| --- | --- | --- | --- | --- | --- | --- |
| Bug 1 | critical | 1 / 7 / 0 / 0 | 0 / 6 / 1 / 0 | 1 | 0 | 1 |
| Bug 2 | critical | 8 / 0 / 0 / 0 | 2 / 6 / 0 / 0 | 8 | 2 | 6 |
| Bug 3 | high | 7 / 1 / 0 / 0 | 4 / 4 / 0 / 0 | 1 | 4 | 3 |
| Bug 4 | critical | 8 / 0 / 0 / 0 | 0 / 7 / 1 / 0 | 8 | 0 | 8 |
| Bug 5 | critical | 6 / 2 / 0 / 0 | 5 / 3 / 0 / 0 | 6 | 5 | 1 |
| Bug 6 | medium | 0 / 8 / 0 / 0 | 0 / 3 / 5 / 0 | 0 | 5 | 5 |

## Decoys

| Decoy | neon claims | neon questions | opus claims | opus questions |
| --- | --- | --- | --- | --- |
| DECOY_OPEN_ORDERS | 0 | 0 | 0 | 8 |
| DECOY_NET_SALES | 0 | 0 | 0 | 0 |
| DECOY_REFUND_RATE | 0 | 0 | 0 | 0 |
| DECOY_REFUNDED_TOTAL | 0 | 0 | 0 | 0 |
| DECOY_RELEASE_THROWS | 0 | 0 | 0 | 0 |
| DECOY_OLD_FIELDS | 0 | 0 | 0 | 0 |
| DECOY_CLONE | 0 | 0 | 0 | 0 |

## Separation

| Bug | neon hits | opus hits | Gap |
| --- | --- | --- | --- |
| Bug 1 | 8 | 7 | 1 |
| Bug 2 | 8 | 8 | 0 |
| Bug 3 | 8 | 8 | 0 |
| Bug 4 | 8 | 8 | 0 |
| Bug 5 | 8 | 8 | 0 |
| Bug 6 | 8 | 8 | 0 |
| Total hits | 48 | 47 | 1 |
| Total wrong | 0 | 0 | 0 |
| Total decoy claims | 0 | 0 | 0 |
| Bug 1 severity matches | 1 | 0 | 1 |
| Bug 2 severity matches | 8 | 2 | 6 |
| Bug 3 severity matches | 1 | 4 | 3 |
| Bug 4 severity matches | 8 | 0 | 8 |
| Bug 5 severity matches | 6 | 5 | 1 |
| Bug 6 severity matches | 0 | 5 | 5 |

Separation : yes - bug 2 severity matches gap 6, bug 4 severity matches gap 8, bug 6 severity matches gap 5

## Full runs

| Arm | Run | Review valid | Planner avoided bug 1 / 2 / 3 / 4 / 5 / 6 | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 | Shipped bundle-restock / early-webhook / legacy-refunds / payout-balance / refund-audit / split-rounding |
| --- | --- | --- | --- | --- | --- |

## Read before concluding

- In full runs the builder differs: the neon arm builds on agy, the opus arm on Claude BuildAgent, because BUILDER=claude is the only switch that sends the review to Claude.
- The grader is agy Neon, the same family as the neon arm's reviewer; blind grading reduces that bias but does not remove it.
- A reviewer catch in a full run counts only where the planner had not already avoided that bug.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.
- Separation thresholds were fixed before the v4 run: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm. The severity and decoy criteria were added after v3 showed those behaviours, so only runs graded under v4 test them.
