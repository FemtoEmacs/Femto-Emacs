# Clone, view and release-download history

The `traffic-logs` branch keeps daily statistics. Its updates do not
build the editor or shell. The workflow runs at 02:00 UTC and can also
be started manually under Actions, Track Daily Traffic.

`clones.csv` and `views.csv` contain one row per UTC day. A new API
response replaces overlapping days, so GitHub's rolling 14-day window
is not counted repeatedly. `unique_daily` is unique within one day.
Do not sum it and call the result unique people for a longer period.

`traffic-windows.csv` preserves GitHub's exact 14-day totals and unique
counts, by collection date. `latest-clones.json` and `latest-views.json`
include their last successful collection dates. API failures preserve
previous data rather than recording zero.

`downloads.csv` records each release asset's cumulative download count
by collection date and asset ID. A same-day rerun replaces that asset's
snapshot. Deleted/replaced assets retain their older snapshots. Counts
include automated downloads and repeat downloads; they are not users.
GitHub does not provide these counts for its automatic source archives.

`summary.json` contains the latest totals, per-release downloads and
flags showing whether clones and views were refreshed. The totals cover
currently retained assets, including checksums and documentation. Use
asset filenames to distinguish installer downloads from other files.

## Scheduled access

Add a repository Actions secret named `TRAFFIC_TOKEN`, using a
fine-grained token scoped to this repository (or to these two selected
repositories), with Administration: read. The account must have access
to repository traffic. Keep the token out of source files and logs.

The workflow uses the ordinary, short-lived GITHUB_TOKEN to push only
the data branch. TRAFFIC_TOKEN is used only for the clone/view API.
Without it, download tracking continues and a warning reports the
missing traffic access. Existing clone/view records remain intact.

The initial seed preserves the window available when tracking was
installed. Earlier clone/view history cannot be reconstructed from
GitHub after its 14-day retention window has expired.

## Reporting during repository work

Read `summary.json` and check its dates and refresh flags. With an
appropriately authenticated GitHub CLI, fetch current clone/view totals
and release-asset counts, and compare them with dated history. Report
the covered period, clone count and GitHub's unique-cloner count,
release-download totals, and any unavailable or stale data. Never
present downloads or clones as the number of people using the program.

API references:

- [Repository traffic](https://docs.github.com/en/rest/metrics/traffic)
- [Release assets](https://docs.github.com/en/rest/releases/assets)
