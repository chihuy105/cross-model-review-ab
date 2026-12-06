# Standing answers

Cross-project preferences the user has already settled.
AutoAgent and PlanAgent read this before Step 2 and never ask a question a line here answers; AutoAgent prints `Standing : <label> -> <choice>` for each line it applies.
Project facts (ports, accounts, ticket keys, deploy targets, doc locations) belong in that repo's `AGENTS.md`, never here; the one exception is which engine builds a repo, which lives in `~/.claude/agent-routes.conf`.
One line per answer: `- <topic> : <answer> - <what it covers>`. Newest at the bottom. Delete a line to make the question come back.
