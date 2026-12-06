#!/usr/bin/env bash
set -uo pipefail

usage() { echo "usage: agent-run.sh --agent <BuildAgent|E2EAgent|E2EMobileAgent> [--resume <conversation-id>] [--model <model-id>[:<effort>] | --chain <harness>:<model>:<effort>[,<entry>...] | --small] [--print-chain] [--land] [--require-lock] [--account <id> --data <area>] < prompt (--small: BuildAgent only, the routed engine's small chain; --print-chain: print ROUTE= and CHAIN= or MODEL= for this checkout and exit without reading a prompt; env: AGENT_RUN_WAIT seconds to wait, default and maximum 540, or up to 3000 when BASH_MAX_TIMEOUT_MS raises the Bash ceiling - see agent-wait.sh; AGENT_RUN_JOBS_DIR, default /tmp; AGENT_RUN_STALL seconds between engine progress checks, default 600)" >&2; exit 2; }

bin=${AGENT_RUN_BIN:-$(cd "$(dirname "$0")" && pwd -P)}
opencode_provider=opencode-go
opencode_default_model=${OPENCODE_DEFAULT_MODEL:-deepseek-v4.1-flash}
agy_default_build_model=gemini-4-hydrogen-high
agy_default_e2e_model=gemini-4-hydrogen-low

