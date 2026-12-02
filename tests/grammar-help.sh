#!/bin/sh
# Select and copy the help page with an isolated clipboard.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chez-help-copy.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/home" "$work/bin"
cat > "$work/bin/pbcopy" <<'CLIP'
#!/bin/sh
cat > "$CLIP_FILE"
CLIP
cat > "$work/bin/pbpaste" <<'CLIP'
#!/bin/sh
cat "$CLIP_FILE"
CLIP
cat > "$work/bin/xclip" <<'CLIP'
#!/bin/sh
case " $* " in *' -out '*) cat "$CLIP_FILE";; *) cat > "$CLIP_FILE";; esac
CLIP
chmod +x "$work/bin/"*
cc -O2 "$root/tests/pty-keys.c" -o "$work/pty" -lutil 2>/dev/null || cc -O2 "$root/tests/pty-keys.c" -o "$work/pty"
for method in keyboard whole mouse; do
 : > "$work/page.txt"
 case $method in
 keyboard) selection='keys \e<^N^N^@^F^F^F^F^F^F^F\ew';;
 whole) selection='keys ^Xh\ew';;
 mouse) selection='keys \e[<0;1;3M\e[<32;8;3M\e[<0;8;3m\ew';;
 esac
 cat > "$work/keys" <<EOF
resize 42 100
await-screen [SAVE]
keys \\exlinkgram-help\\r
await-screen Grammar checking: LinkGram and RASP
keys x
$selection
wait 500
keys q
keys ^Y^X^S^X^C
EOF
 (cd "$work"; unset WAYLAND_DISPLAY; HOME="$work/home" PATH="$work/bin:$PATH" DISPLAY=:40 CLIP_FILE="$work/clip" CHEZEMAX_NO_INIT=1 "$work/pty" "$work/keys" 40 "$work/$method.screen" "$root/chezweb" page.txt) > "$work/$method.log" 2>&1 || { cat "$work/$method.log"; echo "FAIL $method: $work"; exit 1; }
 if [ "$method" = whole ]; then
  test "$(head -1 "$work/page.txt")" = "q, C-c q or C-g: return to your text; arrows and Page Up/Down scroll."
  grep -qF https://github.com/FemtoEmacs/linkgram "$work/page.txt"
  grep -qF https://github.com/FemtoEmacs/sbcl-rasp "$work/page.txt"
 else
  test "$(cat "$work/page.txt")" = Grammar || { echo "FAIL $method copy: $(cat "$work/page.txt") ($work)"; exit 1; }
 fi
 cmp "$work/page.txt" "$work/clip"
 echo "PASS $method selects and copies help; pasted text matches clipboard"
done
echo "PASS grammar help: keyboard, mouse and whole-page copy; help stays read-only"
