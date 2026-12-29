#!/bin/sh
# GitHub-hosted maintenance only: shell, gh, jq, awk and sort.
# Usage: REPO=owner/repo sh collect-traffic.sh OUTPUT [RECORDED_SNAPSHOT]
set -eu
out=${1:?Supply an output folder}
repo=${REPO:?Supply owner/repository}
case "$repo" in */*) ;; *) echo 'Invalid REPO' >&2; exit 2 ;; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
mkdir -p "$out"
if [ "$#" = 2 ]; then
    cp "$2" "$work/snapshot.json"
else
    for endpoint in clones views; do
        if [ -n "${TRAFFIC_TOKEN:-}" ]; then
            GH_TOKEN="$TRAFFIC_TOKEN" gh api "repos/$repo/traffic/$endpoint" > "$work/$endpoint.json" 2> "$work/$endpoint.err" && ok=1 || ok=0
        else
            gh api "repos/$repo/traffic/$endpoint" > "$work/$endpoint.json" 2> "$work/$endpoint.err" && ok=1 || ok=0
        fi
        if [ "$ok" = 0 ]; then
            printf 'null\n' > "$work/$endpoint.json"
            echo "::warning::$endpoint unavailable; previous history preserved. Configure TRAFFIC_TOKEN with Administration: read."
        fi
    done
    # An API failure must not be recorded as zero downloads.
    gh api --paginate --slurp "repos/$repo/releases?per_page=100" > "$work/releases.json"
    jq -n --arg repo "$repo" --arg date "$(date -u +%F)" \
        --slurpfile clones "$work/clones.json" --slurpfile views "$work/views.json" \
        --slurpfile pages "$work/releases.json" \
        '{repository:$repo,date:$date,clones:$clones[0],views:$views[0],
          releases:[$pages[0][][] | select(.draft | not) |
            {tag_name,assets:[.assets[] | {id,name,download_count}]}]}' > "$work/snapshot.json"
fi
jq -e --arg repo "$repo" '
  .repository == $repo and (.date | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) and
  (.clones == null or (.clones.count >= 0 and .clones.uniques >= 0 and
    (.clones.clones | type == "array"))) and
  (.views == null or (.views.count >= 0 and .views.uniques >= 0 and
    (.views.views | type == "array"))) and (.releases | type == "array")
' "$work/snapshot.json" > /dev/null
date=$(jq -r .date "$work/snapshot.json")
merge_csv() {
    file=$1 header=$2 keys=$3 rows=$4
    test -f "$out/$file" || printf '%s\n' "$header" > "$out/$file"
    awk -F, -v keys="$keys" '
      FNR == 1 && $1 == "date" {next}
      $1 != "" {key=$1; if(keys==2) key=key SUBSEP $2; row[key]=$0}
      END {for(key in row) print row[key]}
    ' "$out/$file" "$rows" | LC_ALL=C sort > "$work/merged-body"
    { printf '%s\n' "$header"; cat "$work/merged-body"; } > "$work/merged.csv"
    mv "$work/merged.csv" "$out/$file"
}
for endpoint in clones views; do
    if jq -e --arg key "$endpoint" '.[$key] != null' "$work/snapshot.json" > /dev/null; then
        jq -r --arg key "$endpoint" '.[$key][$key][] |
          [.timestamp[0:10],.count,.uniques] | @csv' "$work/snapshot.json" |
          sed 's/^"\([0-9-]*\)",/\1,/' > "$work/rows"
        merge_csv "$endpoint.csv" 'date,count,unique_daily' 1 "$work/rows"
        jq --arg key "$endpoint" --arg date "$date" \
          '.[$key] + {collected_on:$date}' "$work/snapshot.json" > "$out/latest-$endpoint.json"
    fi
    test -f "$out/latest-$endpoint.json" || printf 'null\n' > "$out/latest-$endpoint.json"
done
# Unique cloners/visitors for a whole window come from GitHub, never the
# sum of daily uniques. A person may occur on more than one day.
if jq -e '.clones != null and .views != null' "$work/snapshot.json" > /dev/null; then
    jq -r '[.date,.clones.count,.clones.uniques,.views.count,.views.uniques] | @csv' \
      "$work/snapshot.json" | sed 's/^"\([0-9-]*\)",/\1,/' > "$work/rows"
    merge_csv traffic-windows.csv 'date,clones_14d,unique_cloners_14d,views_14d,unique_visitors_14d' 1 "$work/rows"
fi
# First two columns are plain keys; quoted tag/name fields may contain
# commas. Replace newlines in labels so each snapshot remains one row.
jq -r '.date as $date | .releases[] | .tag_name as $tag | .assets[] |
  $date + "," + (.id|tostring) + "," +
  ([$tag,(.name|gsub("[\r\n]";" ")),.download_count] | @csv)' \
  "$work/snapshot.json" > "$work/rows"
merge_csv downloads.csv 'date,asset_id,release_tag,asset_name,cumulative_downloads' 2 "$work/rows"
jq -n --arg repo "$repo" --arg date "$date" \
  --slurpfile clones "$out/latest-clones.json" --slurpfile views "$out/latest-views.json" \
  --slurpfile snapshot "$work/snapshot.json" \
  '{repository:$repo,collected_on:$date,clones:$clones[0],views:$views[0],
    clones_refreshed:($snapshot[0].clones != null),views_refreshed:($snapshot[0].views != null),
    release_asset_downloads:([$snapshot[0].releases[].assets[].download_count]|add//0),
    releases:[$snapshot[0].releases[] | {tag_name,downloads:([.assets[].download_count]|add//0)}]}' \
  > "$out/summary.json"
printf '%s\n' "Collected $repo on $date"
