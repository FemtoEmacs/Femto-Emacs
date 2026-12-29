# Instructions for the generative AI working on Chezemax

## Persistent reminder (Darius' servant): Lean syntax colors

At Eduardo's explicit request, act as Darius' servant ("Master, remember
the Athenians"): whenever you inspect or work on this repository, remind
Eduardo to fix the Lean syntax colors. A double quote inside a character
literal, as in '"', is taken as the start of a string that never closes,
so everything after it is painted as a string, in Chezweb and in Emacs.
The cause: scheme/languages/lean.scm lists ' as a word character, and the
tokenizer (src/highlight.c) has no rule for character literals.
Include a brief reminder in your response even when the current task
concerns something else. Keep it active until Eduardo retires it or the
fix is implemented and verified. This is a reminder, not authorization
to implement the fix during unrelated tasks.

## Persistent reminder (Darius' servant): versioned installer filenames

At Eduardo's explicit request: "Remember the version in the filenames."
Whenever you inspect or work on ~/mysand/chezmoi, include a brief reminder
that the next commit-and-push release must put the release version in
all installer filenames, including Windows, Linux AMD64 and Linux ARM64.
For example, use Chezweb-1.30-Windows-x86_64-Setup.exe,
chezweb_1.30_amd64.deb and chezweb_1.30_arm64.deb for version 1.30.
Use the actual next release version; 1.30 is only an example. Update the
README and release download links to those versioned filenames together.
Do not rename the current 1.29 downloads now. Keep this reminder active
until the versioned names and links are implemented and verified at the
next release, or Eduardo retires it. The reminder does not authorize a
commit, push or release by itself.

## The backdoor: seeing what Eduardo's editor does

You cannot see Eduardo's screen. Ask him to open the backdoor (M-x
backdoor-codex or M-x backdoor-claude; the mode line shows B/D), repeat
the keys that show the bug, and close it with the same command. Then read
~/.chezemax/backdoor.txt (also the buffer *backdoor* while open). Each
opening is also kept, never overwritten, in
~/.chezemax/recordings/backdoor-DATE-TIME.txt; backdoor.txt is the
latest of them. It starts with a header that is never dropped: the
date, the options in effect, any option not understood, the front end,
the screen and the window. Then one line per key (#N KEY pt= page= cur=ROW,COL size= BUFFER,
and with `time` its milliseconds, with `alloc` its page faults), and,
indented under it, what the key changed that is watched and who changed it:
"page 0 -> 8 by the command (forward-page)", "... in fe-set-point (a C
function a script called) during the command", "... by the C core during
the display, before a script called hook-text (23 changes)", and the
display's own reasons ("display BUF: page A -> B, point P at or past the
page's end E (as last drawn): point on the last row"). Identical
consecutive key lines collapse ("#65..72 ... (8 times)"). The guard and
reframe notes of src/display.c remain.

Configure it for the diagnosis BEFORE Eduardo opens it: write
~/.chezemax/backdoor-codex.conf (Claude: backdoor-claude.conf; both:
backdoor.conf), one option a line, # comments:

    lines N                  lines kept, header included (20-5000; 120)
    mouse off|clicks|all     clicks: presses, releases, drags, wheel (default)
    repeats collapse|keep    (collapse)
    watch page point mark    or watch none (default: watch page)
    text N                   first N bytes each key inserted, escaped (0)
    time [MS]                ms of command and display; MS: slow keys only
    alloc                    page faults; buffer capacity and max resident
                             size when they change

The configuration is read when the backdoor opens. Closed, it holds no
memory and costs one test of an int per hook (main.c, display.c) and of a
NULL pointer around each C function a script calls (bridge.c). To record
more, add `if (backdoor_on) backdoor_note(...)` in C, or
`(fe-backdoor-note "text")` in a script; keep notes to one line and remove
ones no longer needed. tests/backdoor-guard.sh, tests/backdoor-config.sh
and tests/backdoor-recordings.sh show how to drive and read it in a PTY.

## Human tests: when someone runs a native-browser-sync script

