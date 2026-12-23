#!/bin/sh
# Run on the exact master commit tested by both workflows.
set -eu
cd "$(dirname "$0")/.."
version=1.41.3.2
tag=v$version
sha=$(git rev-parse "${1:-HEAD}^{commit}")
git show "$sha:src/header.h" | grep -qF "Chezweb $version (1.42-3.2),"
if gh release view "$tag" --json isDraft --jq .isDraft 2>/dev/null | grep -qx false; then
  echo "$tag is already published"
  exit 0
fi
find_run() {
  gh run list -w "$1" -b master -e push -c "$sha" -s success \
    --limit 1 --json databaseId --jq '.[0].databaseId // empty'
}
linux_run=$(find_run linux-deb.yml)
portable_run=${2:-$(gh run list -w windows-preview.yml -b windows -e push -s success --limit 1 --json databaseId --jq ' .[0].databaseId // empty')}
if [ -n "$portable_run" ]; then
  workflow=$(gh run view "$portable_run" --json workflowName --jq .workflowName)
  case "$workflow" in
    'Windows preview')
      gh run view "$portable_run" --json headBranch,event,jobs \
        --jq 'select(.headBranch == "windows" and .event == "push") | .jobs[] | select(.name == "package / installer") | .conclusion' |
        grep -qx success
      ;;
    'Portable build')
      test "$(gh run view "$portable_run" --json headSha --jq .headSha)" = "$sha"
      gh run view "$portable_run" --json headBranch,event,jobs \
        --jq 'select(.headBranch == "master" and .event == "push") | .jobs[] | select(.name == "Windows x86_64 installer / installer") | .conclusion' |
        grep -qx success
      ;;
    *) echo "Unexpected Windows build workflow: $workflow" >&2; exit 1 ;;
  esac
fi
if [ -z "$linux_run" ] || [ -z "$portable_run" ]; then
  echo "Waiting for both workflows on $sha"
  exit 0
fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
gh run download "$linux_run" -n chezweb-amd64-deb -D "$stage/amd64"
gh run download "$linux_run" -n chezweb-arm64-deb -D "$stage/arm64"
gh run download "$portable_run" -n Chezweb-Windows-x86_64-test -D "$stage/windows"
gh run download "$portable_run" -n Chezweb-Windows-corresponding-source -D "$stage/windows-source"
mkdir "$stage/release"
for arch in amd64 arm64; do
  set -- "$stage/$arch/chezweb_${version}"+*_"$arch".deb
  [ "$#" = 1 ] && [ -f "$1" ]
  test "$(dpkg-deb -f "$1" Architecture)" = "$arch"
  cp "$1" "$stage/release/chezweb_${version}_${arch}.deb"
done
windows_tar="$stage/windows-source/Chezweb-source.tar.gz"
if ! tar -xOzf "$windows_tar" src/header.h | grep -qF "Chezweb $version (1.42-3.2),"; then
  echo "Waiting for the Windows installer for $version"
  exit 0
fi
windows_sha=$(gzip -dc "$windows_tar" | git get-tar-commit-id)
if ! gh api "repos/$GH_REPO/compare/$sha...$windows_sha" --jq .status | grep -qx ahead; then
  echo "Waiting for Windows sources that include $sha"
  exit 0
fi
installer=$(find "$stage/windows" -name Chezweb-Windows-x86_64-Setup.exe -type f)
test -f "$installer"
(cd "$(dirname "$installer")" && sha256sum -c SHA256SUMS)
cp "$installer" \
   "$stage/release/Chezweb-$version-Windows-x86_64-Setup.exe"
(cd "$stage/windows-source" && zip -q -0 -r "$stage/release/Windows-corresponding-source.zip" .)
git archive --format=tar.gz --prefix="Chezweb-$version/" "$sha" > "$stage/release/Chezweb-$version-source.tar.gz"
git archive --format=zip --prefix="Chezweb-$version/" "$sha" > "$stage/release/Chezweb-$version-source.zip"
(cd "$stage/release" && sha256sum ./* > SHA256SUMS)
cat > "$stage/notes" <<NOTES
Chezweb 1.41.3.2 (1.42-3.2) adds M-x commands and TAB completion to the normal-mode colon prompt. C-y in incremental search adds clipboard text to the search without changing the buffer. Includes the matching portable browser bundle.

- [Chezweb 1.41.3.2 Windows x86-64 installer](https://github.com/$GH_REPO/releases/download/$tag/Chezweb-$version-Windows-x86_64-Setup.exe)
- [Chezweb 1.41.3.2 Linux AMD64 package](https://github.com/$GH_REPO/releases/download/$tag/chezweb_${version}_amd64.deb)
- [Chezweb 1.41.3.2 Linux ARM64 package](https://github.com/$GH_REPO/releases/download/$tag/chezweb_${version}_arm64.deb)

On Apple Silicon and Intel Macs, maintainers with Emscripten can run \`make browser-rebuild && make && make check\`. The source archives include the browser bundle for ordinary builds with \`make\`.

Common source commit $sha. Windows source commit $windows_sha.
NOTES
if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --draft --target "$sha" --title "Chezweb $version (1.42-3.2)" --notes-file "$stage/notes"
fi
gh release upload "$tag" "$stage/release/"* --clobber
gh release edit "$tag" --draft=false --prerelease=false --latest
