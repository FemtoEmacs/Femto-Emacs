# Chezweb 1.41.6: local Apple Silicon verification

Source: `de116ab4433743fc253a1d6012bf68121bbab2c9`. Hardware: **arm64, macOS 26.7.3**.
All verification stages completed on a fresh Git source archive of this
release commit, with an isolated home directory. Earlier pre-commit tests
are not used as this release's Apple Silicon evidence.

## Results

- Browser rebuild, native build and the full `make check` suite passed.
- `make check-ui` and `make check-selfhost` passed.
- Ten sanitizer walks of 400 keys, seeds 1--10, each replayed twice, passed.
- Twenty walks of 300 keys, seeds 1--20, were replayed twice on each of
  the sanitized and ordinary builds. All twenty trace pairs matched;
  no traces were missing and no walks failed.
- The Mac app was built, its libraries bundled, and its ad-hoc signature
  verified. Native CLI and GUI binaries were confirmed as arm64.
- Source-input fingerprints remained unchanged. Rebuilt generated
  outputs, toolchain versions and artifact hashes are recorded in JSON.

## Coverage and run history

Optional checks skipped:

- `SKIP: the seven-page fixture ttfy/benedetto.pdf is missing`

The PDF test covers native page rendering and offline provider attachment
protocols. The successful hosted Intel job skipped the same absent fixture.

The first local attempt stopped because the verification driver globally
set `CHEZEMAX_NO_INIT=1`, disabling a test's own undo-off startup file.
The flag was removed, the focused test passed, and the complete verification
was restarted. The first attempt is preserved in the evidence archive.
No editor source, assertion or test threshold was changed.

## Evidence

[Download logs, stage results and source fingerprints](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.41.6/Chezweb-1.41.6-Apple-Silicon-verification-logs.tar.gz).
Archive SHA-256: `fbfe1215be861d5e4bce9bfb7a9c6ec57eb8e733a3c49d8e868642b3cc95d938`.
The archive includes its own checksum manifest and verification driver.

This is **maintainer-run local verification**. GitHub's Apple Silicon jobs
were cancelled before any steps because hosted runners were unavailable.
[Windows, both Linux architectures and Intel Mac passed on GitHub](https://github.com/FemtoEmacs/Femto-Emacs/actions/runs/51688327101).
The companion JSON records exact commands, timestamps, hashes and skips.

## Repeat

Build from source with the dependencies in the README, then run:

```sh
make browser-rebuild && make && make check
make check-ui check-selfhost
make check-sim-editor SIM_TEST_FLAGS='-s 1 -n 10 -k 400 -S'
sh tests/sim-editor.sh -s 1 -n 20 -k 300 -S -K build/verify-san
sh tests/sim-editor.sh -s 1 -n 20 -k 300 -S -P -K build/verify-plain
sh tests/sim-compare.sh build/verify-san build/verify-plain
```