default_chain() {
  case "$1/$agent" in
    codex/BuildAgent) echo "codex:gpt-6-luna:high,claude:sonnet:high" ;;
    codex/*) echo "codex:gpt-6-luna:low,claude:haiku:low" ;;
    agy/BuildAgent) echo "agy:$agy_default_build_model:high,opencode:$opencode_default_model:high,claude:sonnet:high" ;;
    opencode/BuildAgent) echo "opencode:$opencode_default_model:high,agy:$agy_default_build_model:high,claude:sonnet:high" ;;
    agy/*) echo "agy:$agy_default_e2e_model:low,opencode:$opencode_default_model:medium,claude:haiku:low" ;;
  esac
}
small_chain() {
  case "$1" in
    codex) echo "codex:gpt-6-luna:medium,claude:sonnet:high" ;;
    agy) echo "agy:$agy_default_build_model:high,opencode:$opencode_default_model:high,claude:sonnet:high" ;;
    opencode) echo "opencode:$opencode_default_model:medium,agy:$agy_default_build_model:high,claude:sonnet:high" ;;
  esac
}

print_chain=""
for a in "$@"; do [ "$a" = --print-chain ] && print_chain=1; done
if [ -z "${AGENT_RUN_JOB:-}" ] && [ -z "$print_chain" ]; then
  job=$(mktemp -d "${AGENT_RUN_JOBS_DIR:-/tmp}/agent-job.XXXXXX") || exit 1
  chmod 700 "$job"
  cat > "$job/prompt"
  # Name the job before detaching, so a wait that times out before the worker starts still names its agent.
  prev=""; for a in "$@"; do [ "$prev" = --agent ] && printf '%s\n' "$a" > "$job/agent"; prev=$a; done
  cp "$bin/agent-run.sh" "$job/agent-run.sh" && chmod 700 "$job/agent-run.sh" || exit 1
  AGENT_RUN_JOB="$job" AGENT_RUN_BIN="$bin" nohup /usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "agent-run: exec failed: $!\n"' \
    /bin/sh -c 'echo $$ > "$AGENT_RUN_JOB/pid"; "$0" "$@" < "$AGENT_RUN_JOB/prompt" > "$AGENT_RUN_JOB/output" 2>&1; echo $? > "$AGENT_RUN_JOB/exit.tmp"; mv "$AGENT_RUN_JOB/exit.tmp" "$AGENT_RUN_JOB/exit"' \
    "$job/agent-run.sh" "$@" < /dev/null > /dev/null 2>&1 &
  exec "$bin/agent-wait.sh" "$job"
fi
job="${AGENT_RUN_JOB:-}"
unset AGENT_RUN_JOB
unset AGENT_RUN_BIN

agent=""
resume=""
model=""
chain=""
small=""
land=""
require=""
account=""
data=""
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) agent="${2:?}"; shift 2 ;;
    --resume) resume="${2:?}"; shift 2 ;;
    --model) model="${2:?}"; shift 2 ;;
    --chain) chain="${2:?}"; shift 2 ;;
    --small) small=1; shift ;;
    --print-chain) print_chain=1; shift ;;
    --land) land=1; shift ;;
    --require-lock) require=1; shift ;;
    --account) account="${2:?}"; shift 2 ;;
    --data) data="${2:?}"; shift 2 ;;
    *) usage ;;
  esac
done

case "$agent" in
  BuildAgent) role=build; marker='^STATUS:' ;;
  E2EAgent|E2EMobileAgent) role=e2e; marker='^Result:'; export E2E_DEVICE_LOCK_OWNER=$$ ;;
  *) usage ;;
esac
[ -n "$land" ] && [ "$agent" != BuildAgent ] && usage
[ -n "$chain" ] && [ -n "$model" ] && usage
[ -n "$small" ] && { [ "$agent" != BuildAgent ] || [ -n "$chain" ] || [ -n "$model" ]; } && usage
[ -n "$print_chain" ] && [ -n "$resume" ] && usage
stall_secs=${AGENT_RUN_STALL:-600}
[[ $stall_secs =~ ^[0-9]+$ ]] && [ "$((10#$stall_secs))" -ge 1 ] || usage
stall_secs=$((10#$stall_secs))
if [ -n "$chain" ]; then
  "$bin/agent-quota.sh" pick --snapshot /dev/null "$chain" > /dev/null 2>&1
  [ $? -eq 2 ] && usage
fi
if [ -n "$account$data" ]; then
  [ "$role" = e2e ] && [[ $account =~ ^[A-Za-z0-9._-]+$ ]] && [[ $data =~ ^[A-Za-z0-9._-]+$ ]] || usage
fi

route=""
engine=""
resolve_chain() {
  [ -n "$chain" ] && return 0
  route=$("$bin/agent-route.sh" "$role" 2>&1) || return 1
  engine=$route
  if [ -n "$small" ]; then chain=$(small_chain "$engine")
  elif [ -z "$model" ]; then chain=$(default_chain "$engine")
  fi
  return 0
}
if [ -n "$print_chain" ]; then
  resolve_chain || { echo "RUN_ERROR: $route"; exit 11; }
  printf 'ROUTE=%s\n' "$route"
  case "$engine" in
    claude*) ;;
    *) if [ -n "$chain" ]; then printf 'CHAIN=%s\n' "$chain"; elif [ -n "$model" ]; then printf 'MODEL=%s:%s\n' "$engine" "$model"; fi ;;
  esac
  exit 0
fi

prompt=$(cat)
[[ $prompt =~ [^[:space:]] ]] || usage

aw="$bin/agent-worktree.sh"

attempts=0
tried=""
fallen=""
chain_line=""
next=""

early() { echo "RUN_ERROR: $1"; printf 'BASE=\nRUN_DIR=\nCONVERSATION=%s\nWORKTREE=\nBRANCH=\n' "$resume"; [ -n "$chain" ] && printf 'CHAIN=\n'; [ "$2" = 12 ] && printf 'NEXT=claude:%s\n' "$next"; [ "$agent" = BuildAgent ] && printf 'ANCESTOR=unknown\nCHANGED=\n'; [ "$role" = e2e ] && printf 'SHARED=\n'; printf 'EXIT=%s\n' "$2"; exit "$2"; }
chain_stop() { if [ "$attempts" -eq 0 ]; then early "$1" "$2"; else fail "$1" "$2"; fi; }

choose_entry() {
  local picked="" owner=""
  if [ -n "$resume" ]; then
    owner=$(printf '%s\n' "$chain" | tr ',' '\n' | awk -F: -v h="$mark_engine" '$1 == h { print; exit }')
    [ -n "$owner" ] || chain_stop "the chain has no entry for the conversation's engine $mark_engine" 4
    picked=$(printf '%s' "$owner" | tr ':' ' ')
  else
    picked=$("$bin/agent-quota.sh" pick ${tried:+--skip "$tried"} "$chain")
  fi
  case "$picked" in
    ""|none) chain_stop "chain exhausted after ${tried:-none}" 13 ;;
  esac
  read -r pick_harness pick_model pick_effort <<< "$picked"
  if [ "$pick_harness" = claude ]; then
    next="$pick_model:$pick_effort"
    chain_line="claude $next${fallen:+ after $fallen}"
    chain_stop "chain reached claude $pick_model:$pick_effort; dispatch the Claude subagent" 12
  fi
  engine="$pick_harness"
  model="$pick_model:$pick_effort"
}

marks="${CODEX_HOME:-$HOME/.codex}/agent-run/$agent"
mark_engine=""
if [ -n "$resume" ] && [ -f "$marks/$resume" ]; then
  case "$(cat "$marks/$resume")" in
    agy) mark_engine=agy ;;
    opencode) mark_engine=opencode ;;
    *) mark_engine=codex ;;
  esac
fi

resolve_chain || early "$route" 11

if [ -n "$chain" ]; then
  [ -z "$resume" ] || [ -n "$mark_engine" ] || early "no recorded session $resume; dispatch the prompt afresh" 4
  choose_entry
else
  case "$engine/$agent" in
    codex/BuildAgent) model="${model:-gpt-6-luna:high}" ;;
    codex/*) model="${model:-gpt-6-luna:low}" ;;
    opencode/BuildAgent) model="${model:-$opencode_default_model:high}" ;;
    agy/BuildAgent) model="${model:-$agy_default_build_model}" ;;
    agy/*) model="${model:-$agy_default_e2e_model}" ;;
    *) early "routed to $engine" 5 ;;
  esac
  if [ "$engine" = agy ] && [ "$model" != "${model%%:*}" ]; then
    "$bin/agent-quota.sh" agy-model-check "${model%%:*}" "${model#*:}" || usage
  fi
  if [ "$engine" = codex ] && [ -n "$resume" ] && [ "$mark_engine" != codex ]; then
    early "no codex session $resume" 4
  fi
  if [ "$engine" = opencode ] && [ -n "$resume" ] && [ "$mark_engine" != opencode ]; then
    early "no opencode session $resume" 4
  fi
fi

wt=""
locked=""
if [ -n "$resume" ] && [ -z "$land" ]; then
  wt=$("$aw" conv "$resume" 2>/dev/null)
fi
if [ -n "$wt" ]; then
  cd "$wt" || early "cannot enter worktree $wt" 8
elif "$aw" lock "$agent" $$ "$account" "$data" ${require:+--exclusive}; then
  locked=1
elif [ -n "$land" ]; then
  :
elif [ -n "$require" ] || [ "$role" = e2e ]; then
  early "checkout busy ($("$aw" busy))" 7
else
  wt=$("$aw" create) || early "worktree create failed" 8
  cd "$wt" || early "cannot enter worktree $wt" 8
fi
[ -n "$locked" ] && trap '"$aw" unlock $$' EXIT
shared_start=""
[ "$role" = e2e ] && shared_start=$("$aw" shared $$ 2>/dev/null)
shared_line() {
  [ "$role" = e2e ] || return 0
  printf 'SHARED=%s\n' "$(printf '%s\n' "$shared_start" "$("$aw" shared $$ 2>/dev/null)" | tr ';' '\n' | sed 's/^ *//; s/ *$//' | awk 'NF && !seen[$1]++' | paste -sd '|' - | sed 's/|/ ; /g')"
}
branch=""
[ -n "$wt" ] && branch=$(git symbolic-ref --short -q HEAD)
if [ "$agent" = BuildAgent ] && { [ -n "$wt" ] || [ -n "$resume" ]; }; then
  prompt="Your working directory for this run is $(pwd -P). Read, edit, build, and commit only under it; a path elsewhere mentioned earlier in this conversation belongs to another checkout.

