#!/bin/sh
# Finish the tested Windows 1.28 merge and publish it.
set -eu
cd "$(dirname "$0")/.."
make check-browser-assets
git add web/prebuilt/SHA256SUMS web/prebuilt/chezweb.wasm web/prebuilt/chezweb.js git/push-windows128.sh
git diff --cached --check
git commit --no-edit
git push origin windows
