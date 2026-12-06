#!/usr/bin/env node
// PreToolUse gate: deny the two calls whose GitNexus prerequisite keeps being
// skipped in prose - a BuildAgent dispatch in an indexed repo without an impact
// analysis, and a BuildAgent commit in an indexed repo without detect_changes().
// Measured over one week: 4 of 12 supervisor sessions dispatched BuildAgent with zero graph
// calls, and 53 BuildAgent dispatches produced 3 detect_changes calls, none of
// them from BuildAgent. Prose rules were already in place for both. Hooks execute.
//
// State is a marker file per session/agent under <tmpdir>/gitnexus-gate:
//   impact-<session_id>  touched when impact()/api_impact() is attempted
//   detect-<agent_id>    touched when detect_changes() is attempted, consumed by
//                        the next `git commit` so each commit needs a fresh run
//   denies-<agent_id>    consecutive commit denies; the 3rd lets the commit through
//                        (the MCP server is presumably unreachable) and resets
// Attempts count, not successes: "symbol not found" is a legitimate answer.
// Every gated decision is appended to <tmpdir>/gitnexus-gate/decisions.log.
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const DIR = process.env.GITNEXUS_GATE_DIR || path.join(os.tmpdir(), 'gitnexus-gate');
const marker = (k) => path.join(DIR, k);
const touch = (k, body = '') => { fs.mkdirSync(DIR, { recursive: true }); fs.writeFileSync(marker(k), body); };
const has = (k) => fs.existsSync(marker(k));
const count = (k) => { try { return parseInt(fs.readFileSync(marker(k), 'utf8'), 10) || 0; } catch { return 0; } };
const clear = (k) => { try { fs.unlinkSync(marker(k)); } catch { /* already gone */ } };

function log(input, tool, decision) {
  try {
    fs.mkdirSync(DIR, { recursive: true });
    fs.appendFileSync(path.join(DIR, 'decisions.log'),
      `${new Date().toISOString()}\t${input.agent_type || '-'}\t${tool}\t${decision}\t${input.cwd || '-'}\n`);
  } catch { /* audit only */ }
}

function deny(input, tool, reason) {
  log(input, tool, 'deny');
  process.stdout.write(JSON.stringify({
    hookSpecificOutput: {
      hookEventName: 'PreToolUse',
      permissionDecision: 'deny',
      permissionDecisionReason: `[gitnexus-gate] ${reason}`,
    },
  }));
}

function indexedRoot(dir) {
  let d = dir;
  for (;;) {
    // A real index carries meta.json (gitnexus.json since GitNexus 1.6.9, dual-written
    // for older indexes). ~/.gitnexus is the registry (registry.json only)
    // and sits above every project on this machine, so a bare-directory check would
    // treat the whole home tree as indexed - measured: commits denied in a fresh git init.
    if (fs.existsSync(path.join(d, '.gitnexus', 'meta.json')) ||
        fs.existsSync(path.join(d, '.gitnexus', 'gitnexus.json'))) return d;
    const up = path.dirname(d);
    if (up === d) return null;
    d = up;
  }
}

const PARSER = path.join(__dirname, 'lib', 'shell-commands.awk');

function parse(cmd) {
  try {
    return execFileSync('awk', ['-f', PARSER], { input: cmd, encoding: 'utf8', timeout: 5000, stdio: ['pipe', 'pipe', 'ignore'] })
      .split('\n').filter(Boolean).map((line) => {
        const [kind, head, ...words] = line.split('\t');
        return { kind, head, words };
      });
  } catch { return []; }
}

function expand(p) {
  return p.replace(/^(?:~|\$HOME|\$\{HOME\})(?=\/|$)/, os.homedir());
}

function dirBefore(commands, upto, cwd) {
  let dir = cwd;
  for (const c of commands.slice(0, upto)) {
    if (c.head === 'cd' && c.words[1]) dir = path.resolve(dir, expand(c.words[1]));
  }
  return dir;
}

function commitDir(words, dir) {
  for (let k = 1; k < words.length; k++) {
    const w = words[k];
    if (w === '-C') { dir = path.resolve(dir, expand(words[++k] || '')); continue; }
    if (['-c', '--git-dir', '--work-tree', '--namespace', '--config-env'].includes(w)) { k++; continue; }
    if (w.startsWith('-')) continue;
    return w === 'commit' ? dir : null;
  }
  return null;
}

// A commit whose whole diff is documentation has no symbols for detect_changes() to
// report on, so gating it buys nothing. Both diffs are consulted because agents chain
// `git add X && git commit`, and the hook runs before the add: the staged side is then
// empty and the change shows only as unstaged. Anything unrecognised, an empty union,
// or a git error gates - the skip has to prove itself, never the other way round.
const DOCS_PATH = /(?:\.(?:md|txt|rst)$)|(?:(?:^|\/)LICENSE[^/]*$)|(?:(?:^|\/)\.git(?:ignore|attributes)$)/i;