$prompt"
fi

run=$(mktemp -d "${AGENT_RUN_JOBS_DIR:-/tmp}/agy-run.XXXXXX")
chmod 700 "$run"
snapshot() { git rev-parse HEAD 2>/dev/null; git status --porcelain 2>/dev/null; git diff HEAD --binary 2>/dev/null | shasum; }
git rev-parse HEAD > "$run/base" 2>/dev/null || : > "$run/base"
git status --porcelain > "$run/status-before" 2>/dev/null || : > "$run/status-before"
snapshot > "$run/tree-before"
dirty() { git status --porcelain -uall 2>/dev/null | cut -c4- | sed 's/.* -> //'; }
fingerprint() { while IFS= read -r p; do printf '%s\t%s\n' "$(git hash-object --no-filters -- "$p" 2>/dev/null || echo gone)" "$p"; done; }
dirty | LC_ALL=C sort -u > "$run/dirty-paths"
fingerprint < "$run/dirty-paths" | LC_ALL=C sort > "$run/dirty-before"
changed_paths() {
  { cat "$run/dirty-paths"; dirty; } | LC_ALL=C sort -u | fingerprint | LC_ALL=C sort | LC_ALL=C comm -13 "$run/dirty-before" - | cut -f2 | LC_ALL=C sort -u
}

