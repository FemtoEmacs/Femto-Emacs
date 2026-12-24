#!/bin/sh
# Regression one-buffer-per-file (buffer.c, same_file; 24 December 2026):
# C-x C-f with another spelling of a file already open (its whole path: the
# prompt starts with the folder, so t.txt typed there is
# /the/folder/t.txt; ./t.txt; a symbolic link to it) goes to its buffer.
# It made a second buffer, t.txt0, of the same file: tests/sim-editor.sh,
# seed 7.  The keys come from a file (src/sim.c); its trace names the
# buffer of each key.  Disposable files.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-same.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null || $cc -O2 tests/pty-keys.c -o "$work/pty"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
mkdir -p "$work/home/.chezemax" "$work/files"
printf 'one file\n' > "$work/files/t.txt"
ln -s t.txt "$work/files/link.txt"

# C-x C-f SPELLING RET, then x: the buffer of the x
try() {
	printf '\030\006%s\rx' "$1" > "$work/keys"
	: > "$work/script"
	(cd "$work/files" && HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 \
		CHEZWEB_SIM_KEYS="$work/keys" CHEZWEB_SIM_RESIZE=0 CHEZWEB_SIM_TRACE="$work/trace" \
		"$work/pty" "$work/script" 60 "$work/screen" "$root/chezemax" t.txt > /dev/null 2>&1) ||
		fail "$1: the editor did not run to the end"
	last=$(grep '^key ' "$work/trace" | tail -1 | sed 's/.* //')
	[ "$last" = t.txt ] || fail "C-x C-f $1 went to buffer $last, not t.txt"
}
try "t.txt"
try "./t.txt"
try "link.txt"
# Regression save-as-asks (command.c, writefile; tests/sim-editor.sh, seed
# 98): C-x C-w over a file open in another buffer is refused; over a file
# not open, it asks (n: not written).  C-a C-k empties the prompt.
printf 'other\n' > "$work/files/other.txt"
printf '\030\006u.txt\rnew text\030\027\001\013t.txt\r\030\027\001\013other.txt\rn' > "$work/keys"
(cd "$work/files" && HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 \
	CHEZWEB_SIM_KEYS="$work/keys" CHEZWEB_SIM_RESIZE=0 CHEZWEB_SIM_TRACE="$work/trace" \
	"$work/pty" "$work/script" 60 "$work/screen" "$root/chezemax" t.txt > /dev/null 2>&1) ||
	fail "save-as-asks: the editor did not run to the end"
grep -q '^msg t.txt is open in buffer t.txt' "$work/trace" || fail 'save-as-asks: C-x C-w t.txt was not refused'
grep -q '^msg Not written' "$work/trace" || fail 'save-as-asks: C-x C-w other.txt did not ask, or wrote'
[ "$(cat "$work/files/t.txt")" = 'one file' ] || fail "save-as-asks: t.txt is now $(cat "$work/files/t.txt")"
[ "$(cat "$work/files/other.txt")" = 'other' ] || fail "save-as-asks: other.txt is now $(cat "$work/files/other.txt")"

echo "PASS one buffer per file: C-x C-f by its whole path, ./t.txt or a symbolic link goes to the buffer of t.txt; C-x C-w over a file open elsewhere is refused, over another file it asks"
