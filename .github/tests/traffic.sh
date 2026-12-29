#!/bin/sh
set -eu
root=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)
collector="$root/.github/scripts/collect-traffic.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
export REPO=example/project
cat > "$work/first.json" <<'JSON'
{"repository":"example/project","date":"2026-01-03","clones":{"count":5,"uniques":4,"clones":[{"timestamp":"2026-01-01T00:00:00Z","count":2,"uniques":2},{"timestamp":"2026-01-02T00:00:00Z","count":3,"uniques":3}]},"views":{"count":8,"uniques":3,"views":[{"timestamp":"2026-01-02T00:00:00Z","count":8,"uniques":3}]},"releases":[{"tag_name":"v1","assets":[{"id":17,"name":"a,\"quoted\".zip","download_count":2}]}]}
JSON
sh "$collector" "$work/out" "$work/first.json" > /dev/null
cp -R "$work/out" "$work/before"
sh "$collector" "$work/out" "$work/first.json" > /dev/null
diff -r "$work/before" "$work/out"
test "$(wc -l < "$work/out/clones.csv" | tr -d ' ')" = 3
jq -e '.clones.uniques == 4 and .release_asset_downloads == 2' "$work/out/summary.json" > /dev/null
grep -F '2026-01-03,17,"v1","a,""quoted"".zip",2' "$work/out/downloads.csv" > /dev/null
jq '.date="2026-01-04" | .clones.count=11 | .clones.uniques=6 |
 .clones.clones=[{timestamp:"2026-01-02T00:00:00Z",count:7,uniques:4},{timestamp:"2026-01-03T00:00:00Z",count:4,uniques:3}] |
 .releases[0].assets[0].download_count=9' "$work/first.json" > "$work/next.json"
sh "$collector" "$work/out" "$work/next.json" > /dev/null
test "$(wc -l < "$work/out/clones.csv" | tr -d ' ')" = 4
grep -x '2026-01-01,2,2' "$work/out/clones.csv"
grep -x '2026-01-02,7,4' "$work/out/clones.csv"
jq -e '.clones.uniques == 6' "$work/out/summary.json" > /dev/null
# A second collection on the same date replaces an asset's count.
jq '.releases[0].assets[0].download_count=10' "$work/next.json" > "$work/repeat.json"
sh "$collector" "$work/out" "$work/repeat.json" > /dev/null
test "$(wc -l < "$work/out/downloads.csv" | tr -d ' ')" = 3
grep -F '2026-01-04,17,"v1","a,""quoted"".zip",10' "$work/out/downloads.csv"
cp "$work/out/clones.csv" "$work/clones-before"
cp "$work/out/traffic-windows.csv" "$work/windows-before"
jq '.date="2026-01-05" | .clones=null | .views=null | .releases=[]' "$work/repeat.json" > "$work/missing.json"
sh "$collector" "$work/out" "$work/missing.json" > /dev/null
cmp "$work/clones-before" "$work/out/clones.csv"
cmp "$work/windows-before" "$work/out/traffic-windows.csv"
jq -e '.clones_refreshed == false and .views_refreshed == false and
 .clones.collected_on == "2026-01-04" and .clones.count == 11' "$work/out/summary.json" > /dev/null
test "$(wc -l < "$work/out/downloads.csv" | tr -d ' ')" = 3
# Live API failure cannot erase history or become a zero snapshot.
mkdir "$work/bin"
printf '#!/bin/sh\nexit 1\n' > "$work/bin/gh"
chmod +x "$work/bin/gh"
cp -R "$work/out" "$work/failure-before"
if PATH="$work/bin:$PATH" sh "$collector" "$work/out" > "$work/failure.log" 2>&1; then
    echo 'FAIL: release API failure was accepted' >&2; exit 1
fi
diff -r "$work/failure-before" "$work/out"
# The traffic credential is used only for traffic; releases use job auth.
cat > "$work/bin/gh" <<'SH'
#!/bin/sh
case "$*" in
 *traffic/clones*|*traffic/views*) test "$GH_TOKEN" = read-only-token || exit 99; exit 1 ;;
 *) test "$GH_TOKEN" = job-token || exit 98; printf '[[]]\n' ;;
esac
SH
PATH="$work/bin:$PATH" GH_TOKEN=job-token TRAFFIC_TOKEN=read-only-token sh "$collector" "$work/out" > /dev/null
cmp "$work/clones-before" "$work/out/clones.csv"
echo 'PASS traffic: overlap replacement, reruns, quoted labels, exact uniques, failure retention, token separation'
