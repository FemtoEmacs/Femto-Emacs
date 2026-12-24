#!/bin/sh
# Normal mode's command line (compiled/scripts/normal.scm): :N :$ :w :q :q!
# :b :e :e! :sp :vsp :only :term, through a real terminal, on disposable
# files in a disposable home.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-ex.XXXXXX")
trap '[ -n "${KEEP:-}${CHEZWEB_NORMAL_EX_KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
printf 'one\n  two\nthree\nfour\n' > "$work/a.txt"
printf 'other file\n' > "$work/b.txt"
fail() { [ -n "${KEEP:-}${CHEZWEB_NORMAL_EX_KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
# Each probe compiles an M-: expression. Nine probes exceeded 150 s on
# a busy Intel Mac runner; keep every assertion and allow 300 s per session.
run() { (cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 SHELL=/bin/sh "$work/pty" "$work/keys" "${CHEZWEB_NORMAL_EX_TIMEOUT:-300}" "$work/screen" "$root/chezemax" "$@"); }
# PROBE TAG: writes TAG.out in $work: point, line, windows, buffer, modified
probe() { printf 'keys \\e:\nwait 200\nkeys (call-with-output-file "%s.out" (lambda (o) (write (list (point) (line-number (point)) (window-count) (get-buffer-name) (buffer-modified-p)) o)))\\r\nawait-file %s/%s.out\n' "$1" "$work" "$1"; }
# EXPECT TAG VALUE
expect() { [ "$(cat "$work/$1.out" 2>/dev/null)" = "$2" ] || { echo "$1: $(cat "$work/$1.out" 2>/dev/null), not $2"; fail "$3"; }; }

# 1. lines, :w, :e!, u, :e refusing, :b, :e FILE, windows
{ cat <<'K'
await-screen [SAVE]
keys ^]
wait 300
keys :2\r
wait 300
K
probe T1
cat <<'K'
keys :$\r
wait 300
K
probe T2
cat <<'K'
keys ggx
wait 300
keys :w\r
wait 500
keys x
wait 300
keys :e\r
await-screen E37: No write since last change
keys :e!\r
await-screen read again; u brings your changes back
K
probe T3
cat <<'K'
keys u
wait 300
K
probe T4
cat <<'K'
keys :zz\r
await-screen E492: Not an editor command: zz
keys :e b.txt\r
wait 500
K
probe T5
cat <<'K'
keys :b a.t\r
wait 300
K
probe T6
cat <<'K'
keys :b nothing\r
await-screen E94: No matching buffer for nothing
keys :sp\r
wait 300
K
probe T7
cat <<'K'
keys :q\r
wait 300
keys :vsp\r
wait 300
K
probe T8
cat <<'K'
keys :vsp\r
await-screen Vertically split panes do not accept further splits
keys :only\r
wait 300
K
probe T9
cat <<'K'
keys :q\r
await-screen E37: No write since last change
keys :q!\r
wait 1000
K
} > "$work/keys"
run a.txt || fail ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T1 '(6 2 1 "a.txt" #f)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T2 '(16 4 1 "a.txt" #f)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T3 '(0 1 1 "a.txt" #f)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T4 '(0 1 1 "a.txt" #t)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T5 '(0 1 1 "b.txt" #f)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T6 '(0 1 1 "a.txt" #t)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T7 '(0 1 2 "a.txt" #t)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T8 '(0 1 2 "a.txt" #t)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
expect T9 '(0 1 1 "a.txt" #t)' ':N :$ :w :e :e! :b :e FILE :sp :vsp :q :only'
[ "$(cat "$work/a.txt")" = "$(printf 'ne\n  two\nthree\nfour')" ] || fail ':w wrote, or :q! saved'
[ "$(cat "$work/b.txt")" = "other file" ] || fail 'b.txt changed'

# 2. :q quits when nothing is modified; :term opens a shell in a new window
{ cat <<'K'
await-screen [SAVE]
keys ^]
wait 300
keys :term\r
wait 1500
keys echo TERM-$((6*7))\r
await-screen TERM-42
keys ^Co
wait 300
K
probe T10
cat <<'K'
keys :only\r
wait 300
keys :q\r
await-screen terminal is still running
keys y
wait 1000
K
} > "$work/keys"
run b.txt || fail ':term and :q'
expect T10 '(0 1 2 "b.txt" #f)' ':term'
# 3. TAB completes commands, files and buffers; :w FILE saves as, and
# writes over another file only with :w!, and never over a file open in
# another buffer (vim's E139); backspace on : alone cancels
printf 'gamma\n' > "$work/scrap-complete.txt"
printf 'epsilon\n' > "$work/other.txt"
printf 'delta\n' > "$work/c.txt"
{ cat <<'K'
await-screen [SAVE]
keys ^]
wait 300
keys :sp\r
wait 300
keys :on\t\r
wait 300
keys :e scrap-c\t\r
wait 500
K
probe T11
cat <<'K'
keys :b c.t\t\r
wait 300
K
probe T12
cat <<'K'
keys :^?
wait 300
keys x
wait 300
keys :w saved-as.txt\r
await-screen "saved-as.txt" written
keys :w! scrap-complete.txt\r
await-screen E139: File is loaded in another buffer
keys :w other.txt\r
await-screen E13: File exists (add ! to override)
keys :w! other.txt\r
await-screen "other.txt" written
K
probe T13
cat <<'K'
keys :x end-of-buffer\r
wait 400
K
probe T14
cat <<'K'
keys :beginning-of-b\t\r
wait 400
K
probe T15
cat <<'K'
keys :toggle-\r
await-screen E464: Ambiguous use of user-defined command: toggle-
keys :q\r
wait 1000
K
} > "$work/keys"
run c.txt || fail 'TAB, :w FILE, :w! and backspace'
expect T11 '(0 1 1 "scrap-complete.t" #f)' ':on TAB and :e TAB'
expect T12 '(0 1 1 "c.txt" #f)' ':b TAB'
expect T13 '(0 1 1 "other.txt" #f)' ':w FILE and :w! FILE'
expect T14 '(5 2 1 "other.txt" #f)' ':x end-of-buffer'
expect T15 '(0 1 1 "other.txt" #f)' ':beginning-of-b TAB, an M-x command completed'
[ "$(cat "$work/saved-as.txt")" = elta ] || fail 'backspace on : did not cancel, or :w FILE did not write'
[ "$(cat "$work/other.txt")" = elta ] || fail ':w! FILE did not write over the file'
[ "$(cat "$work/scrap-complete.txt")" = gamma ] || fail ':w! wrote over a file open in another buffer'
[ "$(cat "$work/c.txt")" = delta ] || fail ':w FILE wrote the old file too'

echo "PASS normal mode's command line: :N :\$ :w :q :q! :b :e :e! :sp :vsp :only :term, TAB, :w FILE, backspace, M-x commands"
