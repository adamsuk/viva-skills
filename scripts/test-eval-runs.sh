#!/usr/bin/env bash
# Offline test for `run-evals.sh --runs N`, with a stand-in for the claude CLI (no agent, no cost).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/bin"
cat > "$ROOT/bin/claude" <<'SH'
#!/usr/bin/env bash
# Counts calls in $STUB_COUNT. From call $STUB_FAIL_FROM on, exits 1 (valid JSON, no session).
n=$(( $(cat "$STUB_COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$STUB_COUNT"
if [[ -n ${STUB_FAIL_FROM:-} && $n -ge $STUB_FAIL_FROM ]]; then echo '{}'; exit 1; fi
echo '{"session_id": "s1", "is_error": false, "result": "ok", "total_cost_usd": 0}'
SH
chmod +x "$ROOT/bin/claude"
fails=0
run() { rm -f "$ROOT/count"; status=0
  out=$(PATH="$ROOT/bin:$PATH" TMPDIR="$ROOT" ANTHROPIC_API_KEY=dummy STUB_COUNT="$ROOT/count" "$@" 2>&1) || status=$?
  calls=$(cat "$ROOT/count" 2>/dev/null || echo 0); }
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; echo "$out" | sed 's/^/    /'; fails=1; fi; }

# no-log has two turns, so a passing run is two calls. The stub fails from call 3 (the second run on).
run env STUB_FAIL_FROM=3 bash "$here/run-evals.sh" --runs 3 no-log
check "--runs 3 starts all three runs (2 + 1 + 1 calls)" '[[ $calls -eq 4 ]]'
check "--runs 3 reports 1 passed, 2 failed" 'grep -q "no-log: 1 of 3 runs passed (2 failed)" <<<"$out"'
check "a failed run exits 1" '[[ $status -eq 1 ]]'

run bash "$here/run-evals.sh" --runs 2 no-log
check "all runs passing reports 2 of 2, makes 4 calls, exits 0" '[[ $status -eq 0 && $calls -eq 4 ]] && grep -q "2 of 2 runs passed" <<<"$out"'

run bash "$here/run-evals.sh" no-log
check "the default is one run (2 turns) and no summary line" '[[ $calls -eq 2 && $status -eq 0 ]] && ! grep -q "runs passed" <<<"$out"'

run bash "$here/run-evals.sh" --runs abc no-log
check "a non-numeric --runs exits 2 and makes no call" '[[ $status -eq 2 && $calls -eq 0 ]]'
run bash "$here/run-evals.sh" --runs 0 no-log
check "--runs 0 exits 2" '[[ $status -eq 2 ]]'

exit $fails
