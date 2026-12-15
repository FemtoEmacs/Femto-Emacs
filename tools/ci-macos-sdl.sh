#!/bin/sh
# CI-only SDL libraries for Intel Macs, where Homebrew no longer has bottles.
# Release archives include their FreeType/HarfBuzz sources: no dependency upgrades.
set -eu
prefix=${1:?Supply an isolated installation prefix}
command -v pkg-config >/dev/null
work=$(mktemp -d "${TMPDIR:-/tmp}/chezweb-ci-sdl.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
fetch() {
    curl -fsSL --retry 3 "$1" -o "$work/$2"
    printf '%s  %s\n' "$3" "$work/$2" | shasum -a 256 -c -
    tar -xzf "$work/$2" -C "$work"
}
fetch https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz sdl.tar.gz 5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
fetch https://github.com/libsdl-org/SDL_ttf/releases/download/release-2.24.0/SDL2_ttf-2.24.0.tar.gz ttf.tar.gz 0b2bf1e7b6568adbdbc9bb924643f79d9dedafe061fa1ed687d1d9ac4e453bfd
(cd "$work/SDL2-2.32.10"; ./configure --prefix="$prefix" --disable-static; make -j3; make install)
PATH="$prefix/bin:$PATH"
PKG_CONFIG_PATH="$prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export PATH PKG_CONFIG_PATH
(cd "$work/SDL2_ttf-2.24.0"; ./configure --prefix="$prefix" --disable-static; make -j3; make install)
pkg-config --modversion sdl2 SDL2_ttf
