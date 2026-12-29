#!/bin/sh
# grammar.sh -- the grammar checker, step 1 (compiled/scripts/grammar.scm,
# 29 November 2026): M-x toggle-grammar, C-x m (mark the sentence), C-x l
# (record the sentences of the region as correct).  Off, the keys only say
# how to turn it on, and nothing is written.  RASP's splitter is played by
# a stand-in (a ^ and a space before each sentence, nothing else changed,
# as rasp/bin/ARCH/sentence -h does); with RASP_FOLDER=.../sbcl-rasp the
# real one is tried too.  Disposable home, files and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-grammar.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
	$cc -O2 tests/pty-keys.c -o "$work/pty"
failed=0
check() {   # check WHAT EXPECTED GOT
	if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1"; echo "  expected: $2"; echo "  got:      $3"; failed=1; fi
}
# the sentences recorded, without the dates
recorded() { sed -n 's/^(sentence \("[^"]*"\).*/\1/p' "$1/.chezemax/rasp-correct.scm" 2>/dev/null | tr '\n' '|'; }
# a session: HOME KEYS-FILE TEXT-FILE
session() {
	(cd "$work"; HOME="$1" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$2" 60 "$2.screen" "$root/chezemax" "$3") > /dev/null 2>&1 || true
}
screen_has() { sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$1" | grep -aq -- "$2"; }

printf 'The authors (Smith et al. 2020) used Fig. 2 to show it. These tools helps me\nwrite! Is it true? Yes.\n\n- A list item, with a sentence. And another.\n' > "$work/text.md"

# 1. off: the keys say how to turn it on; nothing is written
mkdir -p "$work/off/.chezemax"
cat > "$work/k1" <<'EOF'
await-screen [SAVE]
keys ^Xm
await-screen toggle-grammar turns it on
keys ^@^E^Xl
wait 300
keys ^X^C
wait 300
EOF
session "$work/off" "$work/k1" text.md
if screen_has "$work/k1.screen" 'x m: the grammar checker is off'; then echo "PASS off: C-x m says how to turn it on"; else echo "FAIL off: C-x m"; failed=1; fi
if [ -e "$work/off/.chezemax/rasp-correct.scm" ]; then echo "FAIL off: C-x l wrote a file"; failed=1; else echo "PASS off: C-x l writes nothing"; fi

# 2. RASP not found: toggle-grammar says where to get it, and stays off
mkdir -p "$work/none/.chezemax"
echo "$work/no-such-folder" > "$work/none/.chezemax/rasp-folder"
cat > "$work/k2" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen Grammar checking: LinkGram and RASP
keys q
keys ^Xm
await-screen the grammar checker is off
keys ^X^C
wait 300
EOF
session "$work/none" "$work/k2" text.md
if screen_has "$work/k2.screen" 'Grammar checking: LinkGram and RASP'; then echo "PASS not found: toggle-grammar says where to get it"; else echo "FAIL not found"; failed=1; fi
if screen_has "$work/k2.screen" 'x m: the grammar checker is off'; then echo "PASS not found: the checker stays off"; else echo "FAIL not found: the checker turned on"; failed=1; fi

# 3. RASP not built (no rasp/bin): C-x m and C-x l use the simple rule
mkdir -p "$work/unbuilt/.chezemax" "$work/rasp-unbuilt/rasp/scripts"
: > "$work/rasp-unbuilt/rasp/scripts/rasp.sh"
echo "$work/rasp-unbuilt" > "$work/unbuilt/.chezemax/rasp-folder"
cat > "$work/k3" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen is not built
keys \e>^@\e<^Xl
await-screen record them all
keys y\r
await-screen Recorded
keys ^X^C
wait 300
EOF
session "$work/unbuilt" "$work/k3" text.md
check "not built: the simple rule (it stops at et al.)" \
	'"The authors (Smith et al."|"2020) used Fig."|"2 to show it."|"These tools helps me write!"|"Is it true?"|"Yes."|"A list item, with a sentence."|"And another."|' \
	"$(recorded "$work/unbuilt")"

# 3b. a splitter of 0 bytes (a build that did not finish): not built
mkdir -p "$work/empty/.chezemax" "$work/rasp-empty/rasp/scripts" "$work/rasp-empty/rasp/bin/$(uname -m)_$(uname -s | tr 'A-Z' 'a-z')"
: > "$work/rasp-empty/rasp/scripts/rasp.sh"
: > "$work/rasp-empty/rasp/bin/$(uname -m)_$(uname -s | tr 'A-Z' 'a-z')/sentence"
chmod +x "$work/rasp-empty/rasp/bin/$(uname -m)_$(uname -s | tr 'A-Z' 'a-z')/sentence"
echo "$work/rasp-empty" > "$work/empty/.chezemax/rasp-folder"
printf 'await-screen [SAVE]\nkeys \\extoggle-grammar\\r\nawait-screen is not built\nkeys ^N^N^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^Xm\nawait-screen Sentence\nkeys ^Xl\nawait-screen Recorded\nkeys ^X^C\nwait 300\n' > "$work/k3b"
printf '# Heading\n\nThe authors used it. These tools helps me\nwrite! Yes.\n' > "$work/empty.md"
session "$work/empty" "$work/k3b" empty.md
check "a splitter of 0 bytes: RASP not built, C-x m by the simple rule" '"These tools helps me write!"|' "$(recorded "$work/empty")"

# 4. the splitter: a stand-in that splits as RASP does (not at "et al.")
mkdir -p "$work/built/.chezemax" "$work/rasp-built/rasp/scripts"
: > "$work/rasp-built/rasp/scripts/rasp.sh"
arch=$(uname -m)_$(uname -s | tr 'A-Z' 'a-z')
mkdir -p "$work/rasp-built/rasp/bin/$arch"
cat > "$work/rasp-built/rasp/bin/$arch/sentence" <<'EOF'
#!/bin/sh
# a ^ and a space before each sentence: at the start, after a blank line,
# and after . ! ? and a space before a capital, but not after "al."
sed -e '1s/^/^ /' -e '/^$/{n;s/^/^ /;}' -e 's/\([.!?]\) \([A-Z]\)/\1 ^ \2/g' -e 's/al\. ^ /al. /g'
EOF
chmod +x "$work/rasp-built/rasp/bin/$arch/sentence"
echo "$work/rasp-built" > "$work/built/.chezemax/rasp-folder"
cat > "$work/k4" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen Grammar checker on
keys ^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^F^Xm
await-screen Sentence:
keys ^Xl
await-screen Recorded
keys ^N^E^Xm
await-screen Sentence:
keys ^Xl
await-screen Recorded
keys \e>^P^E^Xm
await-screen Sentence:
keys ^Xl
await-screen Recorded
keys \e>^@\e<^Xl
await-screen record them all
keys n\r
await-screen Nothing recorded
keys ^X^C
wait 300
EOF
session "$work/built" "$work/k4" text.md
check "C-x m in a sentence with et al. and Fig. 2, across a line break, in a list item; C-x l records each" \
	'"The authors (Smith et al. 2020) used Fig. 2 to show it."|"Yes."|"And another."|' \
	"$(recorded "$work/built")"
if screen_has "$work/k4.screen" 'The region has 6 sentences; record them all as correct'; then echo "PASS C-x l over several sentences asks first; n records nothing"; else echo "FAIL C-x l over several sentences"; failed=1; fi
cmp -s "$work/text.md" /dev/stdin <<'EOF' && echo "PASS the text is unchanged" || { echo "FAIL the text changed"; failed=1; }
The authors (Smith et al. 2020) used Fig. 2 to show it. These tools helps me
write! Is it true? Yes.

- A list item, with a sentence. And another.
EOF

# 5. code is not prose: C-x m refuses it; a heading is a title: C-x m
# marks it; C-x l leaves both out
printf '# A heading\n\nFirst sentence here. Second one.\n\n```\nint x; /* code. Not prose. */\n```\n\nLast one.\n' > "$work/code.md"
mkdir -p "$work/code/.chezemax"
echo "$work/rasp-built" > "$work/code/.chezemax/rasp-folder"
cat > "$work/k6" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen Grammar checker on
keys ^Xm
await-screen A heading
keys ^N^N^N^N^N^Xm
await-screen no sentence here
keys \e>^@\e<^Xl
await-screen record them all
keys y\r
await-screen Recorded
keys ^X^C
wait 300
EOF
session "$work/code" "$work/k6" code.md
s6=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k6.screen")
if printf '%s' "$s6" | grep -aq 'Sentence: A heading' && printf '%s' "$s6" | grep -aq 'no sentence here'; then
	echo "PASS C-x m on a heading marks its title; in a code block: no sentence here"
else echo "FAIL C-x m on a heading or in code"; failed=1; fi
check "C-x l over the whole file leaves out the heading and the code" \
	'"First sentence here."|"Second one."|"Last one."|' "$(recorded "$work/code")"

# 6. step 2, C-x g and C-x r: a stand-in rasp.sh answers as RASP does (one
# sentence accepted, one rejected); *grammar* shows them, q goes back
arch=$(uname -m)_$(uname -s | tr 'A-Z' 'a-z')
mkdir -p "$work/parse/.chezemax" "$work/rasp-parse/rasp/scripts" "$work/rasp-parse/rasp/bin/$arch"
cp "$work/rasp-built/rasp/bin/$arch/sentence" "$work/rasp-parse/rasp/bin/$arch/sentence"
echo 'a parser' > "$work/rasp-parse/rasp/bin/$arch/gde-sbcl"
cat > "$work/rasp-parse/rasp/scripts/rasp.sh" <<'EOF'
#!/bin/sh
# what RASP writes for "These tools help me write. These tools helps me write."
cat > /dev/null
cat <<'RASP'
(|These| |tools| |help| |me| |write| |.|) 1 ; (-5.538)
tree-rasp: 1
(|T/txt-sc1/-+|
 (|S/np_vp| (|NP/det_n1| |these:0_DD2| (|N1/n| |tool+s:1_NN2|))
  (|V1/v_s| |help:2_VV0| (|S/np_vp| |I+:3_PPIO1| (|V1/v| |write:4_VV0|))))
 (|End-punct3/-| |.:5_.|))
gr-list: 1
(|ncsubj| |help:2_VV0| |tool+s:1_NN2| _)
(|det| |tool+s:1_NN2| |these:0_DD2|)


(|These| |tools| |helps| |me| |write| |.|) 0 ; ()
tree-rasp: 1
(|T/frag| (|NP/det_n1| |these:0_DD2| (|N1/n| |tool+s:1_NN2|))
 (|V1/v| |help+s:2_VVZ|) (|S/np_vp| |I+:3_PPIO1| (|V1/v| |write:4_VV0|))
 (|End-punct3/-| |.:5_.|))
gr-list: 1
(|ncsubj| |write:4_VV0| |I+:3_PPIO1| _)
RASP
EOF
chmod +x "$work/rasp-parse/rasp/scripts/rasp.sh"
echo "$work/rasp-parse" > "$work/parse/.chezemax/rasp-folder"
printf 'These tools help me write. These tools helps me write.\n' > "$work/parse.md"
cat > "$work/k7" <<'EOF'
await-screen [SAVE]
resize 60 100
wait 300
keys \extoggle-grammar\r
await-screen x g checks a sentence
keys ^Xr
await-screen mark a region first
keys ^@^E^Xr
await-screen outside RASP's grammar
wait 300
keys ^N^A^@^E\ew
wait 300
keys x
await-screen cannot be changed
keys ^@^F^G
await-screen Unselected
keys ^G
wait 500
keys \e:(list 'BUFFER (get-buffer-name) (if (member "*grammar*" (buffer-names)) 'KEPT 'GONE))\r
wait 1000
keys \e>^Y^X^S
wait 500
keys ^X^C
wait 300
EOF
session "$work/parse" "$work/k7" parse.md
s7=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k7.screen")
for want in '2 sentences: 1 outside RASP' '* Sentence 1 - statement' '* Sentence 2 - rejected' '** Clause: :S/np_vp:' '*** determiner, plural - :DD2:' 'subject of "help": "tools"' '** Part 1: :NP/det_n1:' 'q, C-c q or C-g: back to the text' '(BUFFER "parse.md" GONE)'; do
	if printf '%s' "$s7" | grep -aqF "$want"; then echo "PASS C-x r: $want"; else echo "FAIL C-x r: $want"; failed=1; fi
done
# in *grammar*: C-SPC and M-w copied the quoted sentence; x changed nothing
check "in *grammar*, C-SPC, C-e and M-w copy the quoted sentence; C-y puts it in the text" \
	"These tools help me write. These tools helps me write.|These tools help me write." "$(tr '\n' '|' < "$work/parse.md" | sed 's/|$//')"
# step 3: the rejected sentence stays underlined in the text (a mark that
# follows the edits: moved by text typed before it, gone when it is
# edited); *grammar* opens below the text, and each of its lines knows the
# words it is about; q gives the whole window back
printf 'These tools help me write. These tools helps me write.\n' > "$work/parse2.md"
cat > "$work/k10" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen x g checks a sentence
keys ^@^E^Xr
await-screen underlined
wait 500
keys q
wait 500
keys \e:(list 'MARKS (map (lambda (r) (list (vector-ref r 0) (vector-ref r 1))) (vector-ref (car *grammar-marks*) 2)) (fe-window-count))\r
await-screen (MARKS
keys \e<AB
wait 200
keys \e:(list 'MOVED (map (lambda (r) (list (vector-ref r 0) (vector-ref r 1))) (vector-ref (car *grammar-marks*) 2)))\r
await-screen (MOVED
keys \e>^B^B^BZ
wait 200
keys \e:(list 'EDITED *grammar-marks* (if *highlight-overlay* 'PAINTING 'IDLE))\r
await-screen (EDITED
keys ^X^C
keys n
wait 300
EOF
session "$work/parse" "$work/k10" parse2.md
s10=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k10.screen")
for want in "2 sentences: 1 outside RASP's grammar, underlined" '(MARKS ((27 54)) 1)' '(MOVED ((29 56)))' '(EDITED () IDLE)'; do
	if printf '%s' "$s10" | grep -aqF "$want"; then echo "PASS step 3: $want"; else echo "FAIL step 3: $want"; failed=1; fi
done
# both windows were drawn while *grammar* was open: its mode line, then the text's
if printf '%s' "$s10" | grep -aq '\*grammar\*, L\. 2' && printf '%s' "$s10" | sed -n '/\*grammar\*, L\. 2/,$p' | grep -aq 'parse2.md, L\.'; then
	echo "PASS step 3: *grammar* below the text, in a window of its own"
else echo "FAIL step 3: *grammar* below the text, in a window of its own"; failed=1; fi
# the parser not built (gde-sbcl of 0 bytes): C-x g says so
: > "$work/rasp-parse/rasp/bin/$arch/gde-sbcl"
cat > "$work/k8" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen parser is not built
keys ^Xg
await-screen run make in
keys ^X^C
wait 300
EOF
session "$work/parse" "$work/k8" parse.md
if sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k8.screen" | grep -aq "parser is not built: run make in"; then
	echo "PASS the parser not built: C-x g says so"; else echo "FAIL the parser not built"; failed=1; fi

# 6b. what C-x r sends RASP: a title on its own; a sentence that ends in a
# colon joined to what it announces, past a blank line and a list marker,
# or a dash; code left out (29 November 2026)
printf '* Physical symbol systems\n\nThey said in their lecture:\n\n- A physical symbol system has the means.\n\nThey said: -- A system has the means.\n\n```\nx: y\n```\n\n- A second item.\n' > "$work/colon.org"
mkdir -p "$work/colon/.chezemax"
echo "$work/rasp-parse" > "$work/colon/.chezemax/rasp-folder"
cat > "$work/k10" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen Grammar checker on
keys \e:(call-with-output-file "colon.txt" (lambda (p) (write-string (grammar-check-prose (buffer-bytes 0 (buffer-size))) p)))\r
wait 1500
keys ^X^C
wait 300
EOF
session "$work/colon" "$work/k10" colon.org
check "C-x r sends titles alone, and a colon with what it announces" \
	'|Physical symbol systems|||They said in their lecture: A physical symbol system has the means.||They said: A system has the means.|||||||A second item.|' \
	"$(tr '\n' '|' < "$work/colon.txt")"
# a list item that is one noun phrase: RASP rejects it, as a fragment of
# one phrase; Chezweb reads it as a noun phrase
mkdir -p "$work/rasp-np/rasp/scripts" "$work/rasp-np/rasp/bin/$arch" "$work/np/.chezemax"
cp "$work/rasp-built/rasp/bin/$arch/sentence" "$work/rasp-np/rasp/bin/$arch/sentence"
echo 'a parser' > "$work/rasp-np/rasp/bin/$arch/gde-sbcl"
printf '%s\n' '#!/bin/sh' 'cat > /dev/null' 'cat <<'"'"'RASP'"'"'' \
	'(A |second| |item| |.|) 0 ; ()' 'tree-rasp: 1' '(|T/frag|' ' (|Tph/np/------|' \
	'  (|NP/det_n1| |a:0_AT1| (|N1/n-num_n1| |second:1_MD| (|N1/n| |item:2_NN1|))))' \
	' |.:3_.|)' 'gr-list: 1' '(|det| |item:2_NN1| |a:0_AT1|)' 'RASP' > "$work/rasp-np/rasp/scripts/rasp.sh"
chmod +x "$work/rasp-np/rasp/scripts/rasp.sh"
echo "$work/rasp-np" > "$work/np/.chezemax/rasp-folder"
printf -- '- A second item.\n' > "$work/np.md"
printf '%s\n' 'await-screen [SAVE]' 'keys \extoggle-grammar\r' 'await-screen x g checks a sentence' \
	'keys ^F^F^F^Xg' 'await-screen q: back' 'wait 300' 'keys q' 'wait 300' 'keys ^X^C' 'wait 300' > "$work/k11"
session "$work/np" "$work/k11" np.md
s11=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k11.screen")
for want in '1 sentence: RASP accepts them all (1 noun phrase)' '* Sentence 1 - noun phrase' 'RASP reads it as one noun phrase'; do
	if printf '%s' "$s11" | grep -aqF "$want"; then echo "PASS noun phrase: $want"; else echo "FAIL noun phrase: $want"; failed=1; fi
done

# 7. RASP itself, when RASP_FOLDER names a built sbcl-rasp
if [ -n "${RASP_FOLDER:-}" ]; then
	mkdir -p "$work/real/.chezemax"
	echo "$RASP_FOLDER" > "$work/real/.chezemax/rasp-folder"
	printf 'See Fig. 2 and Table 3, e.g. the first row. Then stop.\n\n- A list item. And another one.\n- A second item.\n' > "$work/real.md"
	cat > "$work/k5" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen Grammar checker on
keys \e>^@\e<^Xl
await-screen record them all
keys y\r
await-screen Recorded
keys ^X^C
wait 300
EOF
	session "$work/real" "$work/k5" real.md
	check "RASP's splitter: not at Fig. or e.g.; each list item a sentence of its own" '"See Fig. 2 and Table 3, e.g. the first row."|"Then stop."|"A list item."|"And another one."|"A second item."|' "$(recorded "$work/real")"
	# its parser: C-x g on a sentence across a line break, then C-x r
	printf 'These tools helps me\nwrite. These tools help me write.\n' > "$work/real2.md"
	cat > "$work/k9" <<'EOF'
await-screen [SAVE]
keys \extoggle-grammar\r
await-screen x g checks a sentence
keys ^Xg
await-screen outside RASP's grammar
wait 300
keys q
wait 500
keys \e>^@\e<^Xr
await-screen RASP accepts
wait 300
keys q
wait 500
keys ^X^C
wait 300
EOF
	session "$work/real" "$work/k9" real2.md
	s9=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k9.screen")
	for want in '1 sentence: 1 outside RASP' '* Sentence 1 - rejected' 'These tools helps me write.' '2 sentences: 1 outside RASP'; do
		if printf '%s' "$s9" | grep -aqF "$want"; then echo "PASS RASP: $want"; else echo "FAIL RASP: $want"; failed=1; fi
	done
fi

# 8. Link Grammar (30 November 2026): M-x toggle-linkgrammar finds
# linkgram's build/linkgram-rasp (a stand-in here, which keeps what it is
# given), sends it one sentence a line, and shows its answer, written as
# RASP writes its own, with the same commands; toggle-linkgrammar again
# turns it off, and toggle-grammar then turns on the parser used last;
# the message says which version of linkgram (its --version)
mkdir -p "$work/lg/.chezemax" "$work/linkgram/build"
echo "$work/no-such-folder" > "$work/lg/.chezemax/rasp-folder"
echo "$work/linkgram" > "$work/lg/.chezemax/linkgram-folder"
cat > "$work/linkgram/build/linkgram-rasp" <<'EOF'
#!/bin/sh
# what linkgram writes for "The cats ran. The the cat sleep."
if [ "${1:-}" = --version ]; then echo 'Link Grammar L-9.9 (linkgram, from Link Grammar 5.13.2)'; exit 0; fi
cat > "$(dirname "$0")/input.txt"
cat <<'LG'
(|The| |cats| |ran| |.|) 2 ; ()
tree-rasp: 1
(|S| (|NP| |The:0_x| |cats:1_n|) (|VP| |ran:2_v-d|) |.:3_x|)
gr-list: 1
(|ncsubj| |ran:2_v-d| |cats:1_n| _)
(|det| |cats:1_n| |The:0_x|)

(|The| |the| |cat| |sleep| |.|) 0 ; ()
tree-rasp: 1
(|S| |The:0_null| (|S| (|VP| |the:1_x| |cat:2_n| |sleep:3_n-u|)) |.:4_x|)
gr-list: 1
(|det| |sleep:3_n-u| |the:1_x|)

LG
EOF
chmod +x "$work/linkgram/build/linkgram-rasp"
printf 'The cats\nran. The the cat sleep.\n' > "$work/lg.md"
cat > "$work/k12" <<'EOF'
await-screen [SAVE]
resize 60 100
wait 300
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-9.9 on: C-x g
keys \e>^@\e<^Xr
await-screen outside Link Grammar's grammar
wait 300
keys q
wait 500
keys \extoggle-linkgrammar\r
await-screen Grammar checker off
keys \extoggle-grammar\r
await-screen Link Grammar L-9.9 on: C-x g
keys \e<^@^E^Xl
await-screen as correct in
keys ^X^C
wait 300
EOF
session "$work/lg" "$work/k12" lg.md
# C-x l with Link Grammar on: Link Grammar's file, not RASP's (1 December 2026)
if grep -q '^(sentence "The cats" (file ".*lg.md") (date "[^"]*") (linkgram not-checked))$' "$work/lg/.chezemax/lnkgram-correct.scm" 2>/dev/null &&
	grep -q '^;;; lnkgram-correct.scm' "$work/lg/.chezemax/lnkgram-correct.scm"; then
	echo "PASS Link Grammar's C-x l writes lnkgram-correct.scm"
else echo "FAIL Link Grammar's C-x l: lnkgram-correct.scm"; cat "$work/lg/.chezemax/lnkgram-correct.scm" 2>/dev/null; failed=1; fi
if [ -e "$work/lg/.chezemax/rasp-correct.scm" ]; then echo "FAIL Link Grammar's C-x l wrote rasp-correct.scm"; failed=1; else echo "PASS Link Grammar's C-x l leaves rasp-correct.scm alone"; fi
s12=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k12.screen")
for want in '2 sentences: 1 outside Link Grammar' '* Sentence 1 - statement' 'Link Grammar accepts it' '** Noun phrase: :NP:' '*** noun - :n:' '* Sentence 2 - rejected' 'Link Grammar could not join' 'subject of "ran": "cats"' 'Grammar checker off'; do
	if printf '%s' "$s12" | grep -aqF "$want"; then echo "PASS Link Grammar: $want"; else echo "FAIL Link Grammar: $want"; failed=1; fi
done
check "Link Grammar is given one sentence a line" "The cats ran.|The the cat sleep.|" "$(tr '\n' '|' < "$work/linkgram/build/input.txt" 2>/dev/null)"
# not found: it says where to get it, and the checker stays off
echo "$work/no-such-folder" > "$work/lg/.chezemax/linkgram-folder"
cat > "$work/k13" <<'EOF'
await-screen [SAVE]
keys \extoggle-linkgrammar\r
await-screen Grammar checking: LinkGram and RASP
keys q
keys ^Xm
await-screen the grammar checker is off
keys ^X^C
wait 300
EOF
session "$work/lg" "$work/k13" lg.md
if screen_has "$work/k13.screen" 'Grammar checking: LinkGram and RASP'; then echo "PASS Link Grammar not found: says so"; else echo "FAIL Link Grammar not found"; failed=1; fi
if screen_has "$work/k13.screen" 'x m: the grammar checker is off'; then echo "PASS Link Grammar not found: the checker stays off"; else echo "FAIL Link Grammar not found: the checker turned on"; failed=1; fi

# 8a. the cursor on an empty line (29 December 2026): the test for a heading
# read the first byte of a line that has none, and C-x g and C-x m stopped
# with "Compiled Scheme: an index out of range".  Empty lines: between two
# paragraphs, and the last one of the text.
printf 'These tools helps me.\n\nThe cats ran.\n\n' > "$work/empty-line.md"
mkdir -p "$work/empty/.chezemax"
echo "$work/rasp-unbuilt" > "$work/empty/.chezemax/rasp-folder"
for key in g m; do
	for place in '\e<^N' '\e>'; do
		cat > "$work/kempty" <<EOF
await-screen [SAVE]
keys \\extoggle-grammar\\r
await-screen is not built
keys $place^X$key
await-screen no sentence here
keys ^X^C
wait 300
EOF
		session "$work/empty" "$work/kempty" empty-line.md
		if screen_has "$work/kempty.screen" 'out of range'; then echo "FAIL empty line: C-x $key ($place) stops with an error"; failed=1
		elif screen_has "$work/kempty.screen" "x $key: no sentence here"; then echo "PASS empty line: C-x $key ($place) says there is no sentence"
		else echo "FAIL empty line: C-x $key ($place)"; failed=1; fi
	done
done

# 8b. one parser at a time (1 December 2026): toggle-linkgrammar turns RASP
# off, toggle-rasp turns Link Grammar off, and C-x l writes the file of the
# one that is on
mkdir -p "$work/both/.chezemax"
echo 'a parser' > "$work/rasp-parse/rasp/bin/$arch/gde-sbcl"   # 6b emptied it
echo "$work/rasp-parse" > "$work/both/.chezemax/rasp-folder"
echo "$work/linkgram" > "$work/both/.chezemax/linkgram-folder"
cat > "$work/k15" <<'EOF'
await-screen [SAVE]
resize 60 100
wait 300
keys \extoggle-rasp\r
await-screen Grammar checker on: C-x g
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-9.9 on, RASP off: C-x g
keys \e<^@^E^Xl
await-screen as correct in ~/.chezemax/lnkgram-correct.scm
keys \extoggle-rasp\r
await-screen RASP on, Link Grammar off: C-x g
keys \e<^@^E^Xl
await-screen as correct in ~/.chezemax/rasp-correct.scm
keys ^X^C
wait 300
EOF
session "$work/both" "$work/k15" lg.md
s15=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k15.screen")
for want in 'Link Grammar L-9.9 on, RASP off' 'lnkgram-correct.scm' 'RASP on, Link Grammar off' 'as correct in ~/.chezemax/rasp-correct.scm'; do
	if printf '%s' "$s15" | grep -aqF "$want"; then echo "PASS one parser at a time: $want"; else echo "FAIL one parser at a time: $want"; failed=1; fi
done
if grep -q '(linkgram not-checked)' "$work/both/.chezemax/lnkgram-correct.scm" 2>/dev/null &&
	grep -q '(rasp not-checked)' "$work/both/.chezemax/rasp-correct.scm" 2>/dev/null &&
	! grep -q 'linkgram' "$work/both/.chezemax/rasp-correct.scm"; then
	echo "PASS one parser at a time: each file has its parser's sentence"
else echo "FAIL one parser at a time: the files"; failed=1; fi

# 9. Link Grammar itself, when LINKGRAM_FOLDER names a built linkgram
if [ -n "${LINKGRAM_FOLDER:-}" ]; then
	mkdir -p "$work/reallg/.chezemax"
	echo "$work/no-such-folder" > "$work/reallg/.chezemax/rasp-folder"
	echo "$LINKGRAM_FOLDER" > "$work/reallg/.chezemax/linkgram-folder"
	printf 'These tools helps me\nwrite. These tools help me write.\n' > "$work/reallg.md"
	cat > "$work/k14" <<'EOF'
await-screen [SAVE]
resize 60 100
wait 300
keys \extoggle-linkgrammar\r
await-screen x g checks a sentence
keys \e>^@\e<^Xr
await-screen outside Link Grammar
wait 300
# Diagnostics add lines; inspect the end of the results before leaving.
keys \e>
wait 300
keys q
wait 500
keys ^X^C
wait 300
EOF
	session "$work/reallg" "$work/k14" reallg.md
	s14=$(sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b(B//g' "$work/k14.screen")
	for want in '2 sentences: 1 outside Link Grammar' '* Sentence 1 - rejected' '* Sentence 2 - statement' 'Link Grammar accepts it' 'Link Grammar could not join'; do
		if printf '%s' "$s14" | grep -aqF "$want"; then echo "PASS real Link Grammar: $want"; else echo "FAIL real Link Grammar: $want"; failed=1; fi
	done
	if [ -f "$LINKGRAM_FOLDER/VERSION" ]; then
		want="Link Grammar $(cat "$LINKGRAM_FOLDER/VERSION") on: C-x g"
		if printf '%s' "$s14" | grep -aqF "$want"; then echo "PASS real Link Grammar: $want"; else echo "FAIL real Link Grammar: $want"; failed=1; fi
	fi
fi
# L-2.6: C-x r displays diagnostic clues and separates timeout from rejection.
echo "$work/linkgram" > "$work/lg/.chezemax/linkgram-folder"
cat > "$work/linkgram/build/linkgram-rasp" <<'EOF'
#!/bin/sh
if [ "${1:-}" = --version ]; then echo 'Link Grammar L-2.6'; exit 0; fi
cat >/dev/null
cat <<'LG'
(|The| |cats| |ran| |.|) 2 ; ()
tree-rasp: 1
(|S| (|NP| |The:0_x| |cats:1_n|) (|VP| |ran:2_v|) |.:3_x|)
gr-list: 1
(|linkgram-diagnostics| (|status| |accepted|) (|timed-out| |no|) (|unknown|) (|guessed|) (|omitted|) (|connectors| (|Ss| |cats:1_n| |ran:2_v|)))
(|The| |the| |cat| |sleep| |.|) 0 ; ()
tree-rasp: 1
(|S| |The:0_null| (|NP| |the:1_x| |cat:2_n|) |sleep:3_v| |.:4_x|)
gr-list: 1
(|linkgram-diagnostics| (|status| |rejected|) (|timed-out| |no|) (|unknown|) (|guessed|) (|omitted| |The|) (|connectors|))
(|A| |sentence| |.|) 0 ; ()
(|linkgram-diagnostics| (|status| |timeout|) (|timed-out| |yes|) (|unknown|) (|guessed|) (|omitted|) (|connectors|))
LG
EOF
chmod +x "$work/linkgram/build/linkgram-rasp"
printf 'The cats ran. The the cat sleep. A sentence.\n' > "$work/diag.md"
cat > "$work/kdiag" <<'EOF'
await-screen [SAVE]
resize 80 120
keys \extoggle-linkgrammar\r
await-screen Link Grammar L-2.6 on
keys \e>^@\e<^Xr
await-screen 1 not checked; 1 rejected
wait 300
keys q
keys \e:(call-with-output-file "diag-marks.txt" (lambda (p) (write (length (vector-ref (car *grammar-marks*) 2)) p)))\r
wait 1500
keys ^X^C
wait 300
EOF
session "$work/lg" "$work/kdiag" diag.md
for want in '1 not checked; 1 rejected' '- Best partial parse omitted: The' 'Sentence 3 - not checked' '- Search reached its time limit.' 'Connector links'; do
 if screen_has "$work/kdiag.screen" "$want"; then echo "PASS C-x r diagnostics: $want"; else echo "FAIL C-x r diagnostics: $want"; failed=1; fi
done
check "timeout is not underlined as a rejection" 1 "$(cat "$work/diag-marks.txt")"
sh tests/grammar-help.sh || failed=1
sh tests/add-link.sh || failed=1
exit $failed
