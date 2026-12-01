#!/bin/sh
# Bring the tested 1.27 release commit into the isolated Windows checkout.
set -e
cd "$(dirname "$0")/.."
git fetch /Users/eduardo/mysand/chezmoi master
git merge FETCH_HEAD --no-edit
