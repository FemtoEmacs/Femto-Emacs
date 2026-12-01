#!/bin/sh
# Publish verified 1.27 artifacts: sh git/release127.sh MASTER_SHA LINUX_RUN WINDOWS_RUN
set -eu
cd "$(dirname "$0")/.."
[ "$#" = 3 ] || { echo 'Supply master SHA, Linux package run and Windows installer run'; exit 1; }
source_sha=$1
linux_run=$2
windows_run=$3
repo=FemtoEmacs/Femto-Emacs
stage=$(mktemp -d /tmp/chezweb127-release.XXXXXX)
echo "Release files: $stage"
gh run download "$linux_run" -R "$repo" -n chezweb-amd64-deb -D "$stage/amd64"
gh run download "$linux_run" -R "$repo" -n chezweb-arm64-deb -D "$stage/arm64"
gh run download "$windows_run" -R "$repo" -n Chezweb-Windows-x86_64-test -D "$stage/windows"
gh run download "$windows_run" -R "$repo" -n Chezweb-Windows-corresponding-source -D "$stage/windows-source"
mkdir "$stage/release"
for arch in amd64 arm64; do
 package=$(find "$stage/$arch" -name "chezweb_1.27+*_${arch}.deb" -print -quit)
 [ -n "$package" ] || { echo "Missing 1.27 $arch package"; exit 1; }
 cp "$package" "$stage/release/chezweb_$arch.deb"
done
installer=$(find "$stage/windows" -name Chezweb-Windows-x86_64-Setup.exe -print -quit)
[ -n "$installer" ]
cp "$installer" "$stage/release/"
win_tar=$(find "$stage/windows-source" -name Chezweb-source.tar.gz -print -quit)
[ -n "$win_tar" ]
tar -xOzf "$win_tar" src/header.h | grep -F 'Chezweb 1.27,'
windows_sha=$(gzip -dc "$win_tar" | git get-tar-commit-id)
(cd "$stage/windows-source" && zip -q -0 -r "$stage/release/Windows-corresponding-source.zip" .)
git archive --format=tar.gz --prefix=Chezweb-1.27/ "$source_sha" > "$stage/release/Chezweb-1.27-source.tar.gz"
git archive --format=zip --prefix=Chezweb-1.27/ "$source_sha" > "$stage/release/Chezweb-1.27-source.zip"
(cd "$stage/release" && shasum -a 256 ./* > SHA256SUMS)
cat > "$stage/notes.md" <<NOTES
Chezweb 1.27 introduces optional Link Grammar checking in the editor.

- M-x toggle-linkgrammar enables [Link Grammar for SBCL](https://github.com/FemtoEmacs/linkgram), built separately.
- C-x g checks a sentence; C-x r checks a region and shows dictionary guesses, omitted words and connector links.
- C-x l records correct sentences for grammar development.
- Diagnostic lines use concise hyphen-prefixed wording.

Installers:
- [Chezweb 1.27 for Windows x86-64](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.27/Chezweb-Windows-x86_64-Setup.exe)
- [Chezweb 1.27 for Linux AMD64 (Intel/AMD)](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.27/chezweb_amd64.deb)
- [Chezweb 1.27 for Linux ARM64](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.27/chezweb_arm64.deb)

The source archives build on macOS Apple Silicon and Intel with make.

Common sources: $source_sha. Windows sources: $windows_sha.
Matching Windows/Cygwin sources are included separately; SHA256SUMS verifies all downloads.
NOTES
if ! gh release view v1.27 -R "$repo" >/dev/null 2>&1; then
 gh release create v1.27 -R "$repo" --draft --target "$source_sha" --title 'Chezweb 1.27' --notes-file "$stage/notes.md"
fi
gh release upload v1.27 -R "$repo" "$stage/release/"* --clobber
gh release edit v1.27 -R "$repo" --draft=false --prerelease=false --latest --title 'Chezweb 1.27' --notes-file "$stage/notes.md"
gh release view v1.27 -R "$repo" --json url,isDraft,isPrerelease,assets
