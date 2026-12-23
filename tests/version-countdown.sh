#!/bin/sh
# C-x v shows the version people see (compiled/scripts/emacs-keys.scm):
# "Version 1.42-5, 5 bugs to 1.42" while --version starts with the
# machine version, which tools/make-deb.sh and the Mac app use.
# Disposable home, file and PTY.
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-version.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cc=${CC:-cc}
$cc -O2 tests/pty-keys.c -o "$work/pty" -lutil 2>/dev/null ||
 $cc -O2 tests/pty-keys.c -o "$work/pty"
mkdir -p "$work/home/.chezemax"
printf 'text\n' > "$work/text.txt"
fail() { echo "FAIL $1"; exit 1; }

line=$(./chezweb --version)
machine=$(printf '%s\n' "$line" | cut -d' ' -f2 | tr -d ',')
shown=$(printf '%s\n' "$line" | sed -n 's/.*(\([^)]*\)).*/\1/p')
deb=$(sed -n 's/^#define VERSION[^"]*"Chezweb \([0-9][0-9.]*[0-9]\) .*/\1/p' src/header.h)
plist=$(sed -n 's/.*CFBundleShortVersionString<\/key><string>\([^<]*\)<.*/\1/p' packaging/Info.plist)
[ "$deb" = "$machine" ] || fail "make-deb reads $deb, --version says $machine"
[ "$plist" = "$machine" ] || fail "Info.plist says $plist, --version says $machine"
[ -n "$shown" ] || fail "no shown version in: $line"
case $shown in
 *-*) bugs=${shown#*-}; bugs=${bugs%%.*}; target=${shown%-*}   # 3.2: patch 2, 3 bugs
      [ "$bugs" = 1 ] && word=bug || word=bugs
      want="Version $shown, $bugs $word to $target" ;;
 *) want="Version $shown" ;;
esac

cat > "$work/keys" <<KEYS
await-screen [SAVE]
keys ^Xv
await-screen $want
keys ^X^C
KEYS
(cd "$work"; HOME="$work/home" CHEZEMAX_NO_INIT=1 LC_ALL=C.UTF-8 "$work/pty" "$work/keys" 30 "$work/screen" "$root/chezemax" text.txt) ||
 { tail -c 2000 "$work/screen"; fail "C-x v did not show: $want"; }
echo "PASS version: C-x v shows \"$want\"; packages and the Mac use $machine"
