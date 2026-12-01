#!/bin/sh
# Rebuild Windows/common browser inputs after the release-version merge.
set -e
cd "$(dirname "$0")/.."
git checkout --ours -- web/prebuilt/SHA256SUMS web/prebuilt/chezweb.wasm
make browser-rebuild
make all
make check-windows-paths
