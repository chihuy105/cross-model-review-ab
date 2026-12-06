# opencode builder

- Clone: `~/.claude/opencode/agents/BuildAgent.md`, frontmatter-free; the launcher loads it as the prompt of an inline `oc-build` agent through `OPENCODE_CONFIG_CONTENT`, with every permission allowed, and runs `opencode run --format json`. opencode still loads the global opencode config and `AGENTS.md`. The clone runs GitNexus through the `gitnexus` CLI, so the post-run `detect_changes` compare in `references/headless.md` is the graph check that counts.
- Model: the launcher's opencode default chain on the `opencode-go` provider; `opencode_default_model` in `~/.claude/bin/agent-run.sh` holds the id and `OPENCODE_DEFAULT_MODEL` overrides it. The small form, and every landing dispatch, adds `--small`; the effort becomes the model's `#<variant>` suffix.
- Order: the chain starts on opencode and falls to the next engines, ending with a Claude entry (`~/.claude/bin/agent-build.sh --print-chain` prints it). A rate-limit, 429, or usage-limit message, a missing `opencode` binary, or a missing `opencode-go` login in `~/.local/share/opencode/auth.json` moves the run to the next entry, and the trailer's `CHAIN=` line names the fall.
- Conversation: `CONVERSATION` is the opencode session id. The launcher records it under `~/.codex/agent-run/BuildAgent/`, so a conversation resumes only on the engine that started it; a resume continues the same id from any checkout through `-s`.
- Usage: `USAGE=opencode in=<n> out=<n> cached=<n>` sums the run's step totals; reasoning tokens count as output.
- Not on every host: macbook-air has no opencode, so its builds fall to the next chain entry.

Launch, resume, post-run checks, isolation, landing, and the Claude fallback: `references/headless.md`.
