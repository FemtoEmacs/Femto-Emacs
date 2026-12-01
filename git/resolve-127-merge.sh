#!/bin/sh
# Resolve the isolated Windows merge, retaining platform integrations.
set -e
cd "$(dirname "$0")/.."
git diff --name-only --diff-filter=U | while IFS= read -r path; do
 mkdir -p "$(dirname "$path")/bkp"
 cp "$path" "$(dirname "$path")/bkp/$(basename "$path").merge127" 2>/dev/null || true
 git checkout --theirs -- "$path"
done
# These files carry the Windows process, GUI, prompt and idle-key APIs.
git checkout HEAD -- src/browser-launch.c src/gui.c src/complete.c src/fileprompt.c src/key.c src/main.c tests/windows-paths.c
