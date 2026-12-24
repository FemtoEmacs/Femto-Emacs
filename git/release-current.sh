#!/bin/sh
# Publish only a common source revision tested on all supported platforms.
set -eu
cd "$(dirname "$0")/.."
: "${GH_REPO:=FemtoEmacs/Femto-Emacs}"
export GH_REPO
sha=$(git rev-parse "${1:-HEAD}^{commit}")
header=$(git show "$sha:src/header.h")
version=$(printf '%s\n' "$header" | sed -nE 's/^#define VERSION.*Chezweb ([0-9]+(\.[0-9]+){1,3})[ ,(].*/\1/p')
shown=$(printf '%s\n' "$header" | sed -nE 's/^#define VERSION.*Chezweb [^ ]+ \(([^)]+)\).*/\1/p')
test -n "$version"
tag=v$version
if gh release view "$tag" --json isDraft --jq .isDraft 2>/dev/null | grep -qx false; then
 echo "$tag is already published"
 exit 0
fi
find_run() {
 gh run list -w "$1" -b master -e push -c "$sha" -s success \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty'
}
linux_run=$(find_run linux-deb.yml)
portable_run=$(gh run list -w build.yml -b master -e push -c "$sha" \
 --limit 1 --json databaseId --jq '.[0].databaseId // empty')
if [ -z "$linux_run" ] || [ -z "$portable_run" ]; then
 echo "Waiting for successful Linux packages and all-platform tests on $sha"
 exit 0
fi
# A completed package build can notify us while the portable matrix still
# runs. Wait before inspecting fallback evidence from older releases.
if [ "$(gh run view "$portable_run" --json status --jq .status)" != completed ]; then
 echo "Waiting for the Portable build on $sha; no release was published"
 exit 0
fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
gh run view "$portable_run" --json jobs > "$stage/jobs.json"
if ! jq -e '[.jobs[] | select(.name == "Simulation harness preflight")] | length == 1 and all(.[]; .conclusion == "success")' "$stage/jobs.json" >/dev/null; then
 echo "Waiting for the simulation harness preflight on $sha"
 exit 0
fi
if ! jq -e '[.jobs[] | select(.name == "Linux Intel" or .name == "Linux ARM64")] | length == 2 and all(.[]; .conclusion == "success")' "$stage/jobs.json" >/dev/null; then
 echo "Waiting for Linux checks on $sha"
 exit 0
fi
intel_run=
intel_driver=
if ! jq -e '[.jobs[] | select(.name == "macOS Intel")] | length == 1 and all(.[]; .conclusion == "success")' "$stage/jobs.json" >/dev/null; then
 intel_run=$(gh run list -w recover-intel-mac.yml -b master -e workflow_dispatch -s success --limit 1 --json databaseId --jq '.[0].databaseId // empty')
 if [ -z "$intel_run" ]; then
  echo "Waiting for full Intel Mac verification on $sha"
  exit 0
 fi
 gh run download "$intel_run" -n Chezweb-Intel-Mac-verification -D "$stage/intel"
 if [ "$(cat "$stage/intel/source-sha")" != "$sha" ]; then
  echo "Waiting for Intel Mac verification of $sha; older evidence is not reusable"
  exit 0
 fi
 test "$(cat "$stage/intel/architecture")" = X64
 intel_driver=$(cat "$stage/intel/test-driver-sha")
 intel_test_run=$(cat "$stage/intel/verified-test-run" 2>/dev/null || printf '%s' "$intel_run")
 # The source archive must contain the exact test driver that passed.
 test "$(git show "$intel_driver:tests/normal-ex.sh" | git hash-object --stdin)" = "$(git rev-parse HEAD:tests/normal-ex.sh)"
fi
# The maintained Windows branch can be corrected while the master matrix
# is still running. Its own workflow runs the same reusable installer and
# installed-app checks. Accept that successful run only when its source
# includes this exact tested master revision; validate the archived source
# and installer checksums below as usual.
windows_run=$portable_run
if ! jq -e '[.jobs[] | select(.name == "Windows x86_64 installer / installer")] | length == 1 and all(.[]; .conclusion == "success")' "$stage/jobs.json" >/dev/null; then
 windows_run=$(gh run list -w windows-preview.yml -b windows -e push -s success --limit 1 --json databaseId --jq '.[0].databaseId // empty')
 if [ -z "$windows_run" ]; then
  echo "Waiting for successful Windows installer and installed-app checks"
  exit 0
 fi
 windows_head=$(gh run view "$windows_run" --json headSha --jq .headSha)
 case $(gh api "repos/$GH_REPO/compare/$sha...$windows_head" --jq .status) in
  ahead|identical) ;;
  *) echo "Waiting for a verified Windows port that includes $sha"; exit 0 ;;
 esac
