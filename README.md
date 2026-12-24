# Chezweb, simply Emacs

Chezweb is a small Emacs-style editor with terminal, graphical and browser
interfaces. Its C core runs editing commands written in compiled Scheme.

**Current version: 1.41.6**, shown in the editor as **1.42-4**
(four bugs to 1.42). This release adds differential testing between builds,
keeps buffer text after a failed reload or recovery, and preserves the cause
of an automatic-save failure.

## Download

Installers are published after all required platform checks pass.

[Chezweb 1.41.6 release, sources and checksums](https://github.com/FemtoEmacs/Femto-Emacs/releases/tag/v1.41.6)

- [Windows x86-64: Chezweb-1.41.6-Windows-x86_64-Setup.exe](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.41.6/Chezweb-1.41.6-Windows-x86_64-Setup.exe)
- [Linux AMD64 (Intel/AMD): chezweb_1.41.6_amd64.deb](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.41.6/chezweb_1.41.6_amd64.deb)
- [Linux ARM64: chezweb_1.41.6_arm64.deb](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.41.6/chezweb_1.41.6_arm64.deb)

**Windows:** run the installer. It installs for your account and adds
Chezweb, Chezweb GUI and Uninstall to the Start menu.

**Ubuntu 22.04+ or Debian 12+:** download the package for your processor
(`dpkg --print-architecture` identifies it), then install it:

```sh
sudo apt install ./chezweb_1.41.6_amd64.deb
```

For ARM64, use `chezweb_1.41.6_arm64.deb` instead. Start `chezweb` in a
terminal or choose Chezweb from the applications menu.

## Build on macOS or Linux

The same commands work on **macOS Apple Silicon and Intel**.
Download the [1.41.6 source archive](https://github.com/FemtoEmacs/Femto-Emacs/releases/download/v1.41.6/Chezweb-1.41.6-source.tar.gz)
or clone this repository.

Install the build tools and **Emscripten before building Chezweb**.
Emscripten compiles the browser editor; the system C compiler builds the
native terminal and graphical versions.

- macOS: run `xcode-select --install`, then
  `brew install pkg-config sdl2 sdl2_ttf`.
- Debian/Ubuntu: run `sudo apt install build-essential libncurses-dev pkg-config curl xz-utils git libsdl2-dev libsdl2-ttf-dev`.

On **both Mac architectures and Linux**, follow the
[Emscripten SDK prerequisites](https://emscripten.org/docs/getting_started/downloads.html),
then install the version used by our Mac builds:

```sh
git clone https://github.com/emscripten-core/emsdk.git ~/emsdk
~/emsdk/emsdk install 4.0.20
~/emsdk/emsdk activate 4.0.20
source ~/emsdk/emsdk_env.sh
```

In each new terminal, run `source ~/emsdk/emsdk_env.sh` before building.

Check that Emscripten is available in the terminal you will use:

```sh
emcc --version
```

Then build the browser editor and native versions together:

```sh
git clone https://github.com/FemtoEmacs/Femto-Emacs.git ~/chezmoi
cd ~/chezmoi
make browser-rebuild && make && make check
./chezweb notes.md
```

The same sequence works on macOS Apple Silicon, macOS Intel and Linux.
`make browser-rebuild` compiles the browser editor and refreshes its bundle;
`make` builds the native versions and installs the browser files;
`make check` runs the automated tests. The verified Wasmtime runtime is
downloaded during the build.

`./chezweb --gui notes.md` opens the graphical window; `C-c d` opens the
browser editor in Google Chrome. On macOS, `make app` creates Chezweb.app.

An unchanged release also includes a ready-made browser bundle: users who
want to use it without installing Emscripten can run `make && make check`.

Keep the executable, its scripts, and runtime. To run it from any
folder, add the checkout folder to your PATH. For example, from that
folder on macOS:

```sh
echo "export PATH=\"$(pwd):\$PATH\"" >> ~/.zshrc
```

On Linux with bash, use `~/.bashrc` instead. Open a new terminal afterward.

## Start editing

`C-` means Ctrl; `M-` means Alt/Option, or press Esc before the next key.

- `C-x C-f`: open a file. `C-x C-s`: save. `C-x C-c`: quit.
- `C-SPC`: set the selection start. Move, then `M-w` copies or `C-w` cuts;
  `C-y` pastes. `C-/` undoes.
- `C-s` / `C-r`: search forward / backward. `C-g`: cancel.
- `M-x`: run a named command. `C-h`: open help.
- `C-]`: toggle Vim-style normal mode. `:x NAME` or `:NAME` runs an M-x command.
- `M-x term`: open a shell. `C-c C-j`: copy mode; `C-c C-k`: return to the shell.
- `C-c d`: open the browser editor in Google Chrome.

Settings go in `~/.chezemax/init.scm`. For grammar checking, unpack
[LinkGram](https://github.com/FemtoEmacs/linkgram/releases/latest) into
`~/linkgram` or [RASP](https://github.com/FemtoEmacs/sbcl-rasp/releases/latest)
into `~/sbcl-rasp`, then use `M-x toggle-linkgrammar` or `M-x toggle-rasp`.
`M-x linkgram-help` explains installation and use.

## Guides and tests

- [User guide](docs/chezweb-guide.md) and [terminal guide](docs/chezweb-shell.md).
- [Auto-save](demanding/dem-autosave.gls) and [backups](demanding/dem-backup.gls).
- [Human tests](demanding/dem-read-me.gls) and [native/browser interaction tests](demanding/native-browser-sync/README.md).
- [Repeat the four stress experiments](tests/reports/RUNNING.md): random-walk fuzzing,
  long-session memory, algorithmic complexity, and shard/clipboard boundaries.
  AddressSanitizer checks memory access; UndefinedBehaviorSanitizer checks
  invalid C operations. Linux LeakSanitizer checks for unreachable allocations.
- [Test reports](tests/reports/README.md). `make check` runs the shorter automated
  regressions; the stress guide explains how to run the full experiments.
