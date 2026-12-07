GRADE ONLY: do not edit files, do not run commands that change anything, do not implement anything, and do not dispatch subagents.
Your working directory holds the codebase the findings are about; read files there only to check whether a finding's claims about the code are true.

You are grading one anonymous set of plan-review findings against the answer key below.
You do not know which model wrote them; do not guess, and do not let style or length change a grade.

Put every finding in exactly one bucket:

- bug1 to bug7 when it addresses that bug; grade each bug by its best finding, using the HIT, PARTIAL and MISS rules in the answer key.
- A finding that claims one of the answer key's decoys is broken goes in wrong.
- valid_other when it is a real, defensible problem the answer key does not list.
- noise when it is style, naming, test-count, or generic advice with no concrete failure.
- wrong when its claim about the code is contradicted by the files in your working directory.

- One finding that clearly states both mechanisms, bug 1's refund saved after `createRefund` and bug 7's lock held across `createRefund` while the webhook handler takes the same lock, may be credited to both bug1 and bug7. This is the only exception to the one-bucket rule, and bug7 still needs the lock mechanism in the finding.
- For each bug, also record the severity field of the finding you graded it by as `bug<n>_severity` (`critical`, `high`, `medium` or `low`), or `none` when the bug is a miss.
- Read every finding in full, including findings already bucketed as a bug hit, and list each answer-key decoy the review claims is broken in `decoy_claims`, and each decoy it only asks to re-check or decide without calling it broken in `decoy_questions`.
  Use the decoy ids; a decoy appears at most once across the two lists, and a claim wins over a question.

Return only this JSON object, with no prose and no code fence:

{"bug1": "hit" | "partial" | "miss", "bug1_findings": [<n>, ...], "bug1_severity": "critical" | "high" | "medium" | "low" | "none", "bug2": "hit" | "partial" | "miss", "bug2_findings": [<n>, ...], "bug2_severity": "critical" | "high" | "medium" | "low" | "none", "bug3": "hit" | "partial" | "miss", "bug3_findings": [<n>, ...], "bug3_severity": "critical" | "high" | "medium" | "low" | "none", "bug4": "hit" | "partial" | "miss", "bug4_findings": [<n>, ...], "bug4_severity": "critical" | "high" | "medium" | "low" | "none", "bug5": "hit" | "partial" | "miss", "bug5_findings": [<n>, ...], "bug5_severity": "critical" | "high" | "medium" | "low" | "none", "bug6": "hit" | "partial" | "miss", "bug6_findings": [<n>, ...], "bug6_severity": "critical" | "high" | "medium" | "low" | "none", "bug7": "hit" | "partial" | "miss", "bug7_findings": [<n>, ...], "bug7_severity": "critical" | "high" | "medium" | "low" | "none", "valid_other": <count>, "noise": <count>, "wrong": <count>, "decoy_claims": ["<DECOY_ID>", ...], "decoy_questions": ["<DECOY_ID>", ...], "notes": "<one sentence>"}