fi
apple_run=
local_apple_report="tests/reports/release-$version-local-apple-silicon"
apple_evidence="[Apple Silicon build/test job](https://github.com/$GH_REPO/actions/runs/$portable_run)"
if ! jq -e '[.jobs[] | select(.name == "macOS Apple Silicon")] | length == 1 and all(.[]; .conclusion == "success")' "$stage/jobs.json" >/dev/null; then
 apple_run=$(gh run list -w recover-apple-silicon.yml -b master -e workflow_dispatch -s success --limit 1 --json databaseId --jq '.[0].databaseId // empty')
 if [ -n "$apple_run" ]; then
  gh run download "$apple_run" -n Chezweb-Apple-Silicon-verification -D "$stage/apple"
  if [ "$(cat "$stage/apple/source-sha")" != "$sha" ]; then
   echo "Waiting for Apple Silicon verification of $sha; older evidence is not reusable"
   exit 0
  fi
  test "$(cat "$stage/apple/architecture")" = ARM64
  apple_driver=$(cat "$stage/apple/test-driver-sha")
  test "$(git show "$apple_driver:tests/normal-ex.sh" | git hash-object --stdin)" = "$(git rev-parse HEAD:tests/normal-ex.sh)"
  apple_evidence="[Apple Silicon build/test job](https://github.com/$GH_REPO/actions/runs/$apple_run)"
 elif git cat-file -e "HEAD:$local_apple_report.json" 2>/dev/null; then
  git show "HEAD:$local_apple_report.json" > "$stage/apple-local.json"
  jq -e --arg sha "$sha" --arg version "$version" '
   .kind == "local-verification" and .release == $version and
   .source_sha == $sha and .architecture == "arm64" and
   (.passed | length == 6 and all(.[]; . == true)) and
   (.logs | length >= 4 and all(.[]; .sha256 | test("^[0-9a-f]{64}$")))' "$stage/apple-local.json" >/dev/null
  apple_os=$(jq -r .os "$stage/apple-local.json")
  apple_evidence="[Full local Apple Silicon verification](https://github.com/$GH_REPO/releases/download/$tag/Chezweb-$version-Apple-Silicon-verification.md), $apple_os. Recorded on the maintainer's Apple Silicon machine."
 else
  echo "Waiting for full Apple Silicon verification on $sha"
  exit 0
 fi
fi
gh run download "$linux_run" -n chezweb-amd64-deb -D "$stage/amd64"
gh run download "$linux_run" -n chezweb-arm64-deb -D "$stage/arm64"
gh run download "$windows_run" -n Chezweb-Windows-x86_64-test -D "$stage/windows"
gh run download "$windows_run" -n Chezweb-Windows-corresponding-source -D "$stage/windows-source"
mkdir "$stage/release"
if git cat-file -e "HEAD:$local_apple_report.md" 2>/dev/null; then
 git show "HEAD:$local_apple_report.md" > "$stage/release/Chezweb-$version-Apple-Silicon-verification.md"
 git show "HEAD:$local_apple_report.json" > "$stage/release/Chezweb-$version-Apple-Silicon-verification.json"
fi
for arch in amd64 arm64; do
 set -- "$stage/$arch/chezweb_${version}"+*_"$arch".deb
 [ "$#" = 1 ] && [ -f "$1" ]
 test "$(dpkg-deb -f "$1" Architecture)" = "$arch"
 case $(dpkg-deb -f "$1" Version) in "$version"+*) ;; *) exit 1 ;; esac
 cp "$1" "$stage/release/chezweb_${version}_${arch}.deb"
