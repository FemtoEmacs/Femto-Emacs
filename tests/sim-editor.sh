#!/bin/sh
# Deterministic simulation testing of the whole editor (make check-sim-editor;
# 23 December 2026).  As tests/fuzz-editor.sh, random keys go to the editor
# built with the sanitizers and run with CHEZWEB_CHECK=1, with undo and redo
# compared at a checkpoint every 40 keys.  But here the world around the keys
# is simulated too (src/sim.c): the editor reads the keys from a file, its
# clock is simulated, the person stops typing for 30 s now and then (auto-save
# fires, even between C-x and 2), the window is resized between any two
# bytes, and a paste comes in pieces; and the disk fails now and then (a
# full disk, a folder without permission, a failing drive, a write or read
# of half the bytes), while the editor checks that a buffer not modified is
# its file, and that a failed save or auto-save leaves the old file or the
# new one, never a mixture.  Another program changes the files while the
# person pauses (adds a line, rewrites, deletes, touches): a save must ask
# before it writes over that.  The walks open a second file, switch
# buffers, read the file again, replace, recover.  One seed decides all of
# it, so:
#
#   1. every walk runs twice, and the two traces (a line per byte: the
#      simulated time, point, size, a hash of the text; a line per event and
#      per message) must be the same, byte for byte: the run is deterministic;
#   2. a failing walk is replayed from its seed, exactly, and shrunk.
#
# A walk fails when the editor aborts (a sanitizer, or CHEZWEB_CHECK), when a
# checkpoint answers BAD, or when the two runs differ.  The keys, the file
# and the runs of a failure are kept in sim-editor-SEED/.
#
#   sh tests/sim-editor.sh [-s SEED] [-n WALKS] [-k KEYS] [-f md|org|scm|txt] [-R] [-D] [-S]
#
# -R: no resizes; -D: no faults of the disk; -S: no shrinking; -P: the
# plain editor (./chezemax), without the sanitizers.
# -K DIR: keep each walk's trace in DIR/trace-SEED (and DIR/failed-SEED for
# a walk that failed), and go on after a failure: the traces of two builds
# (Linux, macOS, Windows) are compared by tests/sim-compare.sh.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
seed=$(date +%s) walks=1 keys=400 kind= shrinking=yes resize=1 disk=1 traces= editor=chezemax-sanitized
while getopts s:n:k:f:K:RDSP o; do
	case $o in s) seed=$OPTARG ;; n) walks=$OPTARG ;; k) keys=$OPTARG ;; f) kind=$OPTARG ;;
	           K) traces=$OPTARG ;; R) resize=0 ;; D) disk=0 ;; S) shrinking=no ;; P) editor=chezemax ;; *) exit 2 ;; esac
done
[ -n "${CHEZWEB_SIM_EDITOR:-}" ] || [ -x "./$editor" ] || { echo "make $editor first (make check-sim-editor does)"; exit 2; }
# $CHEZWEB_SIM_EDITOR: another program in the editor's place, for
# tests/sim-harness-check.sh (an editor that always fails)
editor_path=${CHEZWEB_SIM_EDITOR:-$root/$editor}
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-sim.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null || $cc -O2 tests/pty-keys.c -o "$work/pty"
$cc -O2 tests/sim-walk.c -o "$work/walk"
export ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=0:abort_on_error=1}
export UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1}
export LC_ALL=C.UTF-8 CHEZWEB_CHECK=1

# the checkpoints (tests/fuzz-editor.scm), compiled into the editor once, as
# a user's script: the same home as tests/fuzz-editor.sh
# A supplied mock editor never loads Scheme: give it disposable fixtures
# instead of compiling checkpoints or depending on an editor build.
if [ -n "${CHEZWEB_SIM_EDITOR:-}" ]; then
	template="$work/mock-home"
	mkdir -p "$template/.chezemax"
	: > "$template/.chezemax/chezemax.wasm"
	: > "$template/.chezemax/chezemax.cwasm"