blocked=(https:// http:// ssh:// git@ file:// / .)
export GIT_CONFIG_COUNT=${#blocked[@]}
for i in "${!blocked[@]}"; do
  export "GIT_CONFIG_KEY_$i=url.agy-push-blocked://.pushInsteadOf"
  export "GIT_CONFIG_VALUE_$i=${blocked[$i]}"
done

agy_args() {
  args=(--agent "$agent" --model "${model%%:*}" --dangerously-skip-permissions --output-format json --log-file "$run/agy.log")
  [ -n "$1" ] && args+=(--conversation "$1")
  return 0
}

case "$agent" in
  BuildAgent) oc_agent=oc-build ;;
  E2EAgent) oc_agent=oc-e2e ;;
  *) oc_agent=oc-e2e-mobile ;;
esac

opencode_args() {
  local m="$opencode_provider/${model%%:*}"
  [ "$model" != "${model%%:*}" ] && m+="#${model#*:}"
  args=(run --agent "$oc_agent" -m "$m" --format json)
  [ -n "$1" ] && args+=(-s "$1")
  args+=(--)
  return 0
}

opencode_config() {
  jq -cn --arg prompt "{file:$(cd "$bin/.." && pwd -P)/opencode/agents/$agent.md}" --arg name "$oc_agent" --arg desc "$agent" \
    '{agent: {($name): {mode: "primary", description: $desc, prompt: $prompt, permission: {"*": "allow", external_directory: {"*": "allow"}}}}}'
}

prepare_args() {
  if [ "$engine" = opencode ]; then
    opencode_args "$resume"
  elif [ "$engine" = codex ]; then
    envset="GIT_CONFIG_COUNT=\"${#blocked[@]}\""
    for i in "${!blocked[@]}"; do
      envset+=",GIT_CONFIG_KEY_$i=\"url.agy-push-blocked://.pushInsteadOf\",GIT_CONFIG_VALUE_$i=\"${blocked[$i]}\""
    done
    root=$(git rev-parse --show-toplevel 2>/dev/null || pwd -P)
    cfg=(--json --skip-git-repo-check --ignore-user-config --ignore-rules
      -m "${model%%:*}"
      -c "developer_instructions=$(cat "$bin/../codex/agents/$agent.md")"
      -c "projects={\"$root\"={trust_level=\"trusted\"}}"
      -c "shell_environment_policy.set={$envset}"
      -c 'web_search="disabled"'
      -c skills.include_instructions=false
      -c skills.bundled.enabled=false
      --disable apps --disable plugins --disable remote_plugin --disable memories --disable multi_agent
      --disable goals --disable image_generation --disable browser_use --disable computer_use
      --disable tool_suggest --disable skill_search)
    [ "$model" != "${model%%:*}" ] && cfg+=(-c "model_reasoning_effort=\"${model#*:}\"")
    [ "$agent" != BuildAgent ] && cfg+=(--disable view_image)
    [ "$agent" = E2EMobileAgent ] && cfg+=(-c "mcp_servers.figma-bridge={command=\"node\",args=[\"$HOME/.local/share/opencode/figma-mcp-bridge/server/dist/index.js\"],enabled_tools=[\"list_files\",\"get_document\",\"get_selection\",\"get_layout_tree\",\"get_node\",\"get_styles\",\"get_metadata\",\"get_design_context\",\"get_variable_defs\",\"get_motion_styles\",\"get_node_motion\",\"save_screenshots\"]}")
    if [ -n "$resume" ]; then
      args=(resume --all "${cfg[@]}" --dangerously-bypass-approvals-and-sandbox -o "$run/result.txt" "$resume" -)
    else
      args=("${cfg[@]}" --dangerously-bypass-approvals-and-sandbox -C "$(pwd -P)" -o "$run/result.txt" -)
    fi
  else
    agy_args "$resume"
  fi
}

