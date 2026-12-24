#!/bin/sh
# Faults of the disk, as fixed tests (make check-disk-faults; 24 December
# 2026).  tests/sim-editor.sh found these with random faults; here
# $CHEZWEB_SIM_FAULTS fails chosen calls (src/sim.c), the keys come from a
# file, and the editor checks after every key and every save that a buffer
# not modified is its file and that a failed save left the old text or the
# new one (it aborts otherwise).  Disposable files, outside the temporary
# folder, so that backups are made.
#
#   short-read-keeps-file   the file is read short (a failing drive, or it
#                           shrank): nothing is kept as if it were the file;
#                           x and C-x C-s ask before writing over it; n.
#   failed-save-keeps-file  the first save fails at fsync, after the backup
#                           was linked; the second fails at a write.  The
#                           file keeps its text both times (the link made it
#                           a file of two names, saved in place, and cut
#                           short); the third save writes it, and the backup
#                           is the old text.
#   unread-file-asks        an error closing the file just read lost the
#                           record of the file: a save wrote over another
#                           program's text without asking.
#   revert-keeps-text       :e! (and M-x recover-file) deleted the text before
#                           reading the file; a short read left the buffer
#                           half full.  The text is put back.
#   autosave-says-why       a failed auto-save names the error it met, not
#                           what later calls left in errno.
#   in-place-restores       a file with another hard link is saved in
#                           place; a write fails in the middle: the old text
#                           is written back; the next save writes both names.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-disk.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null || $cc -O2 tests/pty-keys.c -o "$work/pty"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
orig='first line, ação
second line, 中文
'

# run NAME FAULTS KEYS: the editor on $work/NAME/files/t.txt
run() {
	d="$work/$1"
	mkdir -p "$d/home/.chezemax" "$d/tmp" "$d/files"
	[ -f "$d/files/t.txt" ] || printf '%s' "$orig" > "$d/files/t.txt"
	printf "$3" > "$d/keys"
	: > "$d/script"
	status=0
	(cd "$d/files" && HOME="$d/home" TMPDIR="$d/tmp" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 \
		CHEZWEB_CHECK_FILE="$d/check.txt" CHEZWEB_SIM_KEYS="$d/keys" CHEZWEB_SIM_SEED=1 \
		CHEZWEB_SIM_RESIZE=0 CHEZWEB_SIM_FAULTS="$2" CHEZWEB_SIM_TRACE="$d/trace" \
		"$work/pty" "$d/script" 60 "$d/screen" "$root/chezemax" t.txt > "$d/pty.txt" 2>&1) || status=$?
	[ -s "$d/check.txt" ] && fail "$1: $(cat "$d/check.txt")"
	[ "$status" -eq 0 ] || fail "$1: the editor ended with status $status"
	grep -q '^end at' "$d/trace" || fail "$1: the keys did not run to the end"
}
same() { printf '%s' "$2" > "$work/expected"; cmp -s "$1" "$work/expected" || fail "$3: $(basename "$1") is $(od -c "$1" | head -3)"; }

# short-read-keeps-file: x, C-x C-s, n
run short "fread:1" 'x\030\023n'
grep -q '^msg Could not read all of t.txt' "$work/short/trace" || fail 'short-read-keeps-file: no message'
grep -q '^msg Not saved' "$work/short/trace" || fail 'short-read-keeps-file: the save did not ask, or was not refused'
same "$work/short/files/t.txt" "$orig" 'short-read-keeps-file'

# failed-save-keeps-file: x at the start; three saves.  The first writes
# "x" and the rest (write 1, 2) and fails at fsync 1; the second fails at
# its first write (3); the third saves.
run failed "fsync:1 write:3" 'x\030\023\030\023\030\023'
[ "$(grep -c '^save failed' "$work/failed/trace")" -eq 2 ] || fail 'failed-save-keeps-file: two saves should have failed'
grep -q '^save done' "$work/failed/trace" || fail 'failed-save-keeps-file: the third save did not write'
same "$work/failed/files/t.txt" "x$orig" 'failed-save-keeps-file (the third save)'
backup=$(ls "$work/failed/home/.chezemax/backup/"*'.~1~' 2>/dev/null | head -1)
[ -n "$backup" ] || fail 'failed-save-keeps-file: no backup'
same "$backup" "$orig" 'failed-save-keeps-file (the backup)'

# in-place-restores: t.txt has a second name; the save goes in place and
# fails at its second write; the next save writes it
mkdir -p "$work/inplace/files"
printf '%s' "$orig" > "$work/inplace/files/t.txt"
ln "$work/inplace/files/t.txt" "$work/inplace/files/other.txt"
run inplace "write:2" 'x\030\023'
grep -q '^save failed' "$work/inplace/trace" || fail 'in-place-restores: the save should have failed'
same "$work/inplace/files/t.txt" "$orig" 'in-place-restores (after the failed save)'
same "$work/inplace/files/other.txt" "$orig" 'in-place-restores (the other name)'
run inplace "" 'y\030\023'
same "$work/inplace/files/t.txt" "y$orig" 'in-place-restores (the next save)'
same "$work/inplace/files/other.txt" "y$orig" 'in-place-restores (the other name, after the next save)'

# unread-file-asks: an error on closing the file just read (fclose 1) made
# the visit fail with the whole text kept and the file's record unknown; the
# other program rewrites the file before the second key; x and C-x C-s must
# ask (n: not saved), and the file keeps the other program's text
run unread "fclose:1 rewrite-before-key:2" 'x\030\023n'
grep -q '^asked' "$work/unread/trace" || fail 'unread-file-asks: the save did not ask'
same "$work/unread/files/t.txt" 'rewritten by another program, 0
' 'unread-file-asks'

# revert-keeps-text: :e! deleted the text and read the file again; when the
# read came short (fread 2: the first is the visit), the buffer was left
# half full (tests/sim-compare.sh, seed 14).  Now the text is put back: x
# typed before stays, and the size after is the file's and one byte.
run revert "fread:2" 'x\035:e!\r\007'
last=$(grep '^key ' "$work/revert/trace" | tail -1)
size=$(printf '%s' "$orig" | wc -c | tr -d ' ')
case "$last" in *" sz=$((size + 1)) "*) ;; *) fail "revert-keeps-text: after :e! read short, $last (the text was $((size + 1)) bytes)";; esac
grep -q '^key .* sz=0 ' "$work/revert/trace" && fail 'revert-keeps-text: the buffer was emptied'

# autosave-says-why: the auto-save after 300 keys fails at its write (a
# full disk); its message said the error that later calls left in errno
# ("File exists" on macOS, "Invalid argument" on Linux: tests/sim-compare.sh)
run autosave "write:1" "$(awk 'BEGIN { for (i = 0; i < 301; i++) printf "a" }')"
grep -q '^msg Auto-save failed (No space left on device)' "$work/autosave/trace" ||
	fail "autosave-says-why: $(grep '^msg Auto-save' "$work/autosave/trace" | head -1)"

echo "PASS faults of the disk: a short read keeps nothing as the file, and :e! read short puts the text back; failed saves keep it, by rename and in place; the backup is the old text; a file read with an error on closing still asks before a save writes over another program's text"
