#!/usr/bin/env bash
# Offline test for `run-evals.sh --baseline`, with a stand-in for the claude CLI (no agent, no cost).
# The stand-in records what .claude/skills held when it was called, and reports an agent error when
# there are no skill files: so the "agent-run" check passes only when the skills were copied in, while
# the "log" check (nothing written) passes either way.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/bin"
cat > "$ROOT/bin/claude" <<'SH'
#!/usr/bin/env bash
n=$(( $(cat "$STUB_COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$STUB_COUNT"
count=$(ls -A .claude/skills 2>/dev/null | wc -l | tr -d ' ')
echo "$count" >> "$STUB_SKILLS"
if [[ $count -gt 0 ]]; then err=false; else err=true; fi
echo "{\"session_id\": \"s1\", \"is_error\": $err, \"result\": \"ok\", \"total_cost_usd\": 0}"
SH
chmod +x "$ROOT/bin/claude"
fails=0
run() { rm -f "$ROOT/count" "$ROOT/skills"; status=0
  out=$(PATH="$ROOT/bin:$PATH" TMPDIR="$ROOT" ANTHROPIC_API_KEY=dummy STUB_COUNT="$ROOT/count" STUB_SKILLS="$ROOT/skills" "$@" 2>&1) || status=$?
  calls=$(cat "$ROOT/count" 2>/dev/null || echo 0); }
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; echo "$out" | sed 's/^/    /'; fails=1; fi; }

run bash "$here/run-evals.sh" no-log
check "default run prints ok: no-log, makes 2 calls, exits 0" '[[ $status -eq 0 && $calls -eq 2 ]] && grep -q "^ok: no-log" <<<"$out"'
check "default run: the stand-in saw a non-empty skills directory on every call" '[[ -s $ROOT/skills ]] && ! grep -qx 0 "$ROOT/skills"'
check "default run prints no baseline section" '! grep -q "baseline" <<<"$out"'

run bash "$here/run-evals.sh" --baseline no-log
both=$(grep "passed on both runs" <<<"$out")
check "--baseline makes two calls per turn (4), not one run" '[[ $calls -eq 4 ]]'
check "--baseline exits 0: only the with-skills run sets the exit code" '[[ $status -eq 0 ]]'
check "--baseline: the second run had no skills, the first did" '[[ $(sed -n 1,2p "$ROOT/skills" | sort -u) != 0 && $(sed -n 3,4p "$ROOT/skills" | sort -u) == 0 ]]'
check "--baseline names a check that passed on both runs (log)" 'grep -qw "log" <<<"$both"'
check "--baseline omits a check that passed only with the skills (agent-run)" '[[ -n $both ]] && ! grep -qw "agent-run" <<<"$both"'
check "--baseline prints pass or fail for each run" 'grep -q "agent-run | pass | FAIL" <<<"$out" && grep -q "log | pass | pass" <<<"$out"'

# A failed skills copy on the second of two runs must not leave the first run's results behind:
# a stand-in cp fails the second copy of the skills, so that run's baseline has nothing to compare.
cat > "$ROOT/bin/cp" <<'SH'
#!/usr/bin/env bash
if [[ " $* " == */skills/.\ * ]]; then
  n=$(( $(cat "$STUB_CP" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$STUB_CP"
  [[ $n -eq 2 ]] && exit 1
fi
exec /bin/cp "$@"
SH
chmod +x "$ROOT/bin/cp"
STUB_CP="$ROOT/cp-count" run bash "$here/run-evals.sh" --baseline --runs 2 no-log
rm -f "$ROOT/bin/cp"
check "--runs 2 --baseline with a failed second copy: one comparison, not one against stale results" \
  '[[ $(grep -c "passed on both runs" <<<"$out") -eq 1 ]] && grep -q "no check results from one of the runs" <<<"$out"'

exit $fails
