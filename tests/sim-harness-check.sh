#!/bin/sh
# The harnesses of differential testing must fail when they should
# (24 December 2026): tests/sim-compare.sh, when a seed is missing on
# either side, a walk failed, a line differs or there is nothing to
# compare; tests/sim-editor.sh -K, when a walk failed (it records every
# walk, then ends with FAIL and status 1).  Traces are made up from the
# two lines a trace starts with; the failing editor is a script.
#
#   sh tests/sim-harness-check.sh
# Shell and C compiler only: no editor, runtime, Scheme checkpoint cache,
# browser SDK or network. Suitable for one short preflight job.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-harness.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
fail() { echo "FAIL $1"; exit 1; }
trace() { printf 'sim seed %s, 9 key bytes\nkey 1 61 t=5 pt=0 sz=%s h=00000000 t.txt\n' "$1" "$2"; }
compare() { sh tests/sim-compare.sh "$work/$1" "$work/$2" > "$work/out" 2>&1 && echo 0 || echo $?; }
mkdir -p "$work/a" "$work/b" "$work/empty"
trace 1 10 > "$work/a/trace-1"; trace 2 20 > "$work/a/trace-2"
trace 1 10 > "$work/b/trace-1"
[ "$(compare a b)" != 0 ] || fail 'sim-compare passed with seed 2 missing in the second folder'
trace 2 20 > "$work/b/trace-2"; trace 3 30 > "$work/b/trace-3"
[ "$(compare a b)" != 0 ] || fail 'sim-compare passed with seed 3 missing in the first folder'
rm "$work/b/trace-3"
[ "$(compare a b)" = 0 ] || fail "sim-compare failed on the same traces: $(cat "$work/out")"
# A filename/error message can carry arbitrary bytes. The comparator must
# accept equal raw bytes even when the caller uses a UTF-8 locale.
printf '7700\n' >> "$work/a/trace-1"
printf '7700\n' >> "$work/b/trace-1"
[ "$(compare a b)" = 0 ] || fail "sim-compare rejected equal non-UTF-8 bytes: $(cat "$work/out")"
echo 'the editor aborted' > "$work/a/failed-2"
[ "$(compare a b)" != 0 ] || fail 'sim-compare passed with a failed walk'
rm "$work/a/failed-2"
trace 2 21 > "$work/b/trace-2"
[ "$(compare a b)" != 0 ] || fail 'sim-compare passed with a different line'
[ "$(compare empty b)" != 0 ] || fail 'sim-compare passed with nothing to compare'
echo 'ok   sim-compare: fails on a missing seed (either side), a failed walk, a different line, nothing to compare; passes on equal traces including raw bytes'

printf '#!/bin/sh\nexit 3\n' > "$work/failing-editor"; chmod 755 "$work/failing-editor"
status=0
CHEZWEB_SIM_EDITOR="$work/failing-editor" sh tests/sim-editor.sh -s 3 -n 2 -k 40 -S -P -K "$work/k" > "$work/run" 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "sim-editor -K ended with status $status after failed walks: $(tail -2 "$work/run")"
grep -q '^FAIL sim-editor: 2 of 2 walks failed' "$work/run" || fail "sim-editor -K did not say FAIL: $(tail -1 "$work/run")"
grep -q '^PASS' "$work/run" && fail 'sim-editor -K said PASS after failed walks'
[ -e "$work/k/trace-3" ] && [ -e "$work/k/trace-4" ] && [ -e "$work/k/failed-3" ] && [ -e "$work/k/failed-4" ] ||
	fail 'sim-editor -K did not keep every trace and reason'
echo 'ok   sim-editor -K: records both walks and their reasons, ends with FAIL and status 1'
# A successful retry must remove stale failure markers for its seeds.
cat > "$work/passing-editor" <<'MOCK'
#!/bin/sh
printf 'sim seed %s\nend at 0\n' "$CHEZWEB_SIM_SEED" > "$CHEZWEB_SIM_TRACE"
MOCK
chmod 755 "$work/passing-editor"
CHEZWEB_SIM_EDITOR="$work/passing-editor" sh tests/sim-editor.sh -s 3 -n 2 -k 40 -S -P -K "$work/k" > "$work/run" 2>&1 ||
	fail "a successful retry failed: $(tail -2 "$work/run")"
[ ! -e "$work/k/failed-3" ] && [ ! -e "$work/k/failed-4" ] ||
	fail 'successful retries left stale failure markers'
grep -q '^PASS sim-editor:' "$work/run" || fail 'successful walks did not report PASS'
echo 'ok   sim-editor -K: successful retries clear old failure markers'
echo 'PASS the harnesses of differential testing fail when they should'
