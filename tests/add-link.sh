#!/bin/sh
# C-x a, add link (29 December 2026): the rules that would make Link Grammar
# accept the sentence under the cursor, one chosen by its number.  A stand-in
# linkgram-rasp answers as the real one does and keeps what it is asked; with
# LINKGRAM_FOLDER, the real one too, its rules in a disposable file.
# Disposable home, files and PTY.
set -u
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-add-link.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null || $cc -O2 tests/pty-keys.c -o "$work/pty" || exit 1
failed=0
session() { # KEYS FILE
	(cd "$work" && HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/$1" 60 "$work/$1.screen" "$root/chezemax" "$2") ||
		{ echo "FAIL session $1"; failed=1; }
}
screen() { sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/$1.screen"; }
shows() { if screen "$1" | grep -aqF -- "$2"; then echo "PASS C-x a: $3"; else echo "FAIL C-x a: $3 ($2)"; failed=1; fi; }
same() { if [ "$2" = "$3" ]; then echo "PASS C-x a: $1"; else echo "FAIL C-x a: $1: wanted $2, got $3"; failed=1; fi; }

mkdir -p "$work/home/.chezemax" "$work/linkgram/build"
echo "$work/linkgram" > "$work/home/.chezemax/linkgram-folder"
cat > "$work/linkgram/build/linkgram-rasp" <<'EOF'
#!/bin/sh
here=$(dirname "$0")
case ${1:-} in
 --version) echo 'Link Grammar L-9.9 (stand-in)' ;;
 --suggest) cat > "$here/asked"
  case $(cat "$here/asked") in
   'The odd one'*) echo '(|link-rules| |accepted|)' ;;
   'The old one'*) echo '(|The| |old| |one|) 0 ; ()' ;;
   'The bad one'*) echo 'a warning' >&2; echo 'linkgram: no space left' >&2; exit 1 ;;
   *) if [ -s "$here/added" ]; then echo '(|link-rules| |added|)'; else echo '(|link-rules| |rejected|)'; fi
    echo '(|link-rule| |"reduce to" like "fall to": a verb| (|It reduces to this.|) () |(like "a verb" (("reduce" "fall")) :before "to")|)'
    if [ ! -s "$here/added" ]; then
     echo '(|link-rule| |"reduce" like "fall": a verb| (|It reduces.|) (|The drug reduces.|) |(like "a verb" (("reduce" "fall")))|)'
     printf '%s\n' '(|link-rule| |This sentence only| () () |(sentence "He said \\"it\\" \| that.")|)'
    fi ;;
  esac ;;
 --add-rule) cat > "$here/added"; echo '(|rule-added| |x| |y|)' ;;
 --remove-rule) cat > "$here/removed"; : > "$here/added"; echo '(|rule-removed| |x| |y|)' ;;
 *) cat > /dev/null ;;
esac
EOF
chmod +x "$work/linkgram/build/linkgram-rasp"
b="$work/linkgram/build"
printf 'First one here. The percentage\nreduces to less than 5%%.\n\nThe odd one.\n\nThe old one.\n\nThe bad one.\n' > "$work/a.md"
cp "$work/a.md" "$work/a.before"

# the checker off, or RASP on: it says so and asks nothing
cat > "$work/k1" <<'EOF'
await-screen [SAVE]
resize 40 100
keys ^Xa
await-screen C-x a: the grammar checker is off
keys ^X^C
wait 300
EOF
session k1 a.md
shows k1 'C-x a: the grammar checker is off' 'says that the checker is off'

# the list; q adds nothing; a wrong key only reminds
cat > "$work/k2" <<'EOF'
await-screen [SAVE]
resize 40 100
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-9.9 on
keys \e<^N^Xa
await-screen would make this sentence acceptable
wait 300
keys 7
await-screen Type a number from 1 to 3, or q
keys q
await-screen No rule added
keys ^X^C
wait 300
EOF
session k2 a.md
same 'the sentence asked about, on one line' 'The percentage reduces to less than 5%.' "$(cat "$b/asked")"
for want in '1  "reduce to" like "fall to": a verb' 'it would also accept: It reduces to this.' 'WRONG, but it would accept: The drug reduces.' '3  This sentence only'; do
	shows k2 "$want" "the page shows $want"; done
if [ -e "$b/added" ]; then echo 'FAIL C-x a: q added a rule'; failed=1; else echo 'PASS C-x a: q adds nothing'; fi

# a number adds that rule, exactly as offered; there again, it takes it away
cat > "$work/k3" <<'EOF'
await-screen [SAVE]
resize 40 100
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-9.9 on
keys \e<^N^Xa
await-screen would make this sentence acceptable
wait 300
keys 1
await-screen Rule added:
wait 300
keys ^Xa
await-screen Rules you added that make
wait 300
keys 1
await-screen Rule taken away:
keys ^X^C
wait 300
EOF
session k3 a.md
same 'the rule taken away is the one added' '(like "a verb" (("reduce" "fall")) :before "to")' "$(cat "$b/removed" 2>/dev/null)"

# RET on the third rule: quotes and bars come through; then the other answers
rm -f "$b/added" "$b/removed"
cat > "$work/k4" <<'EOF'
await-screen [SAVE]
resize 40 100
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-9.9 on
keys \e<^N^Xa
await-screen would make this sentence acceptable
wait 300
keys \e>^P\r
await-screen Rule added:
wait 300
keys \e<^N^N^Xa
await-screen no sentence here
keys ^N^Xa
await-screen already accepts this sentence
keys ^N^N^Xa
await-screen needs linkgram L-2.17j
keys ^N^N^Xa
await-screen failed: linkgram: no space left
keys ^X^C
wait 300
EOF
session k4 a.md
same 'RET chooses the rule under the cursor' '(sentence "He said \"it\" | that.")' "$(cat "$b/added" 2>/dev/null)"
if cmp -s "$work/a.md" "$work/a.before"; then echo 'PASS C-x a: the text is not changed'; else echo 'FAIL C-x a: the text was changed'; failed=1; fi

if [ -n "${LINKGRAM_FOLDER:-}" ]; then
	echo "$LINKGRAM_FOLDER" > "$work/home/.chezemax/linkgram-folder"
	LINKGRAM_RULES="$work/rules.lisp"; export LINKGRAM_RULES
	printf 'The percentage reduces by 5%%.\n' > "$work/real.md"
	cat > "$work/k5" <<'EOF'
await-screen [SAVE]
resize 60 100
keys \extoggle-linkgrammar\r
await-screen C-x g checks
keys ^Xg
await-screen C-x a offers rules
wait 300
keys q
wait 300
keys ^Xa
await-screen would make this sentence acceptable
wait 300
keys 1
await-screen Rule added:
wait 300
keys ^Xg
await-screen Accepted by a rule you added
wait 300
keys q
wait 300
keys ^X^C
wait 300
EOF
	session k5 real.md
	shows k5 '"reduce by" like "fall by"' 'real linkgram: the rule offered'
	shows k5 'Link Grammar accepts them all' 'real linkgram: accepted at the next check'
	same 'real linkgram: one rule in its file' 1 "$(grep -c '^(like' "$LINKGRAM_RULES")"
fi
exit $failed
