#!/bin/sh
# Publish the tested 1.27 commit; tag once installers are verified.
set -e
cd "$(dirname "$0")/.."
sh git/gitcommit.sh
sh git/gitpush.sh
