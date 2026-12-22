#!/bin/sh
# Check recursive library bundling from a non-Homebrew prefix, without macOS.
set -eu
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-bundle.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/bin" "$work/sdk/lib" "$work/App.app/Contents/MacOS"
printf app > "$work/App.app/Contents/MacOS/chezweb-gui"
printf app > "$work/App.app/Contents/MacOS/irene-dixe"
printf sdl > "$work/sdk/lib/libSDL2.dylib"
export TEST_BUNDLE_LIB="$work/sdk/lib/libSDL2.dylib" TEST_BUNDLE_LOG="$work/changes"
cat > "$work/bin/otool" <<'TOOL'
#!/bin/sh
printf '%s:\n' "$2"
case "$2" in
 */libSDL2.dylib) printf '\t%s (compatibility version 1.0.0)\n' "$TEST_BUNDLE_LIB" ;;
 *) printf '\t%s (compatibility version 1.0.0)\n' "$TEST_BUNDLE_LIB" ;;
esac
printf '\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0)\n'
TOOL
cat > "$work/bin/install_name_tool" <<'TOOL'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_BUNDLE_LOG"
TOOL
chmod +x "$work/bin/otool" "$work/bin/install_name_tool"
PATH="$work/bin:$PATH" bash "$root/tools/bundle-macos-libraries.sh" "$work/App.app"
cmp "$TEST_BUNDLE_LIB" "$work/App.app/Contents/Frameworks/libSDL2.dylib"
grep -Fq '@loader_path/../Frameworks/libSDL2.dylib' "$TEST_BUNDLE_LOG"
if grep -q 'libSystem' "$TEST_BUNDLE_LOG"; then echo 'FAIL: rewrote a system library' >&2; exit 1; fi
echo 'PASS Mac app bundles isolated-prefix libraries and keeps system references'
