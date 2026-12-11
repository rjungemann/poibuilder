#!/usr/bin/env bash
# PoiBuilder test runner — hardened against GUT's silent-skip hole.
#
# A test script that fails to PARSE is skipped by GUT with the suite still
# green (this is exactly how the Phase 6 normals bug reached a human: the
# tests that would have caught it silently never ran). This runner closes
# that hole:
#
#   1. Refreshes the global class cache first (new class_name scripts are
#      only registered by an editor filesystem scan; a stale cache makes
#      tests fail to resolve classes). Fails on any script error here —
#      this also boots the plugin, so plugin registration errors are caught.
#   2. Runs the GUT suite headlessly.
#   3. FAILS if any SCRIPT ERROR appears in the output, even when GUT is green.
#   4. FAILS if the number of discovered test suites differs from the number
#      of test_*.gd files on disk (silent-skip guard).
#   5. FAILS if the run's memory high-water mark (reported by the post-run
#      hook tests/hooks/pb_post_run.gd) passes 75 % of the memory cap, or if
#      paint uploads were left queued — a suite creeping toward
#      the cap is reported as such, instead of OOM-dying later in whichever
#      test tips it over.
#
# Usage:
#   ./run_tests.sh                  # the full suite — the only accepted way
#                                   # to claim "tests pass"
#   ./run_tests.sh -gselect=X.gd    # filtered run while iterating (GUT args
#                                   # pass through). A filtered run skips the
#                                   # silent-skip count guard by definition —
#                                   # it does NOT count as "tests pass".
#
# CONTAINMENT: every Godot invocation runs directly on the host, no container,
# under run_capped below: a watchdog that kills Godot's whole process tree
# when its resident memory passes GUARD_MEM (default 2G) or the run passes its
# timeout, and kills it on the runner's own exit, so a hung headless run can
# never again pile up into an OOM.
#
# Godot is $GODOT if set, else godot-mono or godot on the PATH, else the macOS
# app in /Applications.
set -uo pipefail
# Anchor on the script location BEFORE any cd: computing paths from "$0"
# after `cd project` once resolved the old container guard to
# project/tools/… (which does not exist) and ran Godot UNCAPPED on every
# invocation.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT/project"

FAIL=0

GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
  for candidate in godot-mono godot /Applications/Godot.app/Contents/MacOS/Godot /Applications/Godot*.app/Contents/MacOS/Godot; do
    if command -v "$candidate" > /dev/null 2>&1; then GODOT="$candidate"; break; fi
  done
fi
if [ -z "$GODOT" ]; then
  echo "FAIL: no Godot found. Set GODOT to the editor binary." >&2
  exit 1
fi

PB_TEST_TIMEOUT="${PB_TEST_TIMEOUT:-900}"
# The memory cap, <n>G or <n>M (default 2G, clamped to 8G), in KB for the
# watchdog. Gate 5 budgets the run's static memory against the same cap.
CAP_SPEC="${GUARD_MEM:-2G}"
CAP_NUM="${CAP_SPEC//[!0-9]/}"
case "$CAP_SPEC" in
  *M|*m) CAP_MB=$CAP_NUM ;;
  *) CAP_MB=$(( CAP_NUM * 1024 )) ;;
esac
[ "$CAP_MB" -gt 8192 ] && CAP_MB=8192
CAP_KB=$(( CAP_MB * 1024 ))

# The pids of a process and everything under it.
tree_pids() {
  ps -A -o pid=,ppid= | awk -v root="$1" '
    { parent[$1] = $2 }
    END { for (p in parent) { q = p; while (q != "" && q > 1) { if (q == root) { print p; break } q = parent[q] } } }'
}
# The resident memory of a process and everything under it, in KB.
tree_rss_kb() {
  local pids
  pids=$(tree_pids "$1" | tr '\n' ',')
  [ -n "$pids" ] || { echo 0; return; }
  ps -o rss= -p "${pids%,}" 2>/dev/null | awk '{ total += $1 } END { print total + 0 }'
}
kill_tree() {
  local pids
  pids=$(tree_pids "$1")
  [ -n "$pids" ] || return 0
  kill -TERM $pids 2>/dev/null
  sleep 2
  kill -KILL $(tree_pids "$1") 2>/dev/null
  return 0
}

