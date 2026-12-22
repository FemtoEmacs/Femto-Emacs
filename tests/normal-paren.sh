#!/bin/sh
# Normal mode's % and the paren highlight (command.c, match_parens).  In
# normal mode the cursor is on a character, as in Vim: % from "(define"
# lands on its closing paren, and the highlight shows that pair, never the
# pair of the paren before the cursor (as Emacs's show-paren does).  A
# Korean comment follows the parens: offsets are bytes.  Disposable home,
# file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-paren.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
printf '(define (fib n)\n  (if (< n 2) 1\n      (+ (fib (- n 2))\n         (fib (- n 1)) )))      ; \354\235\264\354\203\201\354\210\234\n\n(time (fib 40))\n' > "$work/t.scm"
# (define is at 0; its ) at 80; the ) before it, at 79, closes (if at 18;
# 81 is a space.  Each check: point, the highlighted paren, its match.
probe='keys \e:
wait 200
keys (list (quote P) (point) (fe-paren-highlight 0) (fe-paren-highlight 1))\r'
cat > "$work/keys" <<KEYS
await-screen [SAVE]
keys ^]
wait 300
keys %
wait 300
$probe
await-screen (P 80 80 0)
keys h
wait 300
$probe
await-screen (P 79 79 18)
keys ll
wait 300
$probe
await-screen (P 81 -1 -1)
keys %
wait 300
keys ^]
wait 300
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 30 "$work/screen" "$root/chezemax" t.scm) ||
 { grep -ao '(P [-0-9 ]*)' "$work/screen" | tail -3; echo "FAIL normal mode: % and the paren highlight"; exit 1; }
echo "PASS normal mode: % lands on the matching paren, and the highlight shows the pair under the cursor"
