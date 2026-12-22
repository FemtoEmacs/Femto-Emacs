#!/bin/sh
# The normal-mode lesson, programmed-instruction/normal-mode.tutor, and the
# learning machine (tutor.scm, file-variables.scm), in a real terminal:
#   1. the lesson opens read-only (its -*- line); x changes nothing;
#      C-c C-c makes ~/normal-mode-practice-1.org, and again -2; the
#      practice files show none of the machine's #+ lines, so no answer;
#   2. each exercise, done with the keys the lesson teaches, then C-c C-c
#      and the question's answer: the frame is DONE and its explanation
#      shown; a wrong answer is refused; ? shows the answer; C-c C-n goes
#      to the next frame;
#   3. the lesson is as it was.
# Disposable home and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
lesson=programmed-instruction/normal-mode.tutor
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-tutorial.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
cp "$lesson" "$work/normal-mode.tutor"
fail() { [ -n "${KEEP:-}" ] && echo "$work"; echo "FAIL $1"; exit 1; }
run() { (cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 200 "$work/screen" "$root/chezemax" "$1") ||
         fail "the keys did not run to the end ($2)"; }
practice="$work/home/normal-mode-practice-1.org"

# 1. read-only; C-c C-c twice: two fresh practice files
cat > "$work/keys" <<K
await-screen [SAVE]
keys \\e:
wait 200
keys (call-with-output-file "state.out" (lambda (o) (write (list (fe-read-state (get-buffer-name)) (buffer-read-only?)) o)))\\r
await-file $work/state.out
keys xx
wait 300
keys ^C^C
await-file $practice
wait 500
keys ^Xb
wait 300
keys normal-mode.tuto\\r
wait 500
keys ^C^C
await-file $work/home/normal-mode-practice-2.org
wait 500
keys ^X^C
wait 500
K
run normal-mode.tutor 'opening the lesson'
[ "$(cat "$work/state.out")" = '(1 #t)' ] || fail "the lesson did not open read-only: $(cat "$work/state.out")"
cmp -s "$lesson" "$work/normal-mode.tutor" || fail 'x changed the read-only lesson'
# the lesson's real path: on macOS /var is /private/var
real=$(cd "$work" && pwd -P)
head -1 "$practice" | grep -q -F "# -*- tutor: $real/normal-mode.tutor -*-" || fail "the practice file does not name its lesson: $(head -1 "$practice")"
grep -q '^#+\(expect\|answer\|explain\)' "$practice" && fail 'the practice file shows the machine'"'"'s #+ lines'
cmp -s "$practice" "$work/home/normal-mode-practice-2.org" || fail 'the second practice file is not a fresh copy of the first'

