#!/bin/sh
# Normal mode (compiled/scripts/normal.scm): C-] enters it, and the keys of
# Neovim's normal mode edit, through a real terminal.  x, dw, u, C-r, dd,
# p, a count, the dot, A and o (which return to Emacs mode to type), C-]
# back.  On the help page C-] gives the copy-only vim-mode, never editing.
# Disposable home, file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-normal.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
printf 'alpha beta\nsecond line\nthird line\nfour five six\n' > "$work/text.txt"
fail() { echo "FAIL $1"; od -c "$work/text.txt" | head -20; exit 1; }

# 1. editing: each wait lets one key's change finish before the next
cat > "$work/keys" <<'KEYS'
await-screen [SAVE]
keys ^]
wait 300
keys x
wait 200
keys dw
wait 200
keys u
wait 200
keys ^R
wait 200
keys u
wait 200
keys j
wait 200
keys dd
wait 200
keys p
wait 200
keys j
wait 200
keys 2x
wait 200
keys .
wait 200
keys gg
wait 200
keys A
wait 200
keys !^]
wait 200
keys onew^]
wait 300
keys ^X^S
wait 500
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 60 "$work/screen" "$root/chezemax" text.txt)
expected=$(printf 'lpha beta!\nnew\nthird line\nsecond line\n five six')
[ "$(cat "$work/text.txt")" = "$expected" ] || fail 'normal-mode editing'
grep -q 'NORMAL' "$work/screen" || fail 'the mode line did not show NORMAL'

# 2. operators with counts and motions, r, J, cw, ~, >>, visual d
printf 'one two three four\nalpha\nbeta\ngamma\n  indented\nx y\n' > "$work/text.txt"
cat > "$work/keys" <<'KEYS'
await-screen [SAVE]
keys ^]
wait 300
keys d2w
wait 200
keys rX
wait 200
keys j
wait 200
keys J
wait 200
keys j
wait 200
keys 0cwdelta^]
wait 300
keys 0~
wait 200
keys j
wait 200
keys >>
wait 200
keys j
wait 200
keys 0vld
wait 300
keys ^X^S
wait 500
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 60 "$work/screen" "$root/chezemax" text.txt)
expected=$(printf 'Xhree four\nalpha beta\nDelta\n      indented\ny')
[ "$(cat "$work/text.txt")" = "$expected" ] || fail 'operators, r, J, cw, ~, >> and visual d'

# 3. the help page: C-] gives the copy-only vim-mode; x and dd change nothing
cat > "$work/keys" <<'KEYS'
await-screen [SAVE]
keys ^H
wait 500
keys ^]
wait 300
keys xdd
wait 300
keys \e:
wait 200
keys (begin (write (list (quote HELP-CHECK) (help-page-p) (vim-tag (get-buffer-name)) (= 1 (fe-buffer-modified)))) (newline) #t)\r
await-screen (HELP-CHECK #t " VIM" #f)
keys i
wait 300
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 60 "$work/screen" "$root/chezemax" text.txt) ||
 { tail -c 3000 "$work/screen"; fail 'the help page in vim-mode'; }
echo "PASS normal mode: x dw u C-r dd p 2x . A o d2w r J cw ~ >> v-d and C-] edit; the help page stays copy-only"
