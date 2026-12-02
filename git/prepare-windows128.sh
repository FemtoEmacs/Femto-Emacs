#!/bin/sh
# Prepare the Windows 1.28 checkout; run after committing master.
set -e
cd "$(dirname "$0")/.."
git fetch origin windows
sh git/gitpush.sh --windows-checkout /tmp/chezweb-windows128
git -C /tmp/chezweb-windows128 merge master --no-edit
