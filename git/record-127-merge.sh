#!/bin/sh
# Record the resolved Windows/common-source merge in this isolated checkout.
set -e
cd "$(dirname "$0")/.."
git add -A
git commit -m 'Merge common Link Grammar editor changes into Windows'
