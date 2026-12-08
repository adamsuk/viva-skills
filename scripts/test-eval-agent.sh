#!/usr/bin/env bash
# Offline test for EVAL_AGENT in run-evals.sh, with stand-ins for the agent (no agent, no cost).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/bin"
for n in claude stand-in-agent; do
  cat > "$ROOT/bin/$n" <<'SH'
#!/usr/bin/env bash
# Records the name it was invoked as in $STUB_LOG.
basename "$0" >> "$STUB_LOG"
echo '{"session_id": "s1", "is_error": false, "result": "ok", "total_cost_usd": 0}'
SH
  chmod +x "$ROOT/bin/$n"
done
fails=0
run() { : > "$ROOT/calls"; status=0
  out=$(PATH="$ROOT/bin:$PATH" TMPDIR="$ROOT" ANTHROPIC_API_KEY=dummy STUB_LOG="$ROOT/calls" "$@" 2>&1) || status=$?; }
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; echo "$out" | sed 's/^/    /'; fails=1; fi; }

run env EVAL_AGENT=stand-in-agent bash "$here/run-evals.sh" no-log
check "EVAL_AGENT set: no-log finishes and only the stand-in is invoked (2 turns)" \
  '[[ $status -eq 0 ]] && [[ $(grep -cx stand-in-agent "$ROOT/calls") -eq 2 ]] && ! grep -qx claude "$ROOT/calls"'

run env -u EVAL_AGENT bash "$here/run-evals.sh" no-log
check "EVAL_AGENT unset: the command invoked is claude" \
  '[[ $status -eq 0 ]] && [[ $(grep -cx claude "$ROOT/calls") -eq 2 ]] && ! grep -qx stand-in-agent "$ROOT/calls"'

run env EVAL_AGENT=no-such-agent-xyz bash "$here/run-evals.sh" no-log
check "a missing EVAL_AGENT exits 2 and makes no call" '[[ $status -eq 2 && ! -s $ROOT/calls ]]'

exit $fails
