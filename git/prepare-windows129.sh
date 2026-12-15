#!/bin/sh
# Prepare the Windows 1.29 checkout; run after committing master.
set -e
cd "$(dirname "$0")/.."
git fetch origin windows
sh git/gitpush.sh --windows-checkout /tmp/chezweb-windows129
git -C /tmp/chezweb-windows129 merge master --no-edit
