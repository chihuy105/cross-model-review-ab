# agy builder

- Clone: `~/.claude/agy/agents/BuildAgent.md`, symlinked into `~/.gemini/config/agents/`; GitNexus and Context7 are MCP servers there.
- Model: the launcher's agy default chain (`~/.claude/bin/agent-build.sh --print-chain` shows it). The small form, and every landing dispatch, adds `--small`; `--print-chain --small` shows what that runs.
- Conversation: a resume continues the same conversation, so `CONVERSATION` stays the same across runs.

Launch, resume, post-run checks, isolation, landing, and the Claude fallback: `references/headless.md`.
