#!/usr/bin/env bash
# Trigger-rate REPORT: runs each query in evals/triggers.json N times in a real agent (Claude Code,
# headless) and prints how often the skill triggered, e.g. `2/3`. It reports; it never gates.
# A run counts as triggered when the agent's stream-json turn output contains a `Skill` tool_use
# naming `viva` or `viva-assess`.
#
# Usage: scripts/eval-triggers.sh [--runs N] [--file triggers.json]     (default N=3)
# Env:   EVAL_CLAUDE (command to run instead of `claude`, for offline tests), EVAL_MODEL (default sonnet), EVAL_BUDGET_USD per call (default 0.5), KEEP=1 keeps temp dirs.
# Needs: the claude CLI, jq and ANTHROPIC_API_KEY. Costs real usage. The Evals workflow does not run it.
# Exit 0 when every query ran (even with a rate under 0.5), 1 when a call failed, 2 on bad usage or
# a bad triggers file (invalid JSON, or fewer than 8 should-trigger or near-miss prompts for a skill).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root="$here/.."
runs=3; file="$root/evals/triggers.json"
while [[ $# -gt 0 ]]; do
  case $1 in
    --runs) [[ ${2:-} =~ ^[0-9]+$ && $2 -ge 1 ]] || { echo "--runs needs a whole number, 1 or more" >&2; exit 2; }
            runs=$2; shift 2 ;;
    --file) [[ -n ${2:-} ]] || { echo "--file needs a path" >&2; exit 2; }
            file=$2; shift 2 ;;
    *) echo "usage: eval-triggers.sh [--runs N] [--file triggers.json]" >&2; exit 2 ;;
  esac
done
command -v jq >/dev/null || { echo "jq not found" >&2; exit 2; }
jq -e . "$file" >/dev/null 2>&1 || { echo "$file is missing or not valid JSON" >&2; exit 2; }
for skill in viva viva-assess; do
  for kind in should_trigger near_miss; do
    n=$(jq -r --arg s "$skill" --arg k "$kind" \
      '(.[$s][$k] // []) | if type == "array" and all(.[]; type == "string") then length else -1 end' "$file")
    [[ $n =~ ^[0-9]+$ && $n -ge 8 ]] || { echo "$file: $skill $kind needs at least 8 prompts (strings), found $n" >&2; exit 2; }
  done
done
read -ra claude_cmd <<< "${EVAL_CLAUDE:-claude}"
command -v "${claude_cmd[0]}" >/dev/null || { echo "claude CLI not found" >&2; exit 2; }
[[ -n ${ANTHROPIC_API_KEY:-} ]] || { echo "set ANTHROPIC_API_KEY: each run uses a throwaway HOME, so a stored sign-in isn't seen" >&2; exit 2; }
model="${EVAL_MODEL:-sonnet}"; budget="${EVAL_BUDGET_USD:-0.5}"
[[ $budget =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "EVAL_BUDGET_USD must be a plain number" >&2; exit 2; }

failed=0
echo "Trigger-rate report (not a gate): triggered = a Skill tool_use naming viva or viva-assess; $runs run(s) per query"
for skill in viva viva-assess; do
  for kind in should_trigger near_miss; do
    echo "== $skill $kind"
    while IFS= read -r prompt; do
      hits=0; ok=0
      for ((i = 0; i < runs; i++)); do
        home=$(mktemp -d); work=$(mktemp -d); out="$home/out.jsonl"
        mkdir -p "$work/.claude/skills" "$home/.agents"; cp -r "$root/skills/." "$work/.claude/skills/"
        (cd "$work" && HOME="$home" env -u CLAUDE_CONFIG_DIR "${claude_cmd[@]}" -p "$prompt" --output-format stream-json --verbose \
           --model "$model" --max-turns 5 --max-budget-usd "$budget" --permission-mode plan < /dev/null > "$out" 2> "$home/err")
        rc=$?
        # stream-json writes a system init line before anything can fail, so output alone does not
        # mean the call ran: a run counts only when the agent produced at least one assistant message.
        if ! jq -e -s 'any(.[]; .type == "assistant")' "$out" >/dev/null 2>&1; then
          echo "  call failed (exit $rc, no assistant message) for: $prompt" >&2; failed=1
        else
          ok=$((ok + 1))
          if jq -e -s 'any(.[]; .type == "assistant" and any(.message.content[]?; .type == "tool_use" and .name == "Skill"
               and ((.input.skill // "") | IN("viva", "viva-assess"))))' "$out" >/dev/null 2>&1; then hits=$((hits + 1)); fi
        fi
        [[ ${KEEP:-} == 1 ]] || rm -rf "$home" "$work"
      done
      printf '%s/%s  %s\n' "$hits" "$ok" "$prompt"
    done < <(jq -r --arg s "$skill" --arg k "$kind" '.[$s][$k][]' "$file")
  done
done
exit $failed