u_in=0; u_out=0; u_cached=0
usage_add() {
  local i=0 o=0 c=0
  if [ "$engine" = opencode ]; then
    read -r i c o <<<"$(jq -r '[inputs | select(.type == "step_finish") | .part.tokens // {}] | [ (map(.input // 0) | add // 0), (map(.cache.read // 0) | add // 0), (map((.output // 0) + (.reasoning // 0)) | add // 0) ] | @tsv' -n "$1" 2>/dev/null | tr '\t' ' ')"
  elif [ "$engine" = codex ]; then
    read -r i c o <<<"$(jq -r '[inputs | select(.type == "turn.completed") | .usage // {}] | [ (map((.input_tokens // 0) - (.cached_input_tokens // 0)) | add // 0), (map(.cached_input_tokens // 0) | add // 0), (map(.output_tokens // 0) | add // 0) ] | @tsv' -n "$1" 2>/dev/null | tr '\t' ' ')"
  else
    local id pi=0 pc=0 po=0
    read -r i c o id <<<"$(jq -r '[ (.usage.input_tokens // 0), (.usage.cache_read_tokens // 0), (.usage.output_tokens // 0), (if .usage then .conversation_id // "" else "" end) ] | @tsv' "$1" 2>/dev/null | tr '\t' ' ')"
    # agy reports the conversation's running total, so a resume or repair turn counts only what it added
    if [[ ${id:-} =~ ^[A-Za-z0-9-]+$ ]]; then
      [[ " ${args[*]} " == *" --conversation "* ]] && [ -f "$marks/$id.usage" ] && read -r pi pc po < "$marks/$id.usage"
      mkdir -p "$marks" && printf '%s %s %s\n' "${i:-0}" "${c:-0}" "${o:-0}" > "$marks/$id.usage"
      if [ "${i:-0}" -ge "${pi:-0}" ] && [ "${c:-0}" -ge "${pc:-0}" ] && [ "${o:-0}" -ge "${po:-0}" ]; then
        i=$((i - pi)); c=$((c - pc)); o=$((o - po))
      fi
    fi
  fi
  u_in=$((u_in + ${i:-0})); u_cached=$((u_cached + ${c:-0})); u_out=$((u_out + ${o:-0}))
}

