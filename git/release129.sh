#!/bin/sh
# Publish verified 1.29 artifacts: sh git/release129.sh MASTER_SHA LINUX_RUN WINDOWS_RUN
set -eu
cd "$(dirname "$0")/.."
[ "$#" = 3 ] || { echo 'Supply master SHA, Linux package run and Windows installer run'; exit 1; }
source_sha=$1
linux_run=$2
windows_run=$3
repo=FemtoEmacs/Femto-Emacs
stage=$(mktemp -d /tmp/chezweb129-release.XXXXXX)
echo "Release files: $stage"
gh run download "$linux_run" -R "$repo" -n chezweb-amd64-deb -D "$stage/amd64"
gh run download "$linux_run" -R "$repo" -n chezweb-arm64-deb -D "$stage/arm64"
gh run download "$windows_run" -R "$repo" -n Chezweb-Windows-x86_64-test -D "$stage/windows"
gh run download "$windows_run" -R "$repo" -n Chezweb-Windows-corresponding-source -D "$stage/windows-source"
mkdir "$stage/release"
for arch in amd64 arm64; do
 package=$(find "$stage/$arch" -name "chezweb_1.29+*_${arch}.deb" -print -quit)
 [ -n "$package" ] || { echo "Missing 1.29 $arch package"; exit 1; }
 cp "$package" "$stage/release/chezweb_$arch.deb"
done
installer=$(find "$stage/windows" -name Chezweb-Windows-x86_64-Setup.exe -print -quit)
[ -n "$installer" ]
cp "$installer" "$stage/release/"
win_tar=$(find "$stage/windows-source" -name Chezweb-source.tar.gz -print -quit)
[ -n "$win_tar" ]
tar -xOzf "$win_tar" src/header.h | grep -F 'Chezweb 1.29,'
windows_sha=$(gzip -dc "$win_tar" | git get-tar-commit-id)
(cd "$stage/windows-source" && zip -q -0 -r "$stage/release/Windows-corresponding-source.zip" .)
git archive --format=tar.gz --prefix=Chezweb-1.29/ "$source_sha" > "$stage/release/Chezweb-1.29-source.tar.gz"
git archive --format=zip --prefix=Chezweb-1.29/ "$source_sha" > "$stage/release/Chezweb-1.29-source.zip"
(cd "$stage/release" && shasum -a 256 ./* > SHA256SUMS)
cat > "$stage/notes.md" <<NOTES
Chezweb 1.29 adds the column number to C-x =.

- Columns start at zero and count display widths, including tabs, combining accents and wide characters.
- Wrapped lines report the column from the start of the text line.
- Empty-buffer and end-of-buffer reports include the column.
- Regression tests cover ASCII, tabs, Unicode, wrapping and end-of-buffer.

Installers:
- [Chezweb 1.29 for Windows x86-64](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.29/Chezweb-Windows-x86_64-Setup.exe)
- [Chezweb 1.29 for Linux AMD64 (Intel/AMD)](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.29/chezweb_amd64.deb)
- [Chezweb 1.29 for Linux ARM64](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.29/chezweb_arm64.deb)

The source archives build on macOS Apple Silicon and Intel with make. Maintainers with Emscripten can run make browser-rebuild, make and make check; ordinary users can use the included browser bundle.

Common sources: $source_sha. Windows sources: $windows_sha.
Matching Windows/Cygwin sources are included separately; SHA256SUMS verifies all downloads.
NOTES
if ! gh release view v1.29 -R "$repo" >/dev/null 2>&1; then
 gh release create v1.29 -R "$repo" --draft --target "$source_sha" --title 'Chezweb 1.29' --notes-file "$stage/notes.md"
fi
gh release upload v1.29 -R "$repo" "$stage/release/"* --clobber
gh release edit v1.29 -R "$repo" --draft=false --prerelease=false --latest --title 'Chezweb 1.29' --notes-file "$stage/notes.md"
gh release view v1.29 -R "$repo" --json url,isDraft,isPrerelease,assets