function docsOnly(dir) {
  let paths;
  try {
    const git = (...args) => execFileSync('git', ['-C', dir, ...args],
      { encoding: 'utf8', timeout: 5000, stdio: ['ignore', 'pipe', 'ignore'] });
    paths = (git('diff', '--cached', '--name-only') + git('diff', '--name-only'))
      .split('\n').map((s) => s.trim()).filter(Boolean);
  } catch { return false; }
  return paths.length > 0 && paths.every((p) => DOCS_PATH.test(p));
}

let raw = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (d) => { raw += d; });
process.stdin.on('end', () => {
  let input;
  try { input = JSON.parse(raw); } catch { return; }
  const tool = input.tool_name || '';
  const ti = input.tool_input || {};
  const cwd = input.cwd || process.cwd();

  const gn = tool.match(/^mcp__gitnexus__(\w+)$/);
  if (gn) {
    if (gn[1] === 'impact' || gn[1] === 'api_impact') touch(`impact-${input.session_id}`);
    if (gn[1] === 'detect_changes') touch(`detect-${input.agent_id || input.session_id}`);
    return;
  }

  function checkDispatch(input, tool, text, dir) {
    // No index, no graph to consult: demanding an impact analysis here is pure noise.
    // Same availability signal the commit gate below already trusts.
    if (!indexedRoot(dir)) return log(input, tool, 'skip-unindexed');
    const m = text.match(/^Impact analysis:\s*(.+)$/m);
    if (!m) {
      return deny(input, tool, 'a BuildAgent dispatch needs one bare line `Impact analysis: ...` in its prompt - the impact() blast radius (symbols touched, upstream callers, risk), or `UNAVAILABLE (GitNexus MCP down), blast radius established by grep instead`, or `N/A - no indexed symbol touched`. Add it at column 0 and re-dispatch.');
    }
    if (!/UNAVAILABLE|N\/A/i.test(m[1]) && !has(`impact-${input.session_id}`)) {
      return deny(input, tool, 'the prompt states an impact analysis but no mcp__gitnexus__impact call ran in this session. Run impact() on the symbols the plan touches (the repo param is filled by hook), or mark the line UNAVAILABLE / N/A honestly, then re-dispatch.');
    }
    if (!/^#+[ \t]*Scope\b[^\n]*\n+[ \t]*\S/mi.test(text)) {
      return deny(input, tool, 'a BuildAgent dispatch needs a `# Scope` section with content under it - files in scope, files out of scope, near-miss files not to touch. Compose the payload with the `buildagent-payload` skill instead of freehand, then re-dispatch.');
    }
    return log(input, tool, 'allow');
  }

  if (tool === 'Agent' && ti.subagent_type === 'BuildAgent') {
    return checkDispatch(input, 'Agent', String(ti.prompt || ''), cwd);
  }

  if (tool === 'Bash' && input.agent_type !== 'BuildAgent') {
    const cmd = String(ti.command || '');
    if (!/agent-(?:build|run)\.sh/.test(cmd)) return;
    const commands = parse(cmd);
    const at = commands.findIndex((c) => c.kind === 'build');
    if (at >= 0) return checkDispatch(input, 'Bash', cmd, dirBefore(commands, at, cwd));
    return;
  }

  if (tool === 'Bash' && input.agent_type === 'BuildAgent') {
    const cmd = String(ti.command || '');
    if (!/\bcommit\b/.test(cmd)) return;
    const commands = parse(cmd);
    let dir = null;
    for (let k = 0; k < commands.length && !dir; k++) {
      if (commands[k].head === 'git') dir = commitDir(commands[k].words, dirBefore(commands, k, cwd));
    }
    if (!dir || !indexedRoot(dir)) return;
    if (docsOnly(dir)) return log(input, 'Bash', 'skip-docs');

    const agent = input.agent_id || input.session_id;
    const key = `detect-${agent}`;
    const denies = `denies-${agent}`;
    if (has(key)) { clear(key); clear(denies); return log(input, 'Bash', 'allow'); }

    // The marker is writable only by an actual detect_changes() call, so a disconnected
    // MCP server made this deny unsatisfiable and it repeated forever (observed
    // 2026-08-19). Bounded: the 3rd consecutive deny lets the commit through under its
    // own decision string, then resets so the next commit is gated normally again. A
    // healthy flow is one deny followed by one allow and never reaches 2.
    const n = count(denies) + 1;
    if (n >= 3) { clear(denies); return log(input, 'Bash', 'allow-presumed-mcp-down'); }
    touch(denies, String(n));
    return deny(input, 'Bash', 'this repo is GitNexus-indexed and its rules require detect_changes() before every commit. This deny blocks the ENTIRE command, so if you chained staging with the commit, run `git add <paths>` as its own separate command first - it was not executed. Then load the tool with ToolSearch `select:mcp__gitnexus__detect_changes`, run it (the repo param is filled by hook), read the result and put any regression under Deviations, then retry `git commit` alone. If the GitNexus MCP server is unreachable and the tool cannot run at all, do not keep retrying this commit - report that honestly to your supervisor and stop.');
  }
});
