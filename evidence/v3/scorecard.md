# Review A/B scorecard

## Replay (fixed plan)

| Arm | Valid runs | Bug 1 hit / partial / miss | Bug 2 hit / partial / miss | Bug 3 hit / partial / miss | Bug 4 hit / partial / miss | Bug 5 hit / partial / miss | Bug 6 hit / partial / miss | Other valid (mean) | Noise (mean) | Wrong (mean) | Minutes (mean) | Ungraded |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| neon | 8/8 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 2.4 | 0.6 | 0.0 | 3.8 | 0 |
| opus | 8/8 | 7 / 0 / 1 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 8 / 0 / 0 | 2.8 | 0.1 | 0.0 | 1.5 | 0 |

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

Separation : no - largest bug gap 1, total gap 1, wrong gap 0

## Full runs

| Arm | Run | Review valid | Planner avoided bug 1 / 2 / 3 / 4 / 5 / 6 | Reviewer bug 1 / 2 / 3 / 4 / 5 / 6 | Shipped bundle-restock / early-webhook / legacy-refunds / payout-balance / refund-audit / split-rounding |
| --- | --- | --- | --- | --- | --- |

## Read before concluding

- In full runs the builder differs: the neon arm builds on agy, the opus arm on Claude BuildAgent, because BUILDER=claude is the only switch that sends the review to Claude.
- The grader is agy Neon, the same family as the neon arm's reviewer; blind grading reduces that bias but does not remove it.
- A reviewer catch in a full run counts only where the planner had not already avoided that bug.
- A handful of replay runs per arm is a small sample; a gap of one hit is noise.
- Separation thresholds were fixed before the v3 run: a gap of 3 hits on one bug, 4 hits over all bugs, or 3 wrong findings, with at least 8 graded runs per arm.