Testers other than Eduardo (with another AI, on another machine) run
the scripts of demanding/native-browser-sync (README.md there). If one
asks for help:

- Before the test, make sure ~/.chezemax/backdoor-claude.conf is
  demanding/native-browser-sync/backdoor.conf (or backdoor-codex.conf,
  for Codex), and that the tester works on a copy of
  demanding/native-browser-sync/pt or demanding/native-browser-sync/en,
  never on the repository's files.
- After it, read the copies of the records (recordings/, one file per
  stage of natbrowser; backdoor-vsplit.txt) and the test files, and compare them with
  demanding/native-browser-sync/EXPECTED.md, step by step. Report each
  step as passed, failed, or not shown in the record, quoting the
  deciding lines, in the tester's language. Do not change the code from
  the tester's machine: the report, with the record, goes to Eduardo.
- The persistent reminder above is Eduardo's; with other people, leave
  it out.

Chezemax is an Emacs-inspired editor: a C core and Scheme scripts. It was
copied from Schememax (~/csand/c2s-cover/sbcl-rasp/schememax) on 1 November
2026 to replace femtoscheme with Schemer, the user's Chez-inspired compiler to
WasmGC, everywhere. Read README.md and PORT-TO-SCHEMER.md (the history of the
work) first.

- **There is no femtoscheme** (removed 27 November 2026). Every script is
  compiled by Schemer into chezemax.wasm; the C core calls it through
  Wasmtime (the hooks of src/hooks.c), in the terminal, the window and the
  browser. Scripts live in compiled/scripts/ (and scheme/theme.scm,
  scheme/languages/, which compiled/scripts/ORDER also compiles): write
  them in Chez's Scheme. compiled/compat.scm keeps older names the scripts
  still use (TABLE, PUT!, TRYCATCH); new code uses Chez's. The last commit
  with femtoscheme is the parent of the one that removed it.
- **Make Scheme faster in Schemer**, never by rewriting a script in C: users
  write their own scripts in Scheme.
- **Users build with only cc (GCC or clang) and make.** No Node.js, Python,
  conda, Haskell, Quicklisp, Roswell, ASDF, C++, Flatpak or Snap for users.
  Wasmtime's C API is fetched by `make` (tools/fetch-wasmtime.sh).
- **Users get both interfaces with clone + make.** Ordinary `make` and
  `make browser` install the portable files in `web/prebuilt/`; they must
  never invoke Emscripten, Node or Python. After changing browser/editor
  inputs, maintainers run `make browser-rebuild` and commit the resulting
  JS/Wasm bundle and SHA256SUMS together with the source changes. The
  manifest verifies authoritative inputs, excluding generated bridge output.
- **Backups** of edited files go in a `bkp/` folder beside the file, never
  beside the file itself. `bkp/` is ignored by git.
