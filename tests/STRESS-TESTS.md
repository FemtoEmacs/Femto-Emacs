# Native editor stress tests: implementation contract for agents

These four suites supplement the scripted PTY regressions. Use C, Scheme,
awk and POSIX shell; no Python or Node dependency. Test disposable files
and homes only, isolate the system clipboard, and never edit user papers.
Do not confuse a proposed suite with an implemented or passing one.

## Status and entry points

1. Random walk: implementation in `random-walk.sh`, `random-walk.c`,
   `random-walk-check.c`, `random-walk-extra.scm`, `random-walk-protocol.h`.
   `make check-random-walk` builds an isolated ASan/UBSan editor and runs it.
   See the run's logs before calling this implemented suite passing.
2. Long-session memory: planned; no implementation or passing claim yet.
3. Adversarial complexity: planned; no implementation or passing claim yet.
4. Shards and clipboard: planned; no implementation or passing claim yet.
5. Deterministic simulation: `sim-editor.sh`, `sim-walk.c` and
   `src/sim.c`; `make check-sim-editor`. The random walk of the whole
   editor in a simulated world: keys from a file, a simulated clock, pauses
   that fire auto-save between any two bytes, resizes, a paste in pieces.
   Every walk runs twice and the traces must be identical. Its first walks
   found two bugs (regressions mark-ring-moves-with-text and
   vim-dollar-multibyte). Since 24 December the disk fails too (a full
   disk, no permission, a failing drive, half a write or a read): a buffer
   not modified must be its file, and a failed save or auto-save must
   leave the old file or the new one. That found three more
   (short-read-keeps-file, failed-save-keeps-file, in-place-restores),
   now fixed tests in `disk-faults.sh` (`make check-disk-faults`), which
   fails chosen calls ($CHEZWEB_SIM_FAULTS). Since 24 December another
   program changes the files while the person pauses, and a save must ask
   before writing over its text; the walks open a second file, switch
   buffers, read the file again, replace and recover. That found four
   more (unread-file-asks, one-buffer-per-file, kill-buffer-in-two-windows,
   save-as-asks): `disk-faults.sh`, `same-file.sh`,
   `kill-buffer-windows.sh`. Simulated terminal sessions use a private,
   initially empty clipboard; replay never reads or replaces the user's
   clipboard. This fixes nonidentical seed-3 traces after C-s C-y on macOS.
   Processes are not simulated.

## 1. Random-walk UTF-8 and memory-corruption fuzzer

Exercise the real key decoder, C commands, compiled Scheme handlers and
Scheme undo engine in one process, in a PTY. Compile C with
`-fsanitize=address,undefined -fno-omit-frame-pointer`, retaining symbols.
Wasmtime is a prebuilt dependency: this does not instrument its Rust heap
or the Scheme Wasm instructions. Runtime bounds checks and invariants still
apply. Leak detection belongs to suite 2, not the RSS of this sanitizer run.

A fixed seed generates ASCII, Greek, CJK, Korean, emoji, combining accents,
newlines and malformed/truncated UTF-8, mixed with movement, deletion,
kill/yank, mark, undo/redo and filling. A truncated transport sequence must
be completed by a following non-continuation byte so the decoder can
finish; never mistake waiting for that byte for an editing hang.

After EVERY completed input event (not each byte of an escape sequence),
validate ordered gap pointers, logical length, independently decoded UTF-8,
and point/set-mark boundaries, including valid end-of-buffer offsets.
Compare native logical-line starts/numbers with a flat-byte oracle in both
directions. There is no separate line-table assumption: test the actual
line lookup implementation. Whole-buffer movement is also generated.

Differential checks cover literal insertion and single-codepoint deletion;
complex commands use invariants and byte-for-byte undo/redo checks instead
of a second implementation of filling or word classification.

Every short batch checkpoints content. Count the real retained undo groups,
undo them all to the batch baseline, then redo the same groups to the exact
edited bytes. Validate after each internal undo/redo too. Keep batches below
history eviction limits. Clear history only BETWEEN batches, preserving
natural grouping inside the random batch. Checkpoints must not create
editing command boundaries merely to inspect history.

Use a bounded acknowledgment channel after each event, so diagnostics can
identify the first offending event. Save seed, raw input, operation trace,
terminal output and sanitizer reports. Replay a trace with the same build
and fixture; a shorter trace can be supplied for reduction. Do not claim an
automatic minimizer exists until it is implemented and tested.

