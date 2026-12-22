#!/bin/sh
# Schemer walks long lists with loops, not recursion (schemer/prelude.scm,
# expand.scm, compiler.scm, link.scm).  Until December 2026 append with
# many lists, the code of a quoted list, strip and the linker's sort of
# names went one call deeper per element: Wasmtime's 512 KiB stack
# overflowed on a quoted list of 30000 numbers, on 5000 definitions, and
# on the editor's scripts with tests/scripts-cases.scm.  With the default
# stack, all of that must compile, and append must join 100000 lists.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/schemer-flat.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
fail() { echo "FAIL $1"; cat "$work/log" 2>/dev/null; exit 1; }
awk 'BEGIN { printf "(define big (quote ("; for (i = 0; i < 30000; i++) printf "%d ", i; print ")))"; print "(length big)" }' > "$work/list.scm"
"$root/schemer-compile" --source --strict "$work/list.scm" "$work/list.wasm" "$root" > "$work/log" 2>&1 ||
 fail 'a quoted list of 30000 elements did not compile'
awk 'BEGIN { for (i = 0; i < 5000; i++) printf "(define (f%d x) (+ x %d))\n", i, i; print "(f4999 1)" }' > "$work/defs.scm"
"$root/schemer-compile" --source --strict "$work/defs.scm" "$work/defs.wasm" "$root" > "$work/log" 2>&1 ||
 fail '5000 definitions did not compile'
result=$(CHEZEMAX_NO_INIT=1 ./chezemax --eval '(length (apply append (make-list 100000 (list 1 2))))' 2>&1 | tail -1)
[ "$result" = 200000 ] || fail "append of 100000 lists gave: $result"
echo "PASS Schemer keeps the stack flat: a 30000-element quoted list, 5000 definitions, append of 100000 lists"