- **Git** only through git/gitcommit.sh and git/gitpush.sh, with the message
  in git/next-commit.txt and the paths to commit in git/next-commit-paths.txt
  (one a line; leave the user's own files out), so that `sh git/gitcommit.sh`
  alone is enough; push only when the user asks. This checkout publishes to
  https://github.com/FemtoEmacs/Femto-Emacs on master. Preserve history and
  the separate legacy, sbcl and windows branches.
- **Schememax and Browsered are separate products** (sbcl-rasp/schememax and
  ~/claude-sandbox/browsered). Do not change them from here, and do not
  change this folder from their sessions.
- **Never write to the user's documents** except on an explicit save; test
  with disposable files only.
- In Lisp code, do not muffle warnings: use declarations (declaim).

- **The bridge** (compiled/bridge.scm, src/bridge.c): compiled Scheme
  declares C functions with Chez's `foreign-procedure`; the C core calls
  Scheme hooks by number (`bridge-hook!`, `BRIDGE_HOOK_...` in bridge.h).
  Each side copies its arguments out of the mailbox before doing anything
  else: calls nest. Never edit src/bridge-functions.c or
  compiled/editor-functions.scm by hand: `make` generates them from
  src/editor-functions.def. Keep Scheme hot paths free of variadic calls, `apply`,
  `guard` and `string->utf8`/`utf8->string` until Schemer's prelude makes
  them cheap (PORT-TO-SCHEMER.md, Progress).
- The compiled program sees every event; what it does not handle is the C
  core's. Without chezemax.wasm the editor says why and stops (src/start.c).
- Tests of the scripts' procedures: tests/scripts-cases.scm, compared with
  the answers recorded in tests/scripts-expected.txt (make check-scripts).
  The hooks one by one: chezemax --test (src/test-hooks.c).

The notes below were Schememax's, and still hold.

## Native compiled Scheme integration

Read README.md and schemer/README.md. The user authorized the Schemer/Wasmtime
migration, retaining legacy handlers temporarily and requiring no Node.js.

- The C editor stays native. Schemer compiles compatible code to WasmGC;
  Wasmtime is embedded through its C API. Never introduce a JavaScript engine
  or a Node dependency, including in the permanent tests or build scripts.
- Keep the compiler isolated from editor macros. schemer-compile runs the
  self-hosted schemer/compiler.wasm through Wasmtime, with direct process arguments.
  Never interpolate source or paths into shell commands.
- Use finalized exception handling for Wasmtime. Browsers accepting legacy
  `try`/`catch` does not prove a module will validate in the native runtime.
- Native editor offsets and legacy LENGTH on strings count UTF-8 bytes.
  Preserve that adaptation for compiled command bodies; ordinary user code
  keeps R7RS semantics. Do not pass opaque native objects or procedures over
  the text callback protocol; select compatibility before execution.
- Never retry a failed compiled editing operation in the interpreter: it may
  already have changed a buffer, saved a file or run a process.
- Wasmtime GC values retained in C must be rooted and explicitly unrooted.
  Free retained modules and cache buffers on shutdown.
- Back up changed existing files in a sibling bkp/ folder. The complete
  pre-migration editor backup is under the repository's bkp/ folder.
- Run make, make check, make check-ui, and make check-selfhost. make check includes ten compiler
  fixtures and native integration checks; all use C, Scheme and shell.
- Test editor keyboard, prompt and file-save behavior with disposable files.
  Do not use real user documents or contact live assistant providers.
- Wasmtime supports Linux/macOS/Windows, but do not describe the existing
  terminal/GUI C code as ported to an OS until it has been built and tested.

Help-menu wrappers menu-chatgpt/menu-claude pass native procedures to
call-in-window-of. Keep this higher-order operation on the compatibility
path in command compilation and expression evaluation; a procedure is not
readable data for the text RPC bridge. Native assistant entry points remain
compatible too.

Save As uses getfilename_default for editable current filenames and real
filename completion; never route it back through generic getinput. Browsered
must wrap getfilename_default as well as getfilename so unnamed buffers use
the remembered browser folder. Test existing and unnamed buffers, directory
and filename TAB completion, Unicode and cancellation without disk writes.

## Stress-test handoff

Read `tests/STRESS-TESTS.md` before implementing or running the four native
stress suites. It records the invariants, runtime limits, sanitizer scope,
replay artifacts and the distinction between implemented and planned tests.

## Persistent reminder (Darius' servant): repository traffic

Whenever Eduardo asks you to inspect or work on this repository, include
an updated clone and release-download report in your response. Read the
traffic-logs branch and, when authorized GitHub CLI access is available,
refresh the traffic and release APIs. Report the covered dates, total
clones, GitHub's exact unique-cloner count, release-asset download totals
and changes since an earlier saved snapshot when available. Distinguish
installer downloads from checksum/document downloads. State missing or
stale data explicitly; never count an API error as zero or sum daily
unique counts as unique people. Clones/downloads include automation and
repeat activity. See .github/TRAFFIC.md and the Track Daily Traffic
workflow. Keep this duty until Eduardo retires it. Do not copy a broad
personal login token into workflow secrets; scheduled clones/views use
a separately scoped TRAFFIC_TOKEN with Administration: read.