else
	template="$root/build/fuzz-editor-home"
	if [ ! -s "$template/.chezemax/chezemax.cwasm" ] || [ chezemax.wasm -nt "$template/.chezemax/chezemax.wasm" ] ||
	   [ tests/fuzz-editor.scm -nt "$template/.chezemax/chezemax.wasm" ]; then
		echo "Compiling the checkpoints into the editor (a few minutes, once)"
		rm -rf "$template"; mkdir -p "$template/.chezemax/users"
		cp tests/fuzz-editor.scm "$template/.chezemax/users/fuzz.scm"
		HOME="$template" ./chezemax --compile-scripts > "$work/compile.txt" 2>&1 || { cat "$work/compile.txt"; exit 1; }
	fi
fi

# run the units of $2 on a fresh copy of $1/orig.KIND, with seed $3, in $4
run_once() {
	run=$4; rm -rf "$run"; mkdir -p "$run/home/.chezemax" "$run/tmp"
	cp "$template/.chezemax/chezemax.wasm" "$template/.chezemax/chezemax.cwasm" "$run/home/.chezemax/"
	k=$(cat "$1/kind"); cp "$1/orig.$k" "$run/t.$k"
	"$work/walk" bytes "$2" > "$run/keys"
	: > "$run/script"
	status=0
	(cd "$run" && HOME="$run/home" CHEZWEB_CHECK_FILE="$run/check.txt" CHEZWEB_SIM_KEYS="$run/keys" \
		CHEZWEB_SIM_SEED="$3" CHEZWEB_SIM_TRACE="$run/trace" CHEZWEB_SIM_RESIZE=$resize \
		CHEZWEB_SIM_DISK=$disk TMPDIR="$run/tmp" \
		"$work/pty" "$run/script" 300 "$run/screen" "$editor_path" "t.$k" > "$run/pty.txt" 2>&1) || status=$?
	echo "$status" > "$run/status"
}
# what broke, in a few words (empty: nothing), so that shrinking keeps a
# sequence that breaks the same way
failure_of() {
	r=$1
	if [ -s "$r/check.txt" ]; then sed -n '1s/^CHEZWEB_CHECK: \([^(]*\) (.*/\1/p' "$r/check.txt"
	elif grep -aq 'ERROR: AddressSanitizer' "$r/screen" "$r/pty.txt" 2>/dev/null; then
		grep -aoh 'ERROR: AddressSanitizer: [a-z-]*' "$r/screen" "$r/pty.txt" | head -1
	elif grep -aq 'runtime error:' "$r/screen" "$r/pty.txt" 2>/dev/null; then
		grep -aoh 'runtime error: [a-z ]*' "$r/screen" "$r/pty.txt" | head -1
	elif grep -aq '^msg (FUZZ [0-9]* BAD' "$r/trace" 2>/dev/null; then echo "a checkpoint: undo or redo did not give back the text"
	elif [ "$(cat "$r/status")" -ne 0 ]; then echo "the editor ended with status $(cat "$r/status")"
	elif ! grep -q '^end at' "$r/trace" 2>/dev/null; then echo "the run did not reach the end of its keys"
	fi
}
details_of() {
	r=$1
	if [ -s "$r/check.txt" ]; then cat "$r/check.txt"
	else sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$r/screen" "$r/pty.txt" | grep -a 'ERROR: AddressSanitizer\|runtime error:\|^ *#[0-9]* ' | head -20
		grep -a '^msg (FUZZ [0-9]* BAD' "$r/trace" 2>/dev/null | head -3
	fi
}
# run twice; say what broke, or that the two runs differ
run_units() {
	run_once "$1" "$2" "$3" "$1/run"
	why=$(failure_of "$1/run")
	if [ -n "$why" ]; then echo "$why"; return; fi
	# the second run in the same folder: messages name its path
	rm -rf "$1/first"; mv "$1/run" "$1/first"
	run_once "$1" "$2" "$3" "$1/run"
	why=$(failure_of "$1/run")
	if [ -n "$why" ]; then echo "only the second run: $why"; return; fi
	cmp -s "$1/first/trace" "$1/run/trace" || echo "not deterministic: the two runs differ (first/trace, run/trace)"
}
shrink() {
	dir=$1 want=$2 s=$3 units="$1/units"
	chunk=$(( $(wc -l < "$units") / 2 ))
	while [ "$chunk" -ge 1 ]; do
		i=0 removed=0
		while [ "$i" -lt "$(wc -l < "$units")" ]; do
			awk -v a="$i" -v n="$chunk" 'NR <= a || NR > a + n' "$units" > "$dir/trial"
			if [ -s "$dir/trial" ] && [ "$(run_units "$dir" "$dir/trial" "$s")" = "$want" ]; then
				cp "$dir/trial" "$units"; removed=1
			else i=$((i + chunk)); fi
		done
		[ "$removed" -eq 1 ] || chunk=$((chunk / 2))
	done
}

