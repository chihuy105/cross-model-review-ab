# codex builder

- Clone: `~/.claude/codex/agents/BuildAgent.md`, which the launcher passes to `codex exec` as `developer_instructions`. codex runs with `--ignore-user-config` and with the skill catalog, plugins, apps, memories, and web search turned off, so the clone reads a skill only when its own file or the payload names it - name every skill the run needs. codex still loads the repo's `AGENTS.md` (the launcher marks the checkout trusted for the run) and the global `~/.codex/AGENTS.md`.
- Model: the launcher's codex default chain (`~/.claude/bin/agent-build.sh --print-chain` shows it). The small form, and every landing dispatch, adds `--small`, which runs the codex small chain from the same launcher.
- Sandbox: none. The launcher passes `--dangerously-bypass-approvals-and-sandbox`, the same trust agy gets. Its push block, re-injected into codex's shell through `shell_environment_policy.set`, and the post-run checks are the guards; the push block stops an accidental push, not a determined one.
- No MCP servers: the clone runs GitNexus through the `gitnexus` CLI and has no Context7, so the post-run `detect_changes` compare in `references/headless.md` is the graph check that counts.
- Conversation: `CONVERSATION` is the codex thread id. The launcher records each one under `~/.codex/agent-run/BuildAgent/`, so a conversation resumes only under the agent that started it. A resume continues the same id from any checkout. Replace the ledger's builder id with the trailer's `CONVERSATION` after every run, and always resume the latest.

Launch, resume, post-run checks, isolation, landing, and the Claude fallback: `references/headless.md`.
