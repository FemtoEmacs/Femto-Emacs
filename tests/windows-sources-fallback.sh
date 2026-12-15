#!/bin/sh
# A failed primary mirror must fall back, keeping exact source hash checks.
set -eu
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-source-mirror.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/bin"
printf 'source\n' > "$work/payload"
digest=$(sha512sum "$work/payload" | awk '{print $1}')
printf '@ sample\nversion: 1.0\nsource: x86_64/release/sample/src.tar.xz 7 %s\n' "$digest" > "$work/setup.ini"
xz -c "$work/setup.ini" > "$work/setup.xz"
printf 'sample 1.0\n' > "$work/manifest"
export SOURCE_FIXTURE="$work"
cat > "$work/bin/curl" <<'CURL'
#!/bin/sh
while [ "$#" -gt 0 ]; do
 case "$1" in
  https://*) url=$1 ;;
  -o) shift; output=$1 ;;
 esac
 shift
done
case "$url" in
 https://cygwin.mirror.constant.com/*) printf "primary\n" >> "$SOURCE_FIXTURE/attempts"; exit 7 ;;
 https://mirrors.kernel.org/sourceware/cygwin/x86_64/setup.xz) cp "$SOURCE_FIXTURE/setup.xz" "$output" ;;
 https://mirrors.kernel.org/sourceware/cygwin/x86_64/release/sample/src.tar.xz) cp "$SOURCE_FIXTURE/payload" "$output" ;;
 *) exit 22 ;;
esac
CURL
chmod +x "$work/bin/curl"
PATH="$work/bin:$PATH" sh "$root/.github/scripts/windows-sources.sh" "$work/manifest" "$work/cache"
cmp "$work/payload" "$work/cache/x86_64/release/sample/src.tar.xz"
test "$(wc -l < "$work/attempts" | tr -d " ")" = 1
# A reachable mirror serving corrupt data must still be refused.
printf 'broken\n' > "$work/payload"
if PATH="$work/bin:$PATH" sh "$root/.github/scripts/windows-sources.sh" "$work/manifest" "$work/bad-cache" >/dev/null 2>&1; then
 echo 'FAIL: accepted a source archive with the wrong digest' >&2; exit 1
fi
echo 'PASS Windows source mirror fallback and corrupt-download rejection'
