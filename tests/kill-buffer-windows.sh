#!/bin/sh
# Regression kill-buffer-in-two-windows (buffer.c, delete_buffer; 24
# December 2026): a buffer killed while another window shows it.  Only the
# selected window was moved to another buffer; the other kept the freed
# one, and C-x 1 read it (heap-use-after-free under AddressSanitizer:
# tests/sim-editor.sh, seed 7, through C-x C-v).  Here C-x 2, C-x k, C-x 1,
# then typing, in the editor built with the sanitizers and CHEZWEB_CHECK=1;
# and the same through C-x C-v in a split window.  The keys come from a file
# (src/sim.c).  Disposable files.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
[ -x ./chezemax-sanitized ] || { echo 'make chezemax-sanitized first (make check-kill-buffer-windows does)'; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-kill.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null || $cc -O2 tests/pty-keys.c -o "$work/pty"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
export ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=0:abort_on_error=1}
mkdir -p "$work/home/.chezemax" "$work/files"

# NAME KEYS: the keys on a fresh t.txt; the run must end, and the last key
# go to a buffer
try() {
	printf 'two windows\n' > "$work/files/t.txt"
	printf "$2" > "$work/keys"
	: > "$work/script"; rm -f "$work/check.txt"
	status=0
	(cd "$work/files" && HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 CHEZWEB_CHECK=1 \
		CHEZWEB_CHECK_FILE="$work/check.txt" CHEZWEB_SIM_KEYS="$work/keys" CHEZWEB_SIM_RESIZE=0 \
		CHEZWEB_SIM_TRACE="$work/trace" \
		"$work/pty" "$work/script" 120 "$work/screen" "$root/chezemax-sanitized" t.txt > "$work/pty.txt" 2>&1) || status=$?
	grep -aq 'AddressSanitizer' "$work/screen" "$work/pty.txt" &&
		fail "$1: $(grep -aoh 'AddressSanitizer: [a-z-]*' "$work/screen" "$work/pty.txt" | head -1)"
	[ -s "$work/check.txt" ] && fail "$1: $(cat "$work/check.txt")"
	[ "$status" -eq 0 ] || fail "$1: the editor ended with status $status"
	grep -q '^end at' "$work/trace" || fail "$1: the keys did not run to the end"
}
try 'C-x 2, C-x k, C-x 1' '\0302\030k\0301x'
try 'C-x 2, C-x C-v RET, C-x 1' '\0302\030\026\r\0301x'
echo "PASS kill-buffer-in-two-windows: C-x k and C-x C-v with the buffer in two windows, then C-x 1, under the sanitizers"
