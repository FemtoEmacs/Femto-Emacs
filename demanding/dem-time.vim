" dem-time.vim -- for the demanding tests in Neovim (or Vim): colors on,
" and :T KEYS runs the normal-mode KEYS and shows how long they took,
" the redraw included.  Start:  nvim --clean -S dem-time.vim FILE
syntax on
command! -nargs=1 T let s:t = reltime() | exe 'normal! ' . <q-args> | redraw | echo <q-args> . ': ' . reltimestr(reltime(s:t)) . ' s'
