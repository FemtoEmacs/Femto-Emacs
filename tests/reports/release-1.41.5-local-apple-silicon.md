# Chezweb 1.41.5: local Apple Silicon verification

Editor source: `56489d99eb14eace6b2cefc3802150e04a546ed3`. Machine: **arm64, macOS 26.7.3**.
Tests were executed on the maintainer's Apple Silicon machine.

These completed successfully on this editor source:

- `make browser-rebuild` and `make`.
- The complete `make check` suite.
- `make check-ui` and `make check-selfhost`.
- `make check-sim-editor`: ten walks of 400 keys, each replayed twice,
  under sanitizers and editor invariants, including simulated disk
  failures and external file changes.
- Native and exact AddressSanitizer allocation checks for large cuts and
  clipboard pastes.

The full suite passed with the original normal-mode fixture's 150-second
session budget. The revised 300-second fixture and optional diagnostic
helper also passed locally, with the same keys and assertions.

Optional checks not run: live LinkGram protocol (`LINKGRAM_PROGRAM` unset)
and PDF protocol fixture (`ttfy/benedetto.pdf` absent).

The JSON companion identifies the local logs by their hashes. These are
not expected hashes for another run, whose timings and paths will differ.

A fresh source archive, unpacked without `.git`, also passed the browser
rebuild, native build, browser-bundle validation and version check.
Its build log is identified in the JSON companion.

## Repeat the checks

Install Emscripten and native libraries as described in the main README.
Then, from the source directory, run:

```sh
make browser-rebuild && make && make check
make check-ui check-selfhost check-sim-editor
```