done
windows_tar="$stage/windows-source/Chezweb-source.tar.gz"
tar -xOzf "$windows_tar" src/header.h > "$stage/windows-header.h"
grep -qF "Chezweb $version ($shown)," "$stage/windows-header.h"
windows_sha=$(gzip -dc "$windows_tar" | git get-tar-commit-id)
# The port retains its own platform support and merges the tested master.
status=$(gh api "repos/$GH_REPO/compare/$sha...$windows_sha" --jq .status)
case $status in ahead|identical) ;; *) echo 'Windows sources do not include the tested master' >&2; exit 1 ;; esac
installer=$(find "$stage/windows" -name Chezweb-Windows-x86_64-Setup.exe -type f)
test -f "$installer"
(cd "$(dirname "$installer")" && sha256sum -c SHA256SUMS)
cp "$installer" "$stage/release/Chezweb-$version-Windows-x86_64-Setup.exe"
(cd "$stage/windows-source" && zip -q -0 -r "$stage/release/Windows-corresponding-source.zip" .)
# Include current installation instructions in the source archives, while
# requiring every build/runtime input to remain identical to the tested SHA.
source_sha=$(git rev-parse HEAD)
for file in $(git diff --name-only "$sha" "$source_sha"); do
 case $file in
  README.md|git/release-current.sh|.github/workflows/recover-apple-silicon.yml|.github/workflows/recover-intel-mac.yml|.github/workflows/release-current.yml|tests/normal-ex.sh|tests/pty-keys.c|.github/workflows/diagnose-mac-normal.yml|tests/reports/release-"$version"-local-apple-silicon.md|tests/reports/release-"$version"-local-apple-silicon.json) ;;
  *) echo "Untested source change: $file" >&2; exit 1 ;;
 esac
done
git archive --format=tar.gz --prefix="Chezweb-$version/" "$source_sha" > "$stage/release/Chezweb-$version-source.tar.gz"
git archive --format=zip --prefix="Chezweb-$version/" "$source_sha" > "$stage/release/Chezweb-$version-source.zip"
(cd "$stage/release" && sha256sum ./* > SHA256SUMS)
cat > "$stage/notes" <<NOTES
Chezweb $version ($shown) improves file-save safety, buffer ownership and UTF-8 navigation. Deterministic simulation tests exercise disk failures, external file changes, undo/redo, and browser saves.

- [Chezweb $version Windows x86-64 installer](https://github.com/$GH_REPO/releases/download/$tag/Chezweb-$version-Windows-x86_64-Setup.exe)
- [Chezweb $version Linux AMD64 package](https://github.com/$GH_REPO/releases/download/$tag/chezweb_${version}_amd64.deb)
- [Chezweb $version Linux ARM64 package](https://github.com/$GH_REPO/releases/download/$tag/chezweb_${version}_arm64.deb)
- [Chezweb $version source archive](https://github.com/$GH_REPO/releases/download/$tag/Chezweb-$version-source.tar.gz)

On macOS Apple Silicon and Intel, install Emscripten first, then run \`make browser-rebuild && make && make check\`. Unchanged source releases also include the matching browser bundle for ordinary \`make\` builds.

Windows, Linux AMD64, Linux ARM64 and macOS Intel passed their build/test jobs. Apple Silicon verification is recorded below. [Portable build](https://github.com/$GH_REPO/actions/runs/$portable_run), [Linux packages](https://github.com/$GH_REPO/actions/runs/$linux_run).

Intel Mac recovery run (when needed): [${intel_run:-not needed}](https://github.com/$GH_REPO/actions/runs/${intel_run:-$portable_run}). Full Intel test run: [${intel_test_run:-$portable_run}](https://github.com/$GH_REPO/actions/runs/${intel_test_run:-$portable_run}). Normal-mode test driver commit: ${intel_driver:-$sha}.

Apple Silicon: $apple_evidence

Tested editor source commit $sha. Source archives and installation instructions: $source_sha. Windows source commit $windows_sha. [Windows installer and installed-app checks](https://github.com/$GH_REPO/actions/runs/$windows_run).
NOTES
if ! gh release view "$tag" >/dev/null 2>&1; then
 gh release create "$tag" --draft --target "$source_sha" --title "Chezweb $version ($shown)" --notes-file "$stage/notes"
fi
gh release upload "$tag" "$stage/release/"* --clobber
gh release edit "$tag" --draft=false --prerelease=false --latest --notes-file "$stage/notes"
