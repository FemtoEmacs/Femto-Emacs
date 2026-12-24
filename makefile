# C-owned editor; its scripts are compiled Scheme (Schemer) run by Wasmtime;
# optional native GUI.
.DEFAULT_GOAL := all
CC ?= cc
CFLAGS ?= -O2 -Wall -std=gnu11
CPPFLAGS += -Isrc
UNAME_S := $(shell uname -s)
PKG_CONFIG ?= pkg-config
HOST_TARGET = $(shell CC="$(CC)" sh tools/host-platform.sh)
ifeq ($(UNAME_S),Darwin)
CURSES_CFLAGS ?=
CURSES_LIBS ?= -lncurses
PDF_LIBS = -framework CoreGraphics -framework ImageIO -framework CoreFoundation
else
CURSES_CFLAGS ?= $(shell $(PKG_CONFIG) --cflags ncursesw 2>/dev/null)
CURSES_LIBS ?= $(shell $(PKG_CONFIG) --libs ncursesw 2>/dev/null || echo -lncursesw)
endif
SDL_CFLAGS := $(shell $(PKG_CONFIG) --cflags sdl2 SDL2_ttf 2>/dev/null)
SDL_LIBS := $(filter-out -lSDL2main,$(shell $(PKG_CONFIG) --libs sdl2 SDL2_ttf 2>/dev/null))
# All C sources live in src/. term.c and gui.c are the two screen backends;
# app.c is compiled twice (terminal and GUI).
# irene-dixe.c is a program of its own (the C-c p plot window).
CORE = $(filter-out src/term.c src/gui.c src/app.c src/irene-dixe.c,$(wildcard src/*.c))
OBJECTS = $(CORE:.c=.o)
WASMTIME_ROOT ?= runtime/wasmtime
CPPFLAGS += -I$(WASMTIME_ROOT)/include
WASMTIME_LIBS = -L$(WASMTIME_ROOT)/lib -lwasmtime -Wl,-rpath,'$$ORIGIN/runtime/wasmtime/lib'
ifeq ($(UNAME_S),Darwin)
WASMTIME_LIBS = -L$(WASMTIME_ROOT)/lib -lwasmtime -Wl,-rpath,@loader_path/runtime/wasmtime/lib
endif
ifneq ($(filter CYGWIN%,$(UNAME_S)),)
WASMTIME_LIBS = -L$(WASMTIME_ROOT)/lib -lwasmtime
GUI_LDFLAGS = -mwindows
endif
OBJECTS += schemer/native-host.o
# libvterm (libvterm/, bundled source): the terminal emulator of M-x term
CPPFLAGS += -Ilibvterm/include
VTERM_OBJECTS = $(patsubst %.c,%.o,$(wildcard libvterm/src/*.c))
OBJECTS += $(VTERM_OBJECTS)
$(VTERM_OBJECTS): libvterm/include/vterm.h libvterm/src/vterm_internal.h
# forkpty: in libutil on Linux and the BSDs, in libSystem on macOS
ifneq ($(filter Darwin CYGWIN%,$(UNAME_S)),)
PTY_LIBS =
else
PTY_LIBS = -lutil
endif
.PHONY: all check check-compiled check-library check-scripts check-compile-scripts fetch-wasmtime clean
fetch-wasmtime:
	CC="$(CC)" WASMTIME_ROOT="$(WASMTIME_ROOT)" sh tools/fetch-wasmtime.sh
$(WASMTIME_ROOT)/include/wasmtime.h:
	CC="$(CC)" WASMTIME_ROOT="$(WASMTIME_ROOT)" sh tools/fetch-wasmtime.sh
schemer/native-host.o: $(WASMTIME_ROOT)/include/wasmtime.h
all: check-build schemer-compile schemer/compiler.cwasm chezemax chezemax.wasm chezemax.cwasm $(if $(SDL_LIBS),chezemax-gui irene-dixe)

.PHONY: check-build check-platform show-config
check-build:
	CC="$(CC)" CPPFLAGS="$(CPPFLAGS)" CFLAGS="$(CFLAGS)" LDFLAGS="$(LDFLAGS)" CURSES_CFLAGS="$(CURSES_CFLAGS)" CURSES_LIBS="$(CURSES_LIBS)" sh tools/check-build.sh
show-config:
	@echo "Platform: $(HOST_TARGET)"
	@echo "Compiler: $(CC)"
	@echo "Terminal libraries: $(CURSES_LIBS)"
	@echo "SDL interface: $(if $(SDL_LIBS),enabled,not installed; terminal only)"
check-platform:
	sh tests/platform.sh
# The check runs once even with make -j; no architecture-specific -f file.
$(OBJECTS) src/term.o src/app.o src/gui.o src/app-gui.o: | check-build
src/term.o: src/term.c src/screen.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(CURSES_CFLAGS) -c $< -o $@

# The compiled Scheme program (PORT-TO-SCHEMER.md): compiled/*.scm and the
# scripts, in this order, compiled by Schemer (about two minutes).  The C
# core loads it at start-up, and it runs the editor (src/start.c).
# compiled/scripts/ORDER lists the scripts in the order they load.
# compiled/PROGRAM lists the files (tools/program-files.awk expands it);
# chezemax --compile-scripts compiles the same, with your code in
# ~/.chezemax/users, into ~/.chezemax (src/compile-scripts.c).
COMPILED := $(shell awk -f tools/program-files.awk compiled/PROGRAM)
chezemax.wasm: $(COMPILED) compiled/PROGRAM compiled/scripts/ORDER schemer-compile schemer/compiler.wasm schemer/compiler.cwasm
	sh tools/build-program.sh $@ $(COMPILED)
# its machine code, made once: the editor starts without translating it
chezemax.cwasm: chezemax.wasm schemer-compile
	./schemer-compile --machine-code chezemax.wasm $@
# the compiler's machine code: without it, every compilation would begin
# by translating the compiler (some 17 s) before compiling (about one)
schemer/compiler.cwasm: schemer/compiler.wasm schemer-compile
	./schemer-compile --machine-code schemer/compiler.wasm $@
# Both sides of the bridge to the C core's functions are generated from
# src/editor-functions.def (awk only)
src/bridge-functions.c: src/editor-functions.def tools/gen-bridge.awk
	awk -f tools/gen-bridge.awk src/editor-functions.def > $@
compiled/editor-functions.scm: src/editor-functions.def tools/gen-bridge-scheme.awk
	awk -f tools/gen-bridge-scheme.awk src/editor-functions.def > $@
src/bridge.o src/bridge-functions.o src/compiled-program.o: src/bridge.h schemer/native-host.h
chezemax: $(OBJECTS) src/term.o src/app.o schemer-compile
	$(CC) $(LDFLAGS) $(OBJECTS) src/term.o src/app.o $(CURSES_LIBS) $(PDF_LIBS) $(WASMTIME_LIBS) $(PTY_LIBS) -lm -o $@
chezemax-gui: $(OBJECTS) src/gui.o src/app-gui.o schemer-compile
	$(CC) $(LDFLAGS) $(GUI_LDFLAGS) $(OBJECTS) src/gui.o src/app-gui.o $(SDL_LIBS) $(PDF_LIBS) $(WASMTIME_LIBS) $(PTY_LIBS) -lm -o $@
irene-dixe: src/irene-dixe.c
	$(CC) $(CFLAGS) $(SDL_CFLAGS) $< $(LDFLAGS) $(SDL_LIBS) -lm -o $@
src/gui.o: src/gui.c src/screen.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(SDL_CFLAGS) -c $< -o $@
src/app-gui.o: src/app.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -DSBEMACS_GUI -c $< -o $@
src/assistant.o src/pdf-pages.o: src/pdf-pages.h
$(CORE:.c=.o) src/term.o src/gui.o src/app.o src/app-gui.o: src/header.h src/public.h
schemer/native-host.o: schemer/native-host.c schemer/native-host.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
%.o: %.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
tests/native-host-test: tests/native-host-test.c schemer/native-host.o
	$(CC) $(CPPFLAGS) $(CFLAGS) $< schemer/native-host.o $(WASMTIME_LIBS) -Wl,-rpath,$(abspath $(WASMTIME_ROOT))/lib -lm -o $@
check-compiled: chezemax tests/native-host-test
	sh tests/run-compiled.sh
tests/bridge-test: tests/bridge-test.c src/bridge.o schemer/native-host.o
	$(CC) $(CPPFLAGS) $(CFLAGS) $< src/bridge.o schemer/native-host.o $(WASMTIME_LIBS) -Wl,-rpath,$(abspath $(WASMTIME_ROOT))/lib -lm -o $@
check-bridge: chezemax tests/bridge-test schemer-compile
	sh tests/run-bridge.sh
check-library: schemer-compile tests/native-host-test
	sh tests/run-library.sh
# the scripts' own procedures, case by case, against the answers recorded
# in tests/scripts-expected.txt (femtoscheme's, while it was there)
check-scripts: chezemax schemer-compile
	sh tests/run-scripts.sh
# chezemax --compile-scripts and M-x compile-scripts (a few minutes each)
check-compile-scripts: chezemax chezemax.wasm schemer/compiler.cwasm
	sh tests/run-compile-scripts.sh
check: check-history check-gc-allocation check-platform check-browser-assets-test check-web-toolchain-test chezemax check-compiled check-bridge check-library check-scripts
	./chezemax --eval '(+ 20 22)' | grep -x 42
	./chezemax --eval '(get-version-string)' | grep 'compiled Scheme'
	! ./chezemax --eval '(error "expected test error")'
	sh tests/run-editor.sh
	sh tests/run-read-mode.sh
	sh tests/run-compile-scripts.sh
clean:
	rm -f src/*.o schemer/*.o tests/native-host-test tests/gc-allocation-test tests/fileprompt-test tests/filename-completion-test chezemax chezemax-gui irene-dixe tests/search-test chezemax.wasm chezemax.cwasm schemer/compiler.cwasm tests/bridge-test

.PHONY: app
app: chezweb-gui irene-dixe chezemax.wasm chezemax.cwasm browser
	rm -rf Chezweb.app/Contents/MacOS/scheme
	rm -rf Chezweb.app/Contents/MacOS/femtoscheme
	mkdir -p Chezweb.app/Contents/MacOS/ttfy Chezweb.app/Contents/MacOS/Chinese \
	    Chezweb.app/Contents/MacOS/scheme/languages
	cp packaging/Info.plist Chezweb.app/Contents/Info.plist
	cp chezweb-gui Chezweb.app/Contents/MacOS/chezweb-gui.new
	mv -f Chezweb.app/Contents/MacOS/chezweb-gui.new Chezweb.app/Contents/MacOS/chezweb-gui
	cp irene-dixe Chezweb.app/Contents/MacOS/irene-dixe.new
	mv -f Chezweb.app/Contents/MacOS/irene-dixe.new Chezweb.app/Contents/MacOS/irene-dixe
	# the files of scheme/ that compiled/scripts/ORDER compiles
	cp scheme/theme.scm Chezweb.app/Contents/MacOS/scheme/
	cp scheme/languages/*.scm Chezweb.app/Contents/MacOS/scheme/languages/
	cp ttfy/plots-guidelines.md Chezweb.app/Contents/MacOS/ttfy/
	cp Chinese/pinyin.txt Chinese/lianxiang.txt Chinese/README.md Chezweb.app/Contents/MacOS/Chinese/
	rm -f Chezweb.app/Contents/MacOS/schemer/native-compile.scm \
	    Chezweb.app/Contents/MacOS/schemer/page.scm
	cp schemer-compile Chezweb.app/Contents/MacOS/schemer-compile
	cp chezemax.wasm chezemax.cwasm Chezweb.app/Contents/MacOS/
	mkdir -p Chezweb.app/Contents/MacOS/runtime/wasmtime/lib Chezweb.app/Contents/MacOS/schemer
	cp $(WASMTIME_ROOT)/lib/libwasmtime.dylib Chezweb.app/Contents/MacOS/runtime/wasmtime/lib/
	cp schemer/*.scm schemer/compiler.wasm schemer/compiler.cwasm Chezweb.app/Contents/MacOS/schemer/
	# the program's sources, for chezemax --compile-scripts
	rm -rf Chezweb.app/Contents/MacOS/compiled
	mkdir -p Chezweb.app/Contents/MacOS/compiled/scripts
	cp compiled/PROGRAM compiled/*.scm Chezweb.app/Contents/MacOS/compiled/
	cp compiled/scripts/ORDER compiled/scripts/*.scm Chezweb.app/Contents/MacOS/compiled/scripts/
	cp $(WASMTIME_ROOT)/LICENSE Chezweb.app/Contents/MacOS/runtime/wasmtime/
	mkdir -p Chezweb.app/Contents/MacOS/build
	cp chezweb-server Chezweb.html Chezweb.app/Contents/MacOS/
	cp build/chezweb.js build/chezweb.wasm Chezweb.app/Contents/MacOS/build/
	mkdir -p Chezweb.app/Contents/Resources/browser-licenses
	cp web/prebuilt/licenses/* Chezweb.app/Contents/Resources/browser-licenses/

# A Debian/Ubuntu package of what was built here (tools/make-deb.sh):
# build/deb/chezweb_VERSION_ARCH.deb.  For maintainers and the workflow
# .github/workflows/linux-deb.yml; it needs dpkg-dev and SDL2.
.PHONY: deb
deb: chezweb chezweb-gui irene-dixe chezweb-server schemer-compile chezemax.wasm chezemax.cwasm browser
	sh tools/make-deb.sh

.PHONY: check-filename-completion
check-filename-completion:
	$(CC) $(CPPFLAGS) $(CFLAGS) tests/filename-completion.c src/complete.c src/fileprompt.c -o tests/filename-completion-test
	./tests/filename-completion-test

.PHONY: check-ui
check-ui: chezemax chezweb browser
	sh tests/terminal-hover.sh
	sh tests/run-spawn.sh
	sh tests/run-browser-launch.sh
	$(CC) $(CPPFLAGS) $(CFLAGS) tests/filename-completion.c src/complete.c src/fileprompt.c -o tests/filename-completion-test
	./tests/filename-completion-test
	$(CC) $(CFLAGS) tests/fileprompt.c src/fileprompt.c -o tests/fileprompt-test
	./tests/fileprompt-test
	$(CC) $(CFLAGS) tests/search.c src/search.c -o tests/search-test
	./tests/search-test
	sh tests/provider-protocol.sh
	sh tests/ttfy-protocol.sh

# The compiler is compiled Scheme hosted by Wasmtime.
schemer-compile: schemer/compiler-driver.c schemer/native-host.o schemer/native-host.h
	$(CC) $(CPPFLAGS) $(CFLAGS) schemer/compiler-driver.c schemer/native-host.o $(WASMTIME_LIBS) -lm -o $@
.PHONY: rebuild-compiler check-selfhost
rebuild-compiler: schemer-compile
	sh schemer/build-compiler.sh
check-selfhost: schemer-compile tests/native-host-test
	sh tests/selfhost-compiler.sh

include web/makefile.inc

# Both interfaces are available after the same make on macOS and Linux.
# The browser bundle is portable WebAssembly, shipped with the source.
all: chezweb $(if $(SDL_LIBS),chezweb-gui) browser

.PHONY: check-web-toolchain-test
check-web-toolchain-test:
	sh tests/emcc-toolchain.sh

.PHONY: check-browser-assets-test
check-browser-assets-test:
	sh tests/browser-assets.sh

.PHONY: check-read-mode
check-read-mode: chezemax chezemax.wasm chezemax.cwasm
	sh tests/run-read-mode.sh

.PHONY: check-gc-allocation
check-gc-allocation: schemer-compile tests/gc-allocation-test
	sh tests/run-gc-allocation.sh
tests/gc-allocation-test: tests/gc-allocation.c schemer/native-host.o
	$(CC) $(CPPFLAGS) $(CFLAGS) $< schemer/native-host.o $(WASMTIME_LIBS) -Wl,-rpath,$(abspath $(WASMTIME_ROOT))/lib -lm -o $@

# Optional research tooling: never dependencies of ordinary make/check.
.PHONY: lean-checker check-lean check-lean-native
lean-checker:
	$(MAKE) -C Lean
check-lean:
	$(MAKE) -C Lean check audit
check-lean-native: chezemax chezemax.wasm chezemax.cwasm
	$(MAKE) -C Lean native-check

# The native stress driver is included by the tester translation unit.
src/chez-tester.o: src/chez-edit-tester.h src/chez-search-tester.h

.PHONY: check-history check-lean-edit
check-history: chezemax schemer-compile
	sh tests/history-limits.sh
check-lean-edit: chezemax chezemax.wasm chezemax.cwasm
	$(MAKE) -C Lean edit-check

.PHONY: check-lean-search
check-lean-search: chezemax chezemax.wasm chezemax.cwasm
	$(MAKE) -C Lean search-check

# Native browser persistence helpers are included by the bridge.
src/browser-launch.o: src/browser-save.h

# Vertical motion without word wrapping must land on UTF-8 boundaries.
ifeq ($(UNAME_S),Darwin)
NAV_TEST_LDFLAGS = -Wl,-dead_strip
else
NAV_TEST_LDFLAGS = -Wl,--gc-sections
endif
# PE linkers retain public routines; LTO removes unused test-only dependencies.
NAV_TEST_CFLAGS = -ffunction-sections -fdata-sections
ifneq ($(filter CYGWIN%,$(UNAME_S)),)
NAV_TEST_CFLAGS += -flto -fwhole-program
NAV_TEST_LDFLAGS += -Wl,--exclude-all-symbols
endif
.PHONY: check-navigation
check-navigation:
	@set -eu; work=$$(mktemp -d "$${TMPDIR:-/tmp}/chezweb-navigation.XXXXXX"); \
	  trap 'rm -rf "$$work"' EXIT HUP INT TERM; \
	  $(CC) $(CFLAGS) $(NAV_TEST_CFLAGS) -Isrc tests/unwrapped-navigation.c tests/no-terminal.c src/display.c src/width.c src/narrow.c src/fold.c $(NAV_TEST_LDFLAGS) -o "$$work/check"; \
	  "$$work/check"
check: check-navigation

.PHONY: check-utf8-input
check-utf8-input:
	@set -eu; work=$$(mktemp -d "$${TMPDIR:-/tmp}/chezweb-utf8-input.XXXXXX"); \
	  trap 'rm -rf "$$work"' EXIT HUP INT TERM; \
	  $(CC) $(CFLAGS) $(NAV_TEST_CFLAGS) -Isrc -Deditor_mouse_event=input_test_mouse -DkeyboardDefinition=input_test_undefined -c src/key.c -o "$$work/key.o"; \
	  $(CC) $(CFLAGS) $(NAV_TEST_CFLAGS) -Isrc tests/utf8-input.c tests/no-terminal.c "$$work/key.o" src/command.c src/gap.c src/display.c src/width.c src/buffer.c src/narrow.c src/fold.c $(NAV_TEST_LDFLAGS) -o "$$work/check"; \
	  "$$work/check"
check: check-utf8-input

.PHONY: check-utf8-typing
check-utf8-typing: chezemax chezemax.wasm chezemax.cwasm
	sh tests/utf8-typing.sh
check: check-utf8-typing

.PHONY: check-chinese-input
check-chinese-input: chezemax chezemax.wasm chezemax.cwasm
	sh tests/chinese-input.sh
check: check-chinese-input

.PHONY: check-korean-input
check-korean-input: chezemax chezemax.wasm chezemax.cwasm
	sh tests/korean-input.sh
check: check-korean-input

.PHONY: check-latex-export
check-latex-export: chezemax chezemax.wasm chezemax.cwasm
	sh tests/latex-export.sh
check: check-latex-export

.PHONY: check-terminal
check-terminal: chezemax chezemax.wasm chezemax.cwasm
	sh tests/terminal.sh
check: check-terminal

.PHONY: check-ghost-window
check-ghost-window: chezemax chezemax.wasm chezemax.cwasm
	sh tests/ghost-window.sh
check: check-ghost-window

.PHONY: check-line-motion
check-line-motion: chezemax chezemax.wasm chezemax.cwasm
	sh tests/line-motion.sh
check: check-line-motion

.PHONY: check-vsplit
check-vsplit: chezemax chezemax.wasm chezemax.cwasm
	sh tests/vsplit.sh
check: check-vsplit

.PHONY: check-kill-buffer
check-kill-buffer: chezemax chezemax.wasm chezemax.cwasm
	sh tests/kill-buffer.sh
check: check-kill-buffer

.PHONY: check-stray-number
check-stray-number: chezemax chezemax.wasm chezemax.cwasm
	sh tests/stray-number.sh
check: check-stray-number

.PHONY: check-accent-motion
check-accent-motion: chezemax chezemax.wasm chezemax.cwasm
	sh tests/accent-motion.sh
check: check-accent-motion

.PHONY: check-cluster-motion
check-cluster-motion: chezemax chezemax.wasm chezemax.cwasm
	sh tests/cluster-motion.sh
check: check-cluster-motion

# The grammar checker (compiled/scripts/grammar.scm): off costs nothing;
# C-x m and C-x l with a stand-in for RASP's splitter
.PHONY: check-grammar
check-grammar: chezemax chezemax.wasm chezemax.cwasm
	sh tests/grammar.sh
check: check-grammar

.PHONY: check-backup
check-backup: chezemax chezemax.wasm chezemax.cwasm
	sh tests/backup.sh
check: check-backup

.PHONY: check-sexp-scan
check-sexp-scan: chezemax chezemax.wasm chezemax.cwasm
	sh tests/sexp-scan.sh
check: check-sexp-scan

# The speed of the commands on a small and a large file: a few minutes,
# so not part of make check (tests/speed.sh)
.PHONY: check-speed
check-speed: chezemax chezemax.wasm chezemax.cwasm
	sh tests/speed.sh

.PHONY: check-esc-nul
check-esc-nul: chezemax chezemax.wasm chezemax.cwasm
	sh tests/esc-nul.sh
check: check-esc-nul

.PHONY: check-sexp-speed
check-sexp-speed: chezemax chezemax.wasm chezemax.cwasm
	sh tests/sexp-speed.sh
check: check-sexp-speed

.PHONY: check-shards
check-shards: chezemax chezemax.wasm chezemax.cwasm
	sh tests/shards.sh
check: check-shards

.PHONY: check-visit-memory
check-visit-memory: chezemax chezemax.wasm chezemax.cwasm
	sh tests/visit-memory.sh
check: check-visit-memory

.PHONY: check-stray-bytes
check-stray-bytes: chezemax chezemax.wasm chezemax.cwasm
	sh tests/stray-bytes.sh
check: check-stray-bytes

.PHONY: check-mouse-prefix
check-mouse-prefix: chezemax chezemax.wasm chezemax.cwasm
	sh tests/mouse-prefix.sh
check: check-mouse-prefix

.PHONY: check-windows-paths
check-windows-paths:
	$(CC) $(CFLAGS) -DCHEZWEB_WINDOWS_PATHS tests/windows-paths.c src/fileprompt.c -o tests/windows-paths-test
	./tests/windows-paths-test
	$(CC) $(CFLAGS) tests/windows-paths.c src/fileprompt.c -o tests/windows-paths-test
	./tests/windows-paths-test
	rm -f tests/windows-paths-test
check: check-windows-paths

.PHONY: check-org-src-indent
check-org-src-indent: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-src-indent.sh
check: check-org-src-indent

.PHONY: check-org-quote
check-org-quote: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-quote.sh
check: check-org-quote

.PHONY: check-disk-changed
check-disk-changed: chezemax chezemax.wasm chezemax.cwasm
	sh tests/disk-changed.sh
check: check-disk-changed

.PHONY: check-polytonic
check-polytonic: chezemax chezemax.wasm chezemax.cwasm
	sh tests/polytonic.sh
check: check-polytonic

.PHONY: check-char-width
check-char-width: chezemax chezemax.wasm chezemax.cwasm
	sh tests/char-width.sh
check: check-char-width

.PHONY: check-backdoor-guard
check-backdoor-guard: chezemax chezemax.wasm chezemax.cwasm
	sh tests/backdoor-guard.sh
check: check-backdoor-guard
.PHONY: check-backdoor-config
check-backdoor-config: chezemax chezemax.wasm chezemax.cwasm
	sh tests/backdoor-config.sh
check: check-backdoor-config
.PHONY: check-backdoor-recordings
check-backdoor-recordings: chezemax chezemax.wasm chezemax.cwasm
	sh tests/backdoor-recordings.sh
check: check-backdoor-recordings
.PHONY: check-normal-mode
check-normal-mode: chezemax chezemax.wasm chezemax.cwasm
	sh tests/normal-mode.sh
check: check-normal-mode
.PHONY: check-compiler-stack
check-compiler-stack: schemer-compile chezemax chezemax.wasm chezemax.cwasm
	sh tests/compiler-flat-stack.sh
check: check-compiler-stack
.PHONY: check-yank-window
check-yank-window: chezemax chezemax.wasm chezemax.cwasm
	sh tests/yank-window.sh
check: check-yank-window
.PHONY: check-org-mode
check-org-mode: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-mode.sh
check: check-org-mode
.PHONY: check-org-goto
check-org-goto: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-goto.sh
check: check-org-goto
.PHONY: check-org-fold
check-org-fold: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-fold.sh
check: check-org-fold

.PHONY: check-markdown-blank-newline
check-markdown-blank-newline: chezemax chezemax.wasm chezemax.cwasm
	sh tests/markdown-blank-newline.sh
check: check-markdown-blank-newline

.PHONY: check-bracketed-paste
check-bracketed-paste: chezemax chezemax.wasm chezemax.cwasm
	sh tests/bracketed-paste.sh
check: check-bracketed-paste

.PHONY: check-paste-decoder
check-paste-decoder:
	@set -eu; work=$$(mktemp -d "$${TMPDIR:-/tmp}/chezweb-paste-decoder.XXXXXX"); \
	  trap 'rm -rf "$$work"' EXIT HUP INT TERM; \
	  $(CC) $(CFLAGS) $(NAV_TEST_CFLAGS) -DTERMINAL_PASTE_LIMIT=32 -Isrc tests/bracketed-paste.c tests/no-terminal.c src/command.c $(NAV_TEST_LDFLAGS) -o "$$work/check"; \
	  "$$work/check"
check: check-paste-decoder

.PHONY: check-speed-report check-comment-context
check-speed-report:
	sh tests/speed-report.sh
check-comment-context: chezemax chezemax.wasm chezemax.cwasm
	sh tests/comment-context.sh
check: check-speed-report check-comment-context

# M-; and the ``` / #+BEGIN_SRC languages, read by C (fe-syntax-open,
# fe-buffer-search), answer what reading the whole text before the line did
.PHONY: check-syntax-open
check-syntax-open: chezemax chezemax.wasm chezemax.cwasm
	sh tests/syntax-open.sh
check: check-syntax-open

# C-x C-e in an Org or Markdown block, after a lone " in the prose
.PHONY: check-org-eval
check-org-eval: chezemax chezemax.wasm chezemax.cwasm
	sh tests/org-eval.sh
check: check-org-eval

# M-q in Lean's /- -/ and C's /* */ comments
.PHONY: check-block-fill
check-block-fill: chezemax chezemax.wasm chezemax.cwasm
	sh tests/block-fill.sh
check: check-block-fill

# The editor built with AddressSanitizer and UndefinedBehaviorSanitizer, for
# tests/fuzz-editor.sh (make check-fuzz-editor).  Its objects are kept in
# build/sanitized/, apart from the editor's own.  Developers only.
SAN_FLAGS ?= -g -O1 -fsanitize=address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer
SAN_OBJECTS = $(patsubst %.c,build/sanitized/%.o,$(CORE) src/term.c src/app.c schemer/native-host.c)
build/sanitized/%.o: %.c src/header.h src/screen.h
	@mkdir -p $(dir $@)
	$(CC) $(CPPFLAGS) -std=gnu11 $(CURSES_CFLAGS) $(SAN_FLAGS) -c $< -o $@
chezemax-sanitized: $(SAN_OBJECTS) $(VTERM_OBJECTS) schemer-compile chezemax.wasm chezemax.cwasm
	$(CC) $(SAN_FLAGS) $(LDFLAGS) $(SAN_OBJECTS) $(VTERM_OBJECTS) $(CURSES_LIBS) $(PDF_LIBS) $(WASMTIME_LIBS) $(PTY_LIBS) -lm -o $@

# Random walks (21 November 2026).  check-fuzz-core: the C core under the
# sanitizers, a short run with a fixed seed and the walks that found faults
# (in make check).  check-fuzz-found: those faults of the whole editor, as
# fixed tests (in make check).  check-fuzz: five minutes of the C core with
# a new seed, then walks over the whole sanitized editor (developers; the
# first run compiles the checkpoints into it: some minutes more).
.PHONY: check-fuzz-core check-fuzz-found check-fuzz check-fuzz-editor
check-fuzz-core:
	sh tests/fuzz-core.sh
check-fuzz-found: chezemax chezemax.wasm chezemax.cwasm
	sh tests/fuzz-found.sh
check: check-fuzz-core check-fuzz-found
check-fuzz-editor: chezemax chezemax-sanitized
	sh tests/fuzz-editor.sh -n 10
# Deterministic simulation testing (23 December 2026): random walks of the
# whole editor in a simulated world (src/sim.c), each run twice and compared
.PHONY: check-sim-editor check-sim-harness
# CI runs the harness once, before builds, not once per platform.
check-sim-harness:
	sh tests/sim-harness-check.sh
SIM_TEST_FLAGS ?= -s 1 -n 10 -k 400
check-sim-editor: chezemax chezemax-sanitized
	sh tests/sim-editor.sh $(SIM_TEST_FLAGS)
# Differential testing (24 December 2026): the traces of 20 seeds, kept in
# build/traces-SYSTEM (Darwin, Linux, CYGWIN...); tests/sim-compare.sh
# compares those of two systems.
.PHONY: sim-traces
sim-traces: chezemax chezemax-sanitized
	rm -rf build/traces-$$(uname -s)
	sh tests/sim-editor.sh -s 1 -n 20 -k 300 -S -K build/traces-$$(uname -s)
# Faults of the disk as fixed tests ($CHEZWEB_SIM_FAULTS, 24 December 2026)
.PHONY: check-disk-faults
check-disk-faults: chezemax chezemax.wasm chezemax.cwasm
	sh tests/disk-faults.sh
check: check-disk-faults
# One buffer per file; a buffer killed in two windows (24 December 2026)
.PHONY: check-same-file check-kill-buffer-windows
check-same-file: chezemax chezemax.wasm chezemax.cwasm
	sh tests/same-file.sh
check-kill-buffer-windows: chezemax-sanitized chezemax.wasm chezemax.cwasm
	sh tests/kill-buffer-windows.sh
check: check-same-file check-kill-buffer-windows
check-fuzz: chezemax chezemax-sanitized
	sh tests/fuzz-core.sh -t 300
	sh tests/fuzz-editor.sh -n 10

# Long sessions (tests/endurance.sh, 22 November 2026): buffer churn, a
# terminal flooded and killed, megabytes through undo; the meters of
# src/meters.c read as curves.  Developers: some minutes, and the first run
# compiles the scenarios into the editor (some three minutes more).
# check-endurance-sanitized: the same under the sanitizers, LeakSanitizer
# included (Linux).
.PHONY: check-endurance check-endurance-sanitized
check-endurance: chezemax chezemax.wasm chezemax.cwasm
	sh tests/endurance.sh
check-endurance-sanitized: chezemax chezemax-sanitized
	sh tests/endurance.sh -a -n 1000 -u 30

# A cut and a yank of 21 MB cost one copy of the text: neither undo nor
# the kill ring copies what it cannot keep into the compiled program
# (tests/endurance.sh -t big; some seconds)
.PHONY: check-big-edit
# Cygwin GCC has no ASan/UBSan runtime; keep the native paste regression
# there. Linux and macOS additionally enforce exact allocation bounds.
BIG_EDIT_SANITIZED = $(if $(filter CYGWIN%,$(UNAME_S)),,chezemax-sanitized)
check-big-edit: chezemax $(BIG_EDIT_SANITIZED) chezemax.wasm chezemax.cwasm
	sh tests/endurance.sh -t big
ifeq ($(filter CYGWIN%,$(UNAME_S)),)
	ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 sh tests/endurance.sh -a -t big
else
	@echo 'ASan allocation check requires Linux/macOS; native Windows paste check passed'
endif
check: check-big-edit

# The classic traps of an editor, each key within 2 seconds: unclosed
# delimiters in 10 MB, a failing search in 50 MB, M-% of 100,000
# occurrences, a line of 5 MB, M-q on 50,000 words (tests/complexity.sh;
# a minute or two, so not part of make check; COMPLEXITY_LIMIT_MS)
.PHONY: check-complexity
check-complexity: chezemax chezemax.wasm chezemax.cwasm
	sh tests/complexity.sh all

# Where a file in shards is cut (a 4-byte character, a split s-expression,
# a line cut inside), and huge or malformed pastes (NUL bytes, surrogates,
# bytes that are not UTF-8; 15 and 50 MB).  make check runs the quick part
# of each; the whole of both takes a minute or two.
.PHONY: check-shard-boundary check-paste-stress check-boundaries-quick
check-shard-boundary: chezemax chezemax.wasm chezemax.cwasm
	sh tests/shard-boundary.sh
check-paste-stress: chezemax chezemax.wasm chezemax.cwasm
	sh tests/paste-stress.sh
check-boundaries-quick: chezemax chezemax.wasm chezemax.cwasm
	sh tests/shard-boundary.sh quick
	sh tests/paste-stress.sh quick
check: check-boundaries-quick

# Clipboard storage stays bounded even when realloc refuses to shrink.
.PHONY: check-clipboard-capacity
check-clipboard-capacity:
	sh tests/clipboard-capacity.sh
check: check-clipboard-capacity

.PHONY: check-strikethrough
check-strikethrough: chezemax chezemax.wasm
	sh tests/strikethrough.sh
check: check-strikethrough

.PHONY: check-grammar-diagnostics
check-grammar-diagnostics: chezemax schemer-compile
	sh tests/grammar-diagnostics.sh
check: check-grammar-diagnostics

.PHONY: check-cursor-position
check-cursor-position: chezemax chezemax.wasm chezemax.cwasm
	sh tests/cursor-position.sh
check: check-cursor-position

.PHONY: check-version-countdown
check-version-countdown: chezweb chezemax chezemax.wasm chezemax.cwasm
	sh tests/version-countdown.sh
check: check-version-countdown

.PHONY: check-normal-paren
check-normal-paren: chezemax chezemax.wasm chezemax.cwasm
	sh tests/normal-paren.sh
check: check-normal-paren

.PHONY: check-normal-ex
check-normal-ex: chezemax chezemax.wasm chezemax.cwasm
	sh tests/normal-ex.sh
check: check-normal-ex

.PHONY: check-mark-ring
check-mark-ring: chezemax chezemax.wasm chezemax.cwasm
	sh tests/mark-ring.sh
check: check-mark-ring

.PHONY: check-normal-tutorial
check-normal-tutorial: chezemax chezemax.wasm chezemax.cwasm
	sh tests/normal-tutorial.sh
check: check-normal-tutorial

.PHONY: check-search-yank
check-search-yank: chezemax chezemax.wasm chezemax.cwasm
	sh tests/search-yank.sh
check: check-search-yank
