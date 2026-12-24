#!/bin/sh
# Differential testing (24 December 2026): the traces of the same seeds,
# kept by two builds of Chezweb (sh tests/sim-editor.sh -K DIR; make
# sim-traces keeps them in build/traces-SYSTEM), must be the same.  The
# builds share the C core and the compiled Scheme; what differs is the
# system under them (the terminal, the file system, the C library), and a
# difference in a trace is a bug in one of them, or a difference the
# systems are allowed to have.
#
# Before comparing, what is allowed to differ is made the same: the
# folder of the walk in messages (/tmp/... on Linux, /private/var/folders/...
# on macOS, /cygdrive/... on Windows), also inside the names of auto-save
# files (#!tmp!...!walk-1!run!t.org#), and the C library's words for an
# error where they differ (glibc's "Invalid cross-device link" is macOS's
# "Cross-device link").
#
#   sh tests/sim-compare.sh DIR-A DIR-B
set -eu
# Fuzz messages can contain raw filename bytes that are not valid UTF-8.
# Normalize the ASCII path/error syntax bytewise, without discarding bytes.
LC_ALL=C
export LC_ALL
[ $# -eq 2 ] || { echo 'usage: sh tests/sim-compare.sh DIR-A DIR-B'; exit 2; }
a=$1 b=$2
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-compare.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
normal() {
	sed -e 's|[^ "]*/walk-[0-9][0-9]*/run|RUN|g' -e 's|#![^ #]*!walk-[0-9][0-9]*!run!|#!RUN!|g' \
	    -e 's|Invalid cross-device link|Cross-device link|g' "$1"
}
same=0 differ=0 missing=0
for ta in "$a"/trace-*; do
	[ -e "$ta" ] || { echo "no traces in $a"; exit 2; }
	s=${ta##*/trace-}
	tb="$b/trace-$s"
	if [ ! -e "$tb" ]; then missing=$((missing + 1)); continue; fi
	normal "$ta" > "$work/a"; normal "$tb" > "$work/b"
	if cmp -s "$work/a" "$work/b"; then same=$((same + 1)); continue; fi
	differ=$((differ + 1))
	line=$(cmp "$work/a" "$work/b" 2>/dev/null | sed -n 's/.* line \([0-9]*\)$/\1/p')
	echo "DIFFER seed $s, from line $line:"
	echo "  $(basename "$a"): $(sed -n "${line}p" "$work/a")"
	echo "  $(basename "$b"): $(sed -n "${line}p" "$work/b")"
	echo "  the line before: $(sed -n "$((line - 1))p" "$work/a")"
	for f in "$a/failed-$s" "$b/failed-$s"; do [ -e "$f" ] && echo "  $(basename "$(dirname "$f")") failed: $(cat "$f")"; done
done
# the other way: a trace B has that A lacks
for tb in "$b"/trace-*; do
	[ -e "$tb" ] || continue
	[ -e "$a/trace-${tb##*/trace-}" ] || missing=$((missing + 1))
done
# a walk that failed on either system: its trace stops where it failed, and
# two traces that stop at the same place are not a pass
failed=0
for f in "$a"/failed-* "$b"/failed-*; do
	[ -e "$f" ] || continue
	failed=$((failed + 1))
	echo "FAILED WALK $(basename "$(dirname "$f")") seed ${f##*/failed-}: $(cat "$f")"
done
echo "$same seeds the same, $differ different, $missing missing on one side, $failed walks failed"
# success only when every seed is on both sides, the same, and no walk failed
[ "$differ" -eq 0 ] && [ "$missing" -eq 0 ] && [ "$failed" -eq 0 ] && [ "$same" -gt 0 ]
