# Harness setup

This directory holds a scrubbed copy of the `~/.claude/` harness files used in the A/B runs, plus `settings.hooks.json` with the matching Claude Code hooks.

## Install

1. Back up your existing configuration first:

       cp -a ~/.claude ~/.claude.bak.$(date +%Y%m%d-%H%M%S)

2. Copy `harness/claude/*` into `~/.claude/`:

       mkdir -p ~/.claude
       cp -R harness/claude/. ~/.claude/

   Ensure all scripts under `~/.claude/bin/` and `~/.claude/hooks/read-guard.sh` remain executable (`chmod +x ~/.claude/bin/* ~/.claude/hooks/read-guard.sh`).

3. Merge `harness/settings.hooks.json` into `~/.claude/settings.json` (preserving your own `env`, `permissions`, `model`, and existing settings):

       jq -s '.[0] * {hooks: ((.[0].hooks // {}) * .[1].hooks)}' ~/.claude/settings.json harness/settings.hooks.json > /tmp/settings.merged.json && mv /tmp/settings.merged.json ~/.claude/settings.json

   If `~/.claude/settings.json` does not exist yet, copy `harness/settings.hooks.json` to `~/.claude/settings.json`.

4. Symlink the `agy` `BuildAgent` definition into `~/.gemini/config/agents/` (as the author's setup does so `agy --agent BuildAgent` finds it):

       mkdir -p ~/.gemini/config/agents
       ln -sfn ~/.claude/agy/agents/BuildAgent.md ~/.gemini/config/agents/BuildAgent.md

## External CLIs required

- `claude` - Claude Code CLI with access to Opus 5.5 (`--model opus`) for the AutoAgent planner in both arms and the in-family `PlanAgent` reviewer in the `opus` arm.
- `agy` - Antigravity CLI logged in with access to `gemini-4-neon-high` (used as the `neon` arm reviewer and the blind grader) and `gemini-4-hydrogen-high` (used by `agent-run.sh` as the `agy` builder default).
- `codex` - Codex CLI logged in with model `gpt-6.2-sol` listed in `~/.codex/models_cache.json` (used as the `codex` arm reviewer via `config/chains/codex.chain`).
  Set `PREFLIGHT_SKIP_MODELS=1` to skip the model cache check in `bin/preflight.sh`.
- `jq` - required by the kit scripts, `agent-review.sh`, `agent-quota.sh`, `agent-run.sh`, and `read-guard.sh`.
- `node` - Node.js (>= 24 for the `orderdesk` fixture and `bin/scorecard.mjs`, and required by `hooks/gitnexus-gate.cjs`).
- `shellcheck` - required only for running script lint checks.
- `quota-axi` - optional quota-snapshot CLI called by `bin/agent-quota.sh`. If `quota-axi` is not installed, `agent-quota.sh` logs `QUOTA=unavailable` to stderr, treats every entry as eligible, and selects the first entry in the chain.
- `herdr` - optional terminal/pane supervisor, needed only if you use the pane-automation helpers in `tools/full-run/`; any interactive terminal running `claude --agent AutoAgent` in the arm folder works without it.

## Included files

`harness/settings.hooks.json` and 32 files under `harness/claude/`:

- `agents/AutoAgent.md`
- `agents/BuildAgent.md`
- `agents/PlanAgent.md`
- `agy/agents/BuildAgent.md`
- `bin/agent-build.sh`
- `bin/agent-quota.sh`
- `bin/agent-review.sh`
- `bin/agent-route.sh`
- `bin/agent-run.sh`
- `bin/agent-wait.sh`
- `bin/agent-worktree.sh`
- `bin/link-worktree-agent-files.sh`
- `bin/review-chain`
- `hooks/gitnexus-gate.cjs`
- `hooks/read-guard.sh`
- `hooks/lib/shell-commands.awk`
- `skills/buildagent-payload/SKILL.md`
- `skills/buildagent-payload/references/agy.md`
- `skills/buildagent-payload/references/claude.md`
- `skills/buildagent-payload/references/codex.md`
- `skills/buildagent-payload/references/headless.md`
- `skills/buildagent-payload/references/opencode.md`
- `skills/external-agent-review/SKILL.md`
- `skills/external-agent-review/reviewer-brief.md`
- `skills/external-agent-review/verdict.schema.json`
- `skills/external-agent-review/opinion-brief.md`
- `skills/typescript-rules/SKILL.md`
- `skills/test-policy/SKILL.md`
- `docs/decisions.md` (neutral template: header lines only)
- `docs/task-tier.md`
- `agent-routes.conf` (neutral empty template)
- `state/engine` (holds `agy`)

## Skipped references and reasons

- `~/.claude/settings.json` - replaced by `harness/settings.hooks.json` containing only hooks for copied files; personal env vars, permissions, model settings, `rtk` hook, and unrelated hooks were dropped.
- `~/.claude/settings.local.json`, `~/.claude/projects/`, `~/.claude/shell-snapshots/`, `~/.claude/plugins/`, `~/.claude/keybindings.json` - machine-local settings, raw session transcripts, shell snapshots, installed plugins, and keybindings.
- `~/.claude/state/` (except neutral `state/engine`) - runtime state files such as `state/review-chain`; the kit passes per-arm chains via `REVIEW_CHAIN_FILE` (`config/review-chain.neon` and `config/review-chain.opus`).
- `~/.claude/e2e-accounts/` - private test account files and credentials.
- `~/.claude/agent-routes.conf` (original) and `~/.claude/docs/decisions.md` (original) - author-specific repository routes and standing preferences; replaced with neutral templates.
- `~/.claude/CLAUDE.md` - author's global instructions file, not referenced by the kit scripts.
- `~/.claude/agents/E2EAgent.md`, `E2EMobileAgent.md`, `CaptureReviewAgent.md`, `ArchitectAgent.md`, `ExploreAgent.md`, `FigmaReadAgent.md`, `ThirdMate.md`, `VideoAgent.md` - UI/E2E, Figma, architect, and orchestration agents not invoked in the backend A/B runs.
- `~/.claude/agy/agents/E2EAgent.md`, `E2EMobileAgent.md`, `~/.claude/codex/agents/*`, `~/.claude/opencode/agents/*` - E2E agents and optional codex/opencode builder definitions not used by the `agy` and `claude` A/B arms.
- `~/.claude/skills/jira/`, `browser-driver/`, `e2e-dispatch/`, `e2e-accounts/`, `figma-bridge/`, `ux-review/`, `workspace-driver/`, `brainstorming/`, `flutter-rules/`, `flutter-unit-test/`, `systematic-debugging/`, `agent-config-layout/` - skills only reachable through UI, E2E, Figma, Jira, Teams, ClickUp, mobile, Flutter, or brainstorming paths.
- `~/.claude/hooks/agent-guard.sh`, `calm-context.sh`, `figma-readonly.sh`, `gitnexus/gitnexus-hook.cjs`, `gitnexus-repo-param.cjs`, `herdr-agent-state.sh`, `session-title.sh`, `wip-snapshot.sh` - hooks not named by `AutoAgent.md` or `BuildAgent.md` and outside the A/B run closure.
- `~/.claude/bin/agent-push.sh`, `gitnexus-refresh.sh`, `herdr-open-selection.sh`, `herdr-quota.sh`, `install-launchers.sh`, `load-secrets.sh`, `plan-agent-stats`, `sync-skills.sh`, `browser-record*`, `calm`, `engine`, `*.test.sh` - unrelated helper utilities, secret loaders, and unit tests for `~/.claude/bin/`.
