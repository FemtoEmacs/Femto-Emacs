#!/bin/sh
# Publish the resolved 1.27 Windows release merge.
set -e
cd "$(dirname "$0")/.."
test "$(git branch --show-current)" = windows
./chezweb --version | grep -F 'Chezweb 1.27,'
sh tools/browser-assets.sh check
git add -A
git commit -m 'Release Chezweb 1.27 on Windows with Link Grammar integration'
git push origin windows
