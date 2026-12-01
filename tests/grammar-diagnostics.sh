#!/bin/sh
# Compile the real reader and renderer; optionally exercise a real parser.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-grammar-diag.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
sh tools/build-program.sh "$work/diagnostics.wasm" compiled/bridge.scm compiled/editor-functions.scm \
 compiled/system.scm compiled/syntax.scm compiled/compat.scm compiled/editor.scm \
 $(cat compiled/scripts/ORDER) compiled/eval-compiled.scm tests/scripts-compiled.scm tests/grammar-diagnostics.scm
CHEZEMAX_REPORT="$work/report" CHEZEMAX_PROGRAM="$work/diagnostics.wasm" CHEZEMAX_NO_INIT=1 \
 ./chezemax --test event key "C-c 9" > "$work/out" 2>&1 || { cat "$work/out"; exit 1; }
cat "$work/report"
expected=14
if [ -z "${LINKGRAM_PROGRAM:-}" ]; then
 expected=13
 grep -q '^"actual Link Grammar protocol" skipped$' "$work/report"
 echo 'SKIP actual parser connection: set LINKGRAM_PROGRAM to build/linkgram-rasp to test it'
fi
test "$(grep -c ' #t$' "$work/report")" = "$expected"
echo 'PASS grammar diagnostics: compiled reader and result display'