# 2. the exercises from the bottom up (the lines added under an answer
#    move only the lines below); ANSWER: - none yet (the frame has more
#    exercises above), = check without a question, else the answer
at() {
  n=$(grep -n -x "    $1" "$practice" | head -1 | cut -d: -f1)
  [ -n "$n" ] || fail "the practice file has no exercise line: $1"
  echo "$n"
}
exercise() { printf '%s\t%s\t%s\n' "$(at "$1")" "$2" "$3"; }
{ exercise 'Teh quikc brwon fox jumped over over the lazy dog' 'lxpwcwquick^]wcwbrown^]3wdwA.^]' '='
  exercise 'keep DROP DROP keep' 'wveedx' 'y'
  exercise 'The end' 'A.^]oa new line^]' 'O'
  exercise 'indent me' '>>>><<' '4'
  exercise 'join these' 'J' '-'
  exercise 'hello World' '~w~' '-'
  exercise 'hat' 'rc' 'HELLO'
  exercise 'second line' 'ddp' 'yyp'
  exercise 'The colour is red.' '3wcwblue^]' 'Emacs'
  exercise 'xxThis xxline xxhas xxnoise.' '2xw.w.w.' 'two'
  exercise 'DELETE ME one' '3dd' '-'
  exercise 'Delete the extra extra word.' '3wdw' 'dd'
  exercise 'undo me' 'xxxuuu^R' '1'
  exercise 'Thhe cat sat on the matt.' 'lx$hx' 'Te'
} | sort -t "$(printf '\t')" -k1,1rn > "$work/exercises"
first=$(at 'Thhe cat sat on the matt.')
frame2=$(grep -n '^\* Frame 2:' "$practice" | cut -d: -f1)
answer1=$(grep -n -x 'Your answer:' "$practice" | head -1 | cut -d: -f1)
{ echo 'await-screen [SAVE]'
  echo 'keys ^]'
  echo 'wait 300'
  echo "keys ${first}G^C^C"
  echo 'await-screen Not yet: the exercise of frame 7'
  while IFS="$(printf '\t')" read -r line keys answer; do
    echo "keys ${line}G^"
    echo 'wait 200'
    echo "keys $keys"
    echo 'wait 300'
    case $answer in
      -) ;;
      =) echo 'keys ^C^C'; echo 'wait 400' ;;
      *) echo 'keys ^C^C'; echo 'wait 400'; echo "keys $answer\\r"; echo 'wait 400' ;;
    esac
  done < "$work/exercises"
  # frame 2, a question alone: wrong, then ?, then right; then C-c C-n
  echo "keys ${frame2}G"
  echo 'wait 200'
  echo 'keys ^C^C'
  echo 'wait 400'
  echo 'keys j\r'
  echo 'await-screen Not yet: "j" is not it'
  echo 'keys ^C^C'
  echo 'wait 400'
  echo 'keys ?\r'
  echo 'await-screen There it is'
  echo 'keys ^C^C'
  echo 'wait 400'
  echo 'keys k\r'
  echo 'await-screen Right! frame 2'
  echo "keys ${frame2}G^C^N"
  echo 'wait 300'
  echo 'keys \e:'
  echo 'wait 200'
  echo 'keys (call-with-output-file "next.out" (lambda (o) (write (buffer-substring (line-start (point)) (line-end (point))) o)))\r'
  echo "await-file $work/next.out"
  # frame 1, last (it is above all the others): the answer typed on the
  # line under "Your answer:", as a student would, counts without a question
  echo "keys ${answer1}Gono^]"
  echo 'wait 300'
  echo 'keys ^C^C'
  echo 'await-screen Right! frame 1'
  echo 'keys :w\r'
  echo 'wait 800'
  echo 'keys :q\r'
  echo 'wait 1000'
} > "$work/keys"
run "$practice" 'the exercises'
for frame in 1 2 7 8 9 10 11 12 13 14 15 16 21; do
  grep -q "^\* DONE Frame $frame:" "$practice" || fail "frame $frame: done and answered, but not DONE"
done
[ "$(grep -c '^\* DONE ' "$practice")" = 13 ] || fail "frames marked DONE that were not done: $(grep '^\* DONE ' "$practice")"
grep -q -x -F 'Your answer: k' "$practice" || fail 'frame 2: the right answer is not on its line'
grep -A1 -x -F 'Your answer: no' "$practice" | grep -q '^=> No\.' || fail 'frame 1: the answer typed under "Your answer:" did not move onto it'
grep -q -x -F '=> The answer: k.' "$practice" || fail 'frame 2: ? did not show the answer'
grep -q -x -F '=> Te: 2x deletes "hh", the character under the cursor' "$practice" || fail 'frame 7: the explanation is not shown'
grep -q -F '=> One.' "$practice" || fail 'frame 8: the explanation is not shown'
grep -q -F 'Frame 4' "$practice" && grep -q '^=> beta' "$practice" && fail 'frame 4, not answered, shows its explanation'
[ "$(cat "$work/next.out")" = '"* Frame 3: Counts"' ] || fail "C-c C-n did not go to the next frame: $(cat "$work/next.out")"
grep -q -x -F '    The quick brown fox jumped over the lazy dog.' "$practice" || fail 'frame 21: the review line'

# 3. the lesson stays as it was
cmp -s "$lesson" "$work/normal-mode.tutor" || fail 'the lesson changed'
echo "PASS the normal-mode lesson: read-only, fresh practice files without answers; exercises checked, questions asked and answered, wrong answers refused, ? shows the answer, C-c C-n goes on"
