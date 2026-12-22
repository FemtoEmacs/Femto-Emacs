#!/bin/sh
# The backdoor keeps every recording (src/backdoor.c).  Opened and closed
# twice in one session, it leaves two files in ~/.chezemax/recordings,
# each with its own keys from "backdoor opened" to "backdoor closed";
# ~/.chezemax/backdoor.txt is the latest of them.  A human test in stages
# opens the backdoor once a stage and needs them all.  Disposable home,
# file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-backdoor-rec.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
awk 'BEGIN { for (i = 1; i <= 20; i++) print "linha " i }' > "$work/text.txt"
dir="$work/home/.chezemax/recordings"
fail() { echo "FAIL $1"; ls -l "$dir" 2>/dev/null; exit 1; }
# Two openings in one second share a stamp: the second gets -2, so the
# wait between them only keeps the keys apart.
cat > "$work/keys" <<'KEYS'
await-screen [SAVE]
keys \exbackdoor-claude\r
wait 300
keys ^N^N
wait 300
keys \exbackdoor-claude\r
wait 300
keys \exbackdoor-claude\r
wait 300
keys ^P
wait 300
keys \exbackdoor-claude\r
wait 1500
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 40 "$work/screen" "$root/chezemax" text.txt)
[ -d "$dir" ] || fail 'no ~/.chezemax/recordings'
set -- "$dir"/backdoor-*.txt
[ $# -eq 2 ] && [ -f "$1" ] && [ -f "$2" ] || fail "expected two recordings, found $#"
for f in "$1" "$2"; do
	grep -q '^backdoor opened for Claude' "$f" && grep -q '^backdoor closed' "$f" ||
		fail "$f does not run from opening to closing"
done
first=$(ls -tr "$dir"/backdoor-*.txt | head -1)
last=$(ls -tr "$dir"/backdoor-*.txt | tail -1)
grep -q ' C-n ' "$first" && ! grep -q ' C-p ' "$first" || fail 'the first recording lost its keys'
grep -q ' C-p ' "$last" && ! grep -q ' C-n ' "$last" || fail 'the second recording has the wrong keys'
cmp -s "$last" "$work/home/.chezemax/backdoor.txt" || fail 'backdoor.txt is not the latest recording'
echo "PASS backdoor recordings: one file per opening, none overwritten"