Run short deterministic seeds in a dedicated CI job; larger seed campaigns
are opt-in. A failure is a finding, not permission to suppress a sanitizer
category. Report startup/toolchain failures separately from fuzz findings.

## 2. Long-session RSS and heap retention

Use ONE editor process to open/kill 5,000 mixed buffers: Markdown, Org,
Lisp, sharded files and terminal buffers. Run terminal and SDL backends
separately. After warm-up, sample the editor PID's RSS at batch checkpoints,
plus live buffers, terminal objects, descriptors and child processes.
Counters should return to baseline. Judge sustained late growth, not whether
RSS returns to startup: allocators and Wasmtime can retain high-water memory.
Measure live objects before and after explicit collection as separate data.

Undo workloads: both repeated 20 MiB insertion/deletion (oversized groups)
and sub-limit changes that cumulatively exceed 8 MiB (actual eviction).
C-x i refuses oversized input while undo is enabled; use another real edit
path. Check retained undo/redo references and exact accounting, not just RSS.

Terminal workload: bounded output for ten seconds, buffer switching, real
PTY resize/SIGWINCH and buffer kill; repeat. Use deterministic UTF-8/escape
output plus a yes-like flood. Reap owned process groups and enforce deadlines.
Check teardown releases vterm state, descriptors and children. Growth while
output is retained is not itself a leak without a defined scrollback limit.

Run RSS on an ordinary build; separately run LSan/Valgrind on clean shutdown.
Sanitizer quarantine and Valgrind overhead invalidate ordinary RSS limits.
Document backend, platform, retention allowances and statistical thresholds.

## 3. Adversarial algorithmic complexity

Measure command time excluding fixture generation/startup. Compare N, 2N,
4N, plus fixed deadlines. Keep cold and warmed measurements separate. A
portable C watchdog works on macOS without GNU timeout. Two seconds is a
reference target, configurable for declared slow CI hardware; do not tune
thresholds after seeing a failure merely to make it pass. Sanitizer timing
is a different profile.

Fixtures: 10 MiB single lines, 100,000 lines, 50 MiB search text, 100,000
replacement matches, 50,000-word paragraphs and nested Org/Markdown lists.
Unmatched '(' is scanned forward from start; unmatched ')' backward from
end. Backward scanning at offset zero is a trivial boundary case.

C-s and M-% currently use literal search: use long shared prefixes and
failing suffixes, not a regex-backtracking claim. Compare replacement count
and exact final bytes, covering growing/shrinking replacements. Respect undo
retention limits when asking for whole-operation undo.

Long-line tests include repeated C-f/C-a/C-e, redraw and mouse positioning.
A linear first C-e is not the same as rescanning the line on every frame.
For filling, also assert words, list markers and idempotence.

## 4. Boundary-crossing shards and paste

Native automatic sharding starts above 1 GiB. Default target is 16 MiB,
ending at a later newline; a long line is cut near twice that target at a
UTF-8 boundary. Browser sharding is disabled. Test actual boundaries, not
an assumed cut at byte 16 MiB. Use scaled shards for CI, real 16/32 MiB
boundaries for stress, and an optional streamed >1 GiB soak.

Place 2/3/4-byte characters and combining sequences around candidate cuts,
plus multiline expressions/code blocks. Only the current shard is loaded:
use supported shard navigation and edit both sides; do not assert seamless
cross-shard editing commands that are not implemented. Save and compare
against an independently edited reference, checking all untouched bytes.

Bracketed paste currently has a 16 MiB cap. A 50 MiB frame must be rejected
without partial insertion and must be drained so the next key works. Also
test just-below/at/above-limit frames, NUL, malformed UTF-8, split terminators
and incomplete frames. Native byte paste and browser clipboard strings are
separate adapters: lone UTF-16 surrogates belong to browser tests. Specify
normalization policy before asserting results. Use explicit lengths, not
strlen, when testing embedded NUL. Bound undo expectations for huge pastes.

## Reporting and ownership

Keep failures and replay inputs under the reported temporary run directory.
Never mask timeouts with `|| true` and then report PASS from partial output.
Report seed/profile/backend, tested event count, sanitizer coverage exclusions,
exact commands and any failure. Other agents should extend these entry points
rather than create incompatible runners. No commits/pushes are implied.