# run_capped <dir> <seconds> <cmd…>: runs the command in <dir>, killing its
# process tree past the memory cap (exit 137) or past <seconds> (exit 124).
# Says which in CAPPED_REASON, and the run's peak resident memory in
# CAPPED_PEAK_MB.
RUNNING_PID=""
CAPPED_REASON=""
CAPPED_PEAK_MB=0
run_capped() {
  local dir="$1" seconds="$2" started=$SECONDS peak=0 rss
  shift 2
  CAPPED_REASON=""
  ( cd "$dir" && exec "$@" ) &
  RUNNING_PID=$!
  while kill -0 "$RUNNING_PID" 2>/dev/null; do
    rss=$(tree_rss_kb "$RUNNING_PID")
    [ "$rss" -gt "$peak" ] && peak=$rss
    if [ "$rss" -gt "$CAP_KB" ]; then
      CAPPED_REASON="memory"
    elif [ $(( SECONDS - started )) -ge "$seconds" ]; then
      CAPPED_REASON="timeout"
    fi
    if [ -n "$CAPPED_REASON" ]; then
      kill_tree "$RUNNING_PID"
      wait "$RUNNING_PID" 2>/dev/null
      break
    fi
    sleep 1
  done
  local rc=0
  [ -n "$CAPPED_REASON" ] || wait "$RUNNING_PID" || rc=$?
  RUNNING_PID=""
  CAPPED_PEAK_MB=$(( peak / 1024 ))
  case "$CAPPED_REASON" in
    memory) return 137 ;;
    timeout) return 124 ;;
  esac
  return "$rc"
}
# GUT colours its output. Pattern-matching the raw log silently fails on
# anything anchored to the line start (a test line begins with a colour reset,
# not with "* "), so reporting reads the log through this.
strip_ansi() {
  sed 's/\x1b\[[0-9;]*m//g' "$1"
}
cleanup_running() {
  if [ -n "$RUNNING_PID" ]; then
    kill_tree "$RUNNING_PID"
  fi
}
trap cleanup_running EXIT
trap 'exit 130' INT TERM

echo "== [1/5] Refreshing imports/class cache (editor boot smoke test) =="
# The editor boot rewrites the PROJECT's editor_layout.cfg on exit (it reset
# the user's editor window screen/position on every run): keep theirs as it was.
LAYOUT_FILE="$REPO_ROOT/project/.godot/editor/editor_layout.cfg"
LAYOUT_BACKUP="$(mktemp /tmp/pb_layout_backup.XXXXXX)"
HAD_LAYOUT=0
if [ -f "$LAYOUT_FILE" ]; then cp -p "$LAYOUT_FILE" "$LAYOUT_BACKUP" && HAD_LAYOUT=1; fi
if ! run_capped "$REPO_ROOT/project" 180 "$GODOT" --headless --editor --quit-after 100 > /tmp/pb_import.log 2>&1; then
  if [ -n "$CAPPED_REASON" ]; then
    echo "FAIL: the editor boot was killed for $CAPPED_REASON (cap ${CAP_MB} MB, 180 s)." >&2
    FAIL=1
  else
    echo "WARN: editor run exited nonzero (may be benign headless teardown)"
  fi
fi
if [ "$HAD_LAYOUT" = 1 ]; then cp -p "$LAYOUT_BACKUP" "$LAYOUT_FILE"; else rm -f "$LAYOUT_FILE"; fi
rm -f "$LAYOUT_BACKUP"
if grep -q "SCRIPT ERROR" /tmp/pb_import.log; then
  echo "FAIL: script errors during editor boot:" >&2
  grep -A4 "SCRIPT ERROR" /tmp/pb_import.log >&2
  FAIL=1
fi

echo "== [2/5] Running GUT suite (hard timeout ${PB_TEST_TIMEOUT}s) =="
LOG=/tmp/pb_gut.log
GUT_RC=0
run_capped "$REPO_ROOT/project" "$PB_TEST_TIMEOUT" env GODOT_DISABLE_LEAK_CHECKS=1 "$GODOT" --headless -s addons/gut/gut_cmdln.gd \
    -gdir=res://tests -ginclude_subdirs -gexit \
    -gpre_run_script=res://tests/hooks/pb_pre_run.gd \
    -gpost_run_script=res://tests/hooks/pb_post_run.gd "$@" > "$LOG" 2>&1 || GUT_RC=$?