stall_span() { if [ "$stall_secs" -ge 60 ]; then printf '%s min' $((stall_secs / 60)); else printf '%s s' "$stall_secs"; fi; }
progress() {
  local n
  if [ "$engine" = agy ]; then
    n=$(grep -c streamGenerateContent "$run/agy.log" 2>/dev/null)
  else
    n=$(wc -c 2>/dev/null < "$run/$1.jsonl" | tr -d ' ')
  fi
  printf '%s' "${n:-0}"
}
descendants() {
  local p
  for p in $(pgrep -P "$1" 2>/dev/null); do
    printf '%s\n' "$p"
    descendants "$p"
  done
}
stop_engine() {
  local epid=$1 turn=$2 grace=$(( stall_secs < 30 ? stall_secs : 30 )) waited=0 p
  descendants "$epid" > "$run/$turn.children"
  : > "$run/$turn.stalled"
  kill -TERM "$epid" 2>/dev/null
  while kill -0 "$epid" 2>/dev/null && [ "$waited" -lt "$grace" ]; do sleep 1; waited=$((waited + 1)); done
  kill -0 "$epid" 2>/dev/null && kill -KILL "$epid" 2>/dev/null
  for p in $(cat "$run/$turn.children"); do kill -TERM "$p" 2>/dev/null; done
  sleep 1
  for p in $(cat "$run/$turn.children"); do kill -KILL "$p" 2>/dev/null; done
  return 0
}
watchdog() {
  local epid=$1 turn=$2 last now waited=0
  last=$(progress "$turn")
  while kill -0 "$epid" 2>/dev/null; do
    sleep 2
    waited=$((waited + 2))
    [ "$waited" -ge "$stall_secs" ] || continue
    waited=0
    now=$(progress "$turn")
    if [ "$now" = "$last" ] && kill -0 "$epid" 2>/dev/null; then
      stop_engine "$epid" "$turn"
      return 0
    fi
    last=$now
  done
  return 0
}
watch_engine() {
  local epid=$1 wpid
  watchdog "$epid" "$2" &
  wpid=$!
  wait "$epid"
  code=$?
  wait "$wpid"
}
ask() {
  rm -f "$run/$2.stalled" "$run/$2.children"
  if [ "$engine" = opencode ]; then
    OPENCODE_CONFIG_CONTENT=$(opencode_config) opencode "${args[@]}" "$1" < /dev/null > "$run/$2.jsonl" 2>> "$run/stderr.log" &
    watch_engine $! "$2"
    usage_add "$run/$2.jsonl"
    report=$(jq -rs 'map(select(.type == "text")) | (last.part.messageID // "") as $m | map(select(.part.messageID == $m) | .part.text) | join("")' "$run/$2.jsonl" 2>/dev/null)
    [ -n "$conv" ] || conv=$(jq -r 'select(.sessionID) | .sessionID' "$run/$2.jsonl" 2>/dev/null | head -1)
  elif [ "$engine" = codex ]; then
    printf '%s' "$1" | codex exec "${args[@]}" > "$run/$2.jsonl" 2>> "$run/stderr.log" &
    watch_engine $! "$2"
    usage_add "$run/$2.jsonl"
    report=$(cat "$run/$2.txt" 2>/dev/null)
    [ -n "$conv" ] || conv=$(jq -r 'select(.type == "thread.started") | .thread_id // empty' "$run/$2.jsonl" 2>/dev/null | head -1)
  else
    agy "${args[@]}" -p "$1" > "$run/$2.json" 2>> "$run/stderr.log" &
    watch_engine $! "$2"
    usage_add "$run/$2.json"
    report=$(jq -r '.response' "$run/$2.json" 2>/dev/null)
    conv=$(jq -r '.conversation_id // empty' "$run/$2.json" 2>/dev/null)
    [ -n "$conv" ] || conv="$resume"
  fi
}
marked() {
  n=$(printf '%s\n' "$report" | grep -c "$marker")
  if [ "$agent" = BuildAgent ]; then [ "$n" -eq 1 ]; else [ "$n" -ge 1 ]; fi
}
checks() {
  [ "$agent" = BuildAgent ] || return 0
  local base anc=unknown changed=""
  base=$(cat "$run/base" 2>/dev/null)
  if [ -n "$base" ]; then
    if git merge-base --is-ancestor "$base" HEAD 2>/dev/null; then anc=yes; else anc=no; fi
  fi
  changed=$(changed_paths | tr '\n' ' ' | sed 's/ $//')
  printf 'ANCESTOR=%s\nCHANGED=%s\n' "$anc" "$changed"
}
own_writes() {
  local root p base out=""
  root=$(git rev-parse --show-toplevel 2>/dev/null || pwd -P)
  jq -r 'select(.type == "item.completed") | .item | select(.type == "file_change") | .changes[]?.path // empty' "$run"/*.jsonl 2>/dev/null | sed "s#^$root/##" > "$run/wrote"
  jq -r 'select(.type == "item.completed") | .item | select(.type == "command_execution") | .command // empty' "$run"/*.jsonl 2>/dev/null > "$run/commands"
  for p in $1; do
    if grep -qxF -- "$p" "$run/wrote"; then out="$out $p"; continue; fi
    base=$(basename "$p")
    if grep -F -- "$base" "$run/commands" | grep -qE '(>|\btee\b|\bsed -i\b|\bmv\b|\bcp\b|\brm\b|\btouch\b|\bgit +(checkout|restore|stash|clean|apply)\b)'; then out="$out $p"; fi
  done
  printf '%s' "${out# }"
}
usage_line() { printf 'USAGE=%s in=%s out=%s cached=%s\n' "$engine" "$u_in" "$u_out" "$u_cached"; }
fail() { [ -n "$report" ] && printf '%s\n' "$report"; [ -n "${idle:-}" ] && printf '%s\n' "$idle"; [ -n "${stall_note:-}" ] && printf '%s\n' "$stall_note"; echo "RUN_ERROR: $1"; printf 'BASE=%s\nRUN_DIR=%s\nCONVERSATION=%s\nWORKTREE=%s\nBRANCH=%s\n' "$(cat "$run/base")" "$run" "$conv" "$wt" "$branch"; chain_trailer; checks; shared_line; usage_line
printf 'EXIT=%s\n' "$2"; exit "$2"; }
chain_trailer() {
  [ -n "$chain" ] && printf 'CHAIN=%s\n' "$chain_line"
  [ -n "$next" ] && printf 'NEXT=claude:%s\n' "$next"
  return 0
}
quota_failed() {
  "$bin/agent-quota.sh" quota-error "$run/stderr.log" "$run/result.jsonl" "$run/result.json" "$run/result.txt" || return 1
  [ "$code" -ne 0 ] || ! marked
}
unavailable_failed() {
  [ "$code" -ne 0 ] || return 1
  [ "$(snapshot)" = "$attempt_tree" ] || return 1
  "$bin/agent-quota.sh" unavailable-error "$run/stderr.log" "$run/result.jsonl" "$run/result.json"
}
park_attempt() {
  local ext
  for ext in jsonl json txt; do
    [ -f "$run/result.$ext" ] && mv "$run/result.$ext" "$run/attempt-$attempts.$ext"
  done
  [ -f "$run/stderr.log" ] && mv "$run/stderr.log" "$run/attempt-$attempts.stderr"
  return 0
}
partial_state_prompt() {
  local paths commits
  [ "$(snapshot)" != "$(cat "$run/tree-before")" ] || { printf '%s' "$base_prompt"; return; }
  paths=$(changed_paths | tr '\n' ' ' | sed 's/ $//')
  commits=$(git log --oneline "$(cat "$run/base")..HEAD" 2>/dev/null | paste -sd '|' - | sed 's/|/ ; /g')
  printf 'A previous attempt of this run on %s stopped for quota after it changed the working tree. Changed paths: %s. Commits since %s: %s. Continue from that state: inspect it first, keep what is correct, and do not redo finished work.\n\n%s' "$1" "${paths:-none}" "$(cut -c1-7 "$run/base")" "${commits:-none}" "$base_prompt"
}

conv="$resume"
report=""
reason=""
attempt_tree=""
base_prompt="$prompt"
continued=""
stall_note=""
if [ "$agent" = BuildAgent ]; then
  cont='Your previous turn was stopped because the engine made no progress for a full check window. Continue the task you were working on from the current state of the working tree: inspect it first, keep what is correct, and do not redo finished work. When the task is done, send your whole report in the Report format from your instructions, with exactly one line that starts at column 0 with STATUS: COMPLETE, STATUS: PARTIAL, or STATUS: BLOCKED.'
else
  cont='Your previous turn was stopped because the engine made no progress for a full check window. Continue the task you were working on from where it stopped, and stop any app process or background command you started before you reply. When the task is done, send your whole report in the Report format from your instructions, including its Result: line.'
fi
while :; do
  attempts=$((attempts + 1))
  attempt_tree=$(snapshot)
  prepare_args
  ask "$prompt" result
  if [ -f "$run/result.stalled" ]; then
    [ -z "$continued" ] && [ -n "$conv" ] || fail "$engine stalled: no progress for $(stall_span)" 14
    continued=1
    stall_note="NOTE: $engine stalled (no progress for $(stall_span)); stopped it and continued the conversation once"
    for ext in json jsonl txt stalled children; do
      [ -f "$run/result.$ext" ] && mv "$run/result.$ext" "$run/stall-1.$ext"
    done
    resume="$conv"
    prompt="$cont"
    continue
  fi
  [ -n "$chain" ] || break
  if quota_failed; then
    reason=quota
  elif unavailable_failed; then
    reason=unavailable
  else
    chain_line="$engine $model${fallen:+ after $fallen}"
    break
  fi
  tried="${tried:+$tried,}$engine:$model"
  fallen="${fallen:+$fallen, }$engine $model $reason"
  if [ "$reason" = quota ]; then
    prompt=$(partial_state_prompt "$engine $model")
  else
    prompt="$base_prompt"
  fi
  park_attempt
  resume=""
  conv=""
  choose_entry
done
[ -n "$wt" ] && [ -n "$conv" ] && "$aw" conv "$conv" "$wt"
[ -n "$conv" ] && mkdir -p "$marks" && printf '%s\n' "$engine" > "$marks/$conv"

bad=""
if [ "$code" -eq 0 ] && [ -n "$conv" ] && ! marked; then
  first=$report
  if [ "$engine" = opencode ]; then
    opencode_args "$conv"
  elif [ "$engine" = codex ]; then
    args=(resume --all "${cfg[@]}" -c 'sandbox_mode="read-only"' -c 'approval_policy="never"' -o "$run/repair.txt" "$conv" -)
  else
    agy_args "$conv"
  fi
  if [ "$agent" = BuildAgent ]; then
    fix='Your last reply is missing its status line. Send your whole report again in the Report format from your instructions, with exactly one line that starts at column 0 with STATUS: COMPLETE, STATUS: PARTIAL, or STATUS: BLOCKED. Restate only what you already did and found; run nothing and change nothing.'
  else
    fix='Your last reply is missing its result line. Send your whole report again in the Report format from your instructions, with a line that starts at column 0 with Result: PASS, Result: FAIL, or Result: BLOCKED. Restate only what you already did and observed; run nothing and change nothing.'
  fi
  ask "$fix" repair
  if [ -f "$run/repair.stalled" ]; then
    report=$first
    fail "$engine stalled: no progress for $(stall_span)" 14
  fi
  if [ "$code" -ne 0 ] || ! marked; then
    report=$(printf '%s\n\n%s' "$first" "$report")
    code=0
    bad=1
  fi
fi

idle=$(grep -m1 -oE 'terminating [0-9]+ background task\(s\)' "$run/stderr.log" 2>/dev/null)
[ -z "$idle" ] || idle="NOTE: agy went idle waiting on a background command that never exits (such as flutter run), then logged '$idle on exit' - any timeout or server restart the report blames is this kill"
note=""
if [ "$agent" != BuildAgent ] && [ "$(snapshot)" != "$(cat "$run/tree-before")" ]; then
  moved=""
  [ "$(git rev-parse HEAD 2>/dev/null)" != "$(cat "$run/base")" ] && moved="$(cut -c1-7 "$run/base")..$(git rev-parse --short HEAD)"
  paths=$({ changed_paths; [ -n "$moved" ] && git diff --name-only "$(cat "$run/base")" HEAD 2>/dev/null; } | LC_ALL=C sort -u | grep -v -E '(^|/)\.e2e-captures/' | tr '\n' ' ' | sed 's/ $//')
  if [ "$engine" = codex ]; then
    own=$(own_writes "$paths")
    [ -z "$own" ] || fail "$agent changed the working tree: $own" 6
    if [ -n "$moved" ] && jq -r 'select(.type == "item.completed") | .item | select(.type == "command_execution") | .command' "$run"/*.jsonl 2>/dev/null | grep -qE 'git +(-C +[^ ]+ +)?(commit|merge|rebase|reset|cherry-pick|revert|pull|am|update-ref|commit-tree)\b'; then
      fail "$agent changed the working tree - HEAD moved and the run ran a history-writing git command" 6
    fi
  fi
  note="NOTE: the working tree changed during the run with no write by the agent${moved:+ - HEAD moved $moved}${paths:+ - paths: $paths} - another session built or landed, so captures may span both states"
fi
failure() {
  local line=""
  [ "$engine" = opencode ] && line=$(jq -r 'select(.type == "error") | .error | (.data.message // .message // .name // empty)' "$run/result.jsonl" 2>/dev/null | head -1)
  [ -n "$line" ] || line=$(grep -m1 'AGY_ERROR' "$run/stderr.log" || tail -1 "$run/stderr.log")
  printf '%s' "$line"
}
[ "$code" -eq 0 ] || fail "$(failure)" "$code"
[ -n "$conv" ] || fail "no conversation id in $engine output" 4
if [ -n "$bad" ] || ! marked; then
  [ "$agent" = BuildAgent ] && fail "report has no single STATUS: line, even after a repair turn" 4
  fail "report has no Result: line, even after a repair turn" 4
fi

printf '%s\n' "$report"
[ -z "$idle" ] || printf '%s\n' "$idle"
[ -z "$stall_note" ] || printf '%s\n' "$stall_note"
[ -z "$note" ] || printf '%s\n' "$note"
printf 'BASE=%s\nRUN_DIR=%s\nCONVERSATION=%s\nWORKTREE=%s\nBRANCH=%s\n' "$(cat "$run/base")" "$run" "$conv" "$wt" "$branch"
chain_trailer
checks
shared_line
usage_line
printf 'EXIT=0\n'