w=0 events=0 failures=0
while [ "$w" -lt "$walks" ]; do
	s=$((seed + w))
	dir="$work/walk-$s"; mkdir -p "$dir"
	if [ -n "$kind" ]; then k=$kind; else set -- md org scm txt; shift $((s % 4)); k=$1; fi
	echo "$k" > "$dir/kind"
	"$work/walk" file "$s" "$k" > "$dir/orig.$k"
	"$work/walk" units "$s" "$keys" > "$dir/units"
	why=$(run_units "$dir" "$dir/units" "$s")
	if [ -n "$traces" ]; then
		mkdir -p "$traces"
		t="$dir/run/trace"; [ -s "$dir/first/trace" ] && t="$dir/first/trace"
		cp "$t" "$traces/trace-$s" 2>/dev/null || : > "$traces/trace-$s"
		rm -f "$traces/failed-$s"
		if [ -n "$why" ]; then echo "$why" > "$traces/failed-$s"; echo "FAIL walk seed $s (.$k file): $why"; failures=$((failures + 1)); w=$((w + 1)); continue; fi
	fi
	if [ -n "$why" ]; then
		keep="$root/sim-editor-$s"
		echo "FAIL walk seed $s (.$k file): $why"
		details_of "$dir/run" | sed 's/^/  /' | head -12
		if [ "$shrinking" = yes ] && [ "${why#not deterministic}" = "$why" ]; then
			echo "shrinking (each try reruns the editor twice: some minutes)"
			shrink "$dir" "$why" "$s"
			run_units "$dir" "$dir/units" "$s" > /dev/null
			echo "shortest sequence that breaks ($(grep -c . "$dir/units") lines; CHECK is a checkpoint):"
			sed 's/^CHECK$/(checkpoint)/;s/^/  /' "$dir/units"
			echo "what breaks:"; details_of "$dir/run" | sed 's/^/  /' | head -12
		fi
		rm -rf "$keep"; cp -R "$dir" "$keep"
		echo "kept in sim-editor-$s/ (units: the keys in hex; orig.$k: the file; run/trace: what happened)"
		echo "replay: sh tests/sim-editor.sh -s $s -k $keys -f $k$( [ "$resize" = 0 ] && echo ' -R')$( [ "$disk" = 0 ] && echo ' -D')"
		exit 1
	fi
	n_idle=$(grep -c '^idle [3-9][0-9][0-9][0-9][0-9] ' "$dir/run/trace" || true)
	n_resize=$(grep -c '^resize ' "$dir/run/trace" || true)
	n_ok=$(grep -c '^msg (FUZZ [0-9]* OK' "$dir/run/trace" || true)
	n_save=$(grep -c '^save ' "$dir/run/trace" || true)
	n_fault=$(grep -c '^fault ' "$dir/run/trace" || true)
	n_other=$(grep -c '^other program' "$dir/run/trace" || true)
	n_asked=$(grep -c '^asked' "$dir/run/trace" || true)
	echo "ok   walk seed $s: $keys keys on a .$k file, $n_ok checkpoints OK, $n_idle pauses of 30 s or more, $n_resize resizes, $n_save saves, $n_fault faults of the disk, $n_other changes by another program, $n_asked questions; twice, the same trace"
	w=$((w + 1))
done
# with -K a failed walk does not stop the others, but the run still fails
if [ "$failures" -gt 0 ]; then
	echo "FAIL sim-editor: $failures of $walks walks failed (their traces and reasons are in $traces)"
	exit 1
fi
checks='under the sanitizers and CHEZWEB_CHECK'
if [ -n "${CHEZWEB_SIM_EDITOR:-}" ]; then
	checks='with the supplied test program'
elif [ "$editor" = chezemax ]; then
	checks='with CHEZWEB_CHECK, without sanitizers'
fi
echo "PASS sim-editor: $walks simulated walks of $keys keys, deterministic, $checks$( [ "$disk" = 1 ] && echo ', with faults of the disk')"
