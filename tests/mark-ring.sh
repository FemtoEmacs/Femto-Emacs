#!/bin/sh
# The mark ring and C-u (emacs-keys.scm, normal.scm): M-> M-g C-s leave
# their starting place in the buffer's ring; C-u C-SPC goes back, again
# further back; C-u KEY repeats KEY, C-u 3 KEY three times, as one undo.
# In normal mode, G and gg are jumps too: C-o goes back, `` and back.
# Disposable home, file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-ring.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
i=1; while [ $i -le 50 ]; do echo "line $i"; i=$((i + 1)); done > "$work/t.txt"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
# PROBE TAG: the line and column, in $work/TAG.out
probe() { printf 'keys \\e:\nwait 200\nkeys (call-with-output-file "%s.out" (lambda (o) (write (list (line-number (point)) (- (point) (line-start (point)))) o)))\\r\nawait-file %s/%s.out\n' "$1" "$work" "$1"; }
expect() { [ "$(cat "$work/$1.out" 2>/dev/null)" = "$2" ] || fail "$3: $1 is $(cat "$work/$1.out" 2>/dev/null), not $2"; }

{ cat <<'K'
await-screen [SAVE]
keys \e>
wait 300
keys ^U^@
wait 300
K
probe A
cat <<'K'
keys \eg
wait 200
keys 20\r
wait 300
keys ^Sline 40\r
wait 300
K
probe B
cat <<'K'
keys ^U^@
wait 300
K
probe C
cat <<'K'
keys ^U^@
wait 300
K
probe D
cat <<'K'
keys ^U3^N
wait 300
K
probe E
cat <<'K'
keys ^U3z
wait 300
keys ^Uy
wait 300
keys ^_
wait 300
K
probe F
cat <<'K'
keys ^]
wait 300
keys 30G
wait 300
keys gg
wait 300
keys ^O
wait 300
K
probe G
cat <<'K'
keys ``
wait 300
K
probe H
cat <<'K'
keys ``
wait 300
K
probe I
# Regression mark-ring-moves-with-text (tests/sim-editor.sh, seed 1): a
# place in the ring moves when text is inserted before it, so C-u C-SPC
# lands after the é, never between its two bytes
cat <<'K'
keys ^]
wait 300
keys \e<
wait 300
keys é
wait 200
keys ^@
wait 200
keys ^B
wait 200
keys x
wait 200
keys ^U^@
wait 300
K
probe J
cat <<'K'
keys \e:
wait 200
keys (call-with-output-file "text.out" (lambda (o) (write (buffer-substring (point-of-line 4) (line-end (point-of-line 4))) o)))\r
await-file TEXTFILE
keys ^X^C
wait 300
keys y
wait 300
K
} | sed "s|TEXTFILE|$work/text.out|" > "$work/keys"
# Slow macOS Intel runners need extra time for this multi-probe session.
# The assertions and keys stay identical; this is the overall PTY deadline.
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 240 "$work/screen" "$root/chezemax" t.txt) ||
 fail 'the keys did not run to the end'
expect A '(1 0)' 'C-u C-SPC after M->'
expect B '(40 7)' 'M-g 20, C-s line 40'
expect C '(20 0)' 'C-u C-SPC after C-s'
expect D '(1 0)' 'C-u C-SPC again, further back'
expect E '(4 0)' 'C-u 3 C-n'
expect F '(4 3)' 'C-u 3 z, C-u y, C-/ (one undo for C-u y)'
expect G '(30 0)' 'normal mode: 30G gg C-o'
expect H '(1 0)' '`` back'
expect I '(30 0)' '`` again'
expect J '(1 3)' 'C-u C-SPC after text inserted before the place (mark-ring-moves-with-text)'
[ "$(cat "$work/text.out")" = '"zzzline 4"' ] || fail "C-u 3 z: $(cat "$work/text.out")"
echo "PASS the mark ring: M-> M-g C-s, C-u C-SPC back and further back; C-u 3 C-n, C-u 3 z as one undo; normal mode's C-o and \`\`; the places move with the text"
