#!/usr/bin/env bash
# Offline test for scripts/eval-triggers.sh and evals/triggers.json, with a stand-in for the claude CLI.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/bin"
cat > "$ROOT/bin/claude" <<'SH'
#!/usr/bin/env bash
# Counts calls in $STUB_COUNT. Emits a Skill tool_use for viva on every call except each third one
# (so 2 of 3 runs trigger), or on none when STUB_NEVER is set.
n=$(( $(cat "$STUB_COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$STUB_COUNT"
echo '{"type":"system","subtype":"init"}'
# STUB_ERROR: an auth or API error after the init line, with no assistant message.
if [[ -n ${STUB_ERROR:-} ]]; then echo '{"type":"result","is_error":true}'; exit 1; fi
if [[ -z ${STUB_NEVER:-} && $(( n % 3 )) -ne 0 ]]; then
  echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"viva"}}]}}'
else
  echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"x"}}]}}'
fi
echo '{"type":"result","is_error":false}'
SH
chmod +x "$ROOT/bin/claude"
fails=0
run() { rm -f "$ROOT/count"; status=0
  out=$(PATH="$ROOT/bin:$PATH" TMPDIR="$ROOT" ANTHROPIC_API_KEY=dummy EVAL_CLAUDE="bash $ROOT/bin/claude" STUB_COUNT="$ROOT/count" "$@" 2>&1) || status=$?
  calls=$(cat "$ROOT/count" 2>/dev/null || echo 0); }
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; echo "$out" | sed 's/^/    /'; fails=1; fi; }

# A small valid file: 8 prompts on each of the four sides.
mk() { jq -n --argjson a "$1" --argjson b "$2" \
  '{viva: {should_trigger: $a, near_miss: $a}, "viva-assess": {should_trigger: $b, near_miss: $b}}'; }
eight='["a","b","c","d","e","f","g","h"]'
seven='["a","b","c","d","e","f","g"]'
mk "$eight" "$eight" > "$ROOT/ok.json"
mk "$eight" "$seven" > "$ROOT/short.json"
echo '{not json' > "$ROOT/bad.json"

[[ -x $here/eval-triggers.sh || -f $here/eval-triggers.sh ]] || { echo "FAIL: scripts/eval-triggers.sh is missing"; exit 1; }

run bash "$here/eval-triggers.sh" --file "$ROOT/ok.json"
check "a stub that triggers on 2 of 3 runs prints 2/3 and exits 0" 'grep -q "^2/3  a$" <<<"$out" && [[ $status -eq 0 ]]'
check "the default is 3 runs per query (4 sides x 8 x 3 calls)" '[[ $calls -eq 96 ]]'

run bash "$here/eval-triggers.sh" --runs 1 --file "$ROOT/ok.json"
check "--runs overrides the count (4 sides x 8 x 1 call)" '[[ $calls -eq 32 ]]'

run env STUB_NEVER=1 bash "$here/eval-triggers.sh" --runs 1 --file "$ROOT/ok.json"
check "a rate under 0.5 (0/1) still exits 0" 'grep -q "^0/1  a$" <<<"$out" && [[ $status -eq 0 ]]'

run env STUB_ERROR=1 bash "$here/eval-triggers.sh" --runs 1 --file "$ROOT/ok.json"
check "a call that errors after the init line counts as failed (0/0) and exits 1" 'grep -q "^0/0  a$" <<<"$out" && grep -q "call failed" <<<"$out" && [[ $status -eq 1 ]]'

run bash "$here/eval-triggers.sh" --file "$ROOT/bad.json"
check "invalid JSON exits 2 with no call" '[[ $status -eq 2 && $calls -eq 0 ]]'
run bash "$here/eval-triggers.sh" --file "$ROOT/short.json"
check "fewer than 8 prompts for a skill exits 2 with no call" '[[ $status -eq 2 && $calls -eq 0 ]]'
run bash "$here/eval-triggers.sh" --runs 0 --file "$ROOT/ok.json"
check "--runs 0 exits 2" '[[ $status -eq 2 && $calls -eq 0 ]]'

# The shipped file.
f="$here/../evals/triggers.json"
check "evals/triggers.json is valid with 8+ prompts per side" \
  'jq -e "all(.viva, .[\"viva-assess\"]; (.should_trigger|length) >= 8 and (.near_miss|length) >= 8)" "$f" >/dev/null'
check "at least 4 should-trigger prompts per skill omit the word viva" \
  'jq -e "all(.viva, .[\"viva-assess\"]; [.should_trigger[] | select(test(\"viva\"; \"i\") | not)] | length >= 4)" "$f" >/dev/null'

exit $fails
