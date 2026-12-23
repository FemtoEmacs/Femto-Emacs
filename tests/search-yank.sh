#!/bin/sh
# Regression search-yank: C-y in the search prompt (C-s) adds what C-y
# pastes to the search string, as in Emacs's isearch.  Before, C-y ended
# the search and pasted into the text.  Disposable home, file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-search-yank.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
printf 'beta one\nalpha\nbeta two\n' > "$work/t.txt"
cp "$work/t.txt" "$work/before.txt"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
# M-w copies "beta"; C-s C-y searches for it (the match at the start);
# C-s again goes to the second one, line 3, after its "beta"
cat > "$work/keys" <<K
await-screen [SAVE]
keys ^@\\ef\\ew^G
wait 300
keys ^S^Y
wait 400
keys ^S
wait 300
keys \\r
wait 300
keys \\e:
wait 200
keys (call-with-output-file "p.out" (lambda (o) (write (list (point) (line-number (point)) (buffer-modified-p)) o)))\\r
await-file $work/p.out
keys ^X^C
wait 500
K
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 30 "$work/screen" "$root/chezemax" t.txt) ||
 fail 'the keys did not run to the end (C-y did not reach the search string?)'
[ "$(cat "$work/p.out")" = '(19 3 #f)' ] || fail "C-s C-y C-s: $(cat "$work/p.out"), not after the second beta (19 3 #f)"
cmp -s "$work/t.txt" "$work/before.txt" || fail 'C-y pasted into the text'
echo "PASS C-y in a search adds what C-y pastes to the search string, not to the text"
