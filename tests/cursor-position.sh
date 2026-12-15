#!/bin/sh
# C-x =: logical columns, tabs, UTF-8, wrapped lines and EOB.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-position.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/home"
${CC:-cc} -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
    ${CC:-cc} -O2 tests/pty-keys.c -o "$work/pty"
run() {
    name=$1 expected=$2
    { printf 'await-screen [SAVE]\n'; cat; printf 'keys ^X=\nawait-screen %s\nkeys ^X^C\n' "$expected"; } > "$work/keys"
    HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 \
        "$work/pty" "$work/keys" 30 "$work/$name.screen" "$root/chezemax" "$work/$name.txt"
    echo "PASS $name: $expected"
}
printf 'abc\n' > "$work/ascii.txt"
run ascii 'Column = 2  Point = 2/' <<'KEYS'
keys ^F^F
KEYS
printf 'a\t中éx\n' > "$work/unicode.txt"
run unicode 'Column = 11  Point = 8/' <<'KEYS'
keys ^F^F^F^F
KEYS
awk 'BEGIN {for(i=0;i<200;i++)printf "a";printf "\n"}' > "$work/wrapped.txt"
run wrapped 'Column = 200  Point = 200/' <<'KEYS'
keys \exmove-end-of-line\r
KEYS
printf 'abc' > "$work/eob.txt"
run eob '[EOB] Line = 1/1  Column = 3' <<'KEYS'
keys \e>
KEYS
: > "$work/empty.txt"
run empty '[EOB] Line = 1/1  Column = 0' <<'KEYS'
KEYS