GUT_PEAK_MB=$CAPPED_PEAK_MB
if [ "$GUT_RC" -ne 0 ]; then
  FAIL=1
  if [ "$CAPPED_REASON" = "timeout" ]; then
    echo "FAIL: GUT hit the ${PB_TEST_TIMEOUT}s timeout — the suite was killed mid-run." >&2
  elif [ "$CAPPED_REASON" = "memory" ]; then
    echo "FAIL: GUT passed the ${CAP_MB} MB memory cap — the suite was killed mid-run (GUARD_MEM raises the cap)." >&2
  else
    echo "FAIL: GUT exited with status $GUT_RC." >&2
  fi
  if grep -qE "^Tests +[0-9]+" "$LOG"; then
    # A finished run: say WHICH tests failed (GUT prints the suite path, then
    # "* test_name", then one line per assertion) instead of making the reader
    # grep a 20k-line log.
    {
      echo "-- failing tests --"
      # GUT names a test "* test_x" while running and "- test_x" in its
      # closing summary; read both (normalized) or the summary's suite line
      # pairs with a stale running-section name and lists a test that passed.
      strip_ansi "$LOG" | awk '/^res:\/\/tests\//{suite=$0} /^[*-] test/{name=substr($0, 3)} /\[Failed\]/{key=suite" "name; if (!(key in seen)) {seen[key]=1; print suite"  * "name}}' | head -25
    } >&2
  else
    # No summary line at all: the process died before GUT could report — a
    # crash, the watchdog's memory cap or timeout, or a test/addon script
    # edited while the suite was loading it. Name the stopping point so the
    # truncated log is not a mystery.
    {
      echo "-- the suite did NOT finish (no summary line in the log) --"
      echo "   last suite: $(strip_ansi "$LOG" | grep '^res://tests/' | tail -1)"
      echo "   last test:  $(strip_ansi "$LOG" | grep '^\* ' | tail -1)"
      echo "   likely: a crash, the memory cap (GUARD_MEM=${GUARD_MEM:-default 2G}) or the timeout, or a test/addon file changed while the suite ran."
      echo "   log tail:"
      tail -6 "$LOG" | sed 's/^/     /'
    } >&2
  fi
fi

echo "== [3/5] Checking for script errors inside the test run =="
if grep -q "SCRIPT ERROR" "$LOG"; then
  echo "FAIL: script errors during test run (GUT may have silently skipped a script):" >&2
  grep -A4 "SCRIPT ERROR" "$LOG" | head -30 >&2
  FAIL=1
fi

echo "== [4/5] Verifying every test script was discovered =="
# grep -c prints 0 AND exits 1 on a zero-match file, so `|| echo 0` fired
# too and produced "0\n0" — the guard disabled itself exactly when results.xml
# held no suites (the case it exists for). grep's own zero IS the count.
TESTFILES=$(find tests -name 'test_*.gd' | wc -l | tr -d ' ')
SUITECOUNT=$(grep -c '<testsuite name=' tests/results.xml 2>/dev/null)
SUITECOUNT=${SUITECOUNT:-0}
echo "   test files on disk: $TESTFILES   suites discovered: $SUITECOUNT"
if [ "$#" -gt 0 ]; then
  echo "   (filtered run — suite-count guard skipped)"
elif [ "$TESTFILES" -ne "$SUITECOUNT" ]; then
  echo "FAIL: script count mismatch — a test script was skipped (parse error or class resolution failure)" >&2
  FAIL=1
fi

echo "== [5/5] Checking memory headroom =="
BUDGET_MB=$(( CAP_MB * 3 / 4 ))
PEAK_MB=$(grep -o 'PB_MEMORY_PEAK_MB=[0-9]*' "$LOG" | tail -1 | cut -d= -f2)
PENDING=$(grep -o 'PB_SPLAT_PENDING_UPLOADS=[0-9]*' "$LOG" | tail -1 | cut -d= -f2)
if [ -z "$PEAK_MB" ]; then
  echo "   (no memory report — the post-run hook did not run; see the failures above)"
else
  echo "   static memory peak: ${PEAK_MB} MB   budget: ${BUDGET_MB} MB (75 % of the ${CAP_MB} MB cap)   resident peak: ${GUT_PEAK_MB} MB"
  if [ "$PEAK_MB" -gt "$BUDGET_MB" ]; then
    echo "FAIL: the run's memory high-water mark is over budget — something retains memory across tests." >&2
    echo "      Find it with per-suite probes (see .pi/orientation/testing.md, 'Memory headroom')." >&2
    FAIL=1
  fi
  if [ -n "$PENDING" ] && [ "$PENDING" -ne 0 ]; then
    echo "FAIL: ${PENDING} paint texture uploads were left queued at the end of a headless run (nothing ever flushes them)." >&2
    FAIL=1
  fi
fi

echo "== Summary =="
grep -E "Tests |Passing Tests|Failing Tests|Asserts" "$LOG" | sed 's/^ *//' || true

if [ "$FAIL" -ne 0 ]; then
  echo "RESULT: FAILED" >&2
  exit 1
fi
echo "RESULT: PASSED"
