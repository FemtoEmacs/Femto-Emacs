;;;; help.scm -- the keys, one page
;;;;
;;;; In Chez Scheme, compiled by Schemer: the port of scheme/extensions/
;;;; help.scm.
;;;;
;;;; C-c h, C-h or F1 shows this page ([?] on the mode line offers it,
;;;; ChatGPT and Claude: menu.scm).  The page is read-only (read-only.scm):
;;;; j k, the arrows, gg G, C-d C-u, / n and % move; i or [CLOSE]
;;;; returns to the page that asked for help, where the cursor was.  C-c r
;;;; and C-c g close it and ask Claude or ChatGPT (Codex) about that page.

(define *help-buffer* "*chezemax-help*")

;; The help page's mode line has [CLOSE] instead of [?] (menu.scm): help
;; from help would only reopen the page that is already shown.
(define *help-origin* #f)          ; (buffer-name . point) that asked for help

(define (help-page-p) (string=? (get-buffer-name) *help-buffer*))

(defcommand (help-close)
  "i or [CLOSE] on the help page: back to the page that asked for help."
  (let ((origin *help-origin*))
    (set! *help-origin* #f)
    (when (top-level-bound? '*vim-states*)
      (table-remove! (top-level-value '*vim-states*) *help-buffer*)
      (table-remove! (top-level-value '*vim-kinds*) *help-buffer*))
    (when (help-page-p)
      (select-buffer (if origin (car origin) "*scratch*")))
    (kill-buffer *help-buffer*)
    (when origin (goto-char (cdr origin)))
    (clear-message-line)
    #t))

(define *grammar-help-text*
  "Grammar checking: LinkGram and RASP

Ideally, install both parsers. Although you do not need both, RASP is more
robust out of the box. On the other hand, Codex and Claude can generate new
LinkGram rules more easily. N.B.

These two parsers work in Chezweb’s native terminal and graphical window
(for the browser, use Grammarly). They are initially off; enabling one
switches the other off. LinkGram can run without RASP—it uses RASP’s
sentence splitter when available; otherwise, it uses Chezweb’s simpler
splitting rule.

INSTALL
1. Download the package for your operating system.
   LinkGram: https://github.com/FemtoEmacs/linkgram/releases/latest
   RASP: https://github.com/FemtoEmacs/sbcl-rasp/releases/latest
2. Unpack it into your home folder. Keep all its files together.
   LinkGram goes in ~/linkgram. RASP goes in ~/sbcl-rasp.
   On Windows, your home folder is C:/Users/your-name.
   On Linux and macOS, ~ means your home folder.
   If you are installing from the releases, you do not need to compile the
   parsers.
3. In Chezweb, type M-x toggle-linkgrammar to use LinkGram,
   or M-x toggle-rasp to use RASP. Only one can be on at a time.

USE
C-x m  Select the sentence at the cursor.
C-x g  Check that sentence and open the results.
C-x r  Check the text you have selected and open the results.
C-x a  Add link: list the rules that would make LinkGram accept the
       sentence at the cursor. Type a number to add that rule, or q.
       Press C-x a there again to take the rule away.
C-x l  Record selected sentences that you know are correct.
       This saves examples for Claude or Codex to improve the grammar.
       LinkGram saves them in ~/.chezemax/lnkgram-correct.scm;
       RASP saves them in ~/.chezemax/rasp-correct.scm.
In the results, q returns to your text. TAB opens a folded heading.
Type the same toggle command again to turn the checker off.

SOURCE CODE AND BUILD INSTRUCTIONS
LinkGram: https://github.com/FemtoEmacs/linkgram
RASP: https://github.com/FemtoEmacs/sbcl-rasp

M-x linkgram-help opens these instructions on their own page.
Close that page with q, C-c q or C-g; arrows and Page Up/Down scroll.
Select text with the mouse, or C-SPC and movement.

M-w copies it.
C-x h selects the whole page.
")

(define *help-header*
  "PRESS i (OR CLICK [CLOSE]) TO CLOSE THIS PAGE and return to your file.
This page is read-only: j and k (or the arrows) move down and up, Ctrl-d
and Ctrl-u a page, gg and G to the top and the end, / searches (n: again).
Ctrl-c h shows this page.  Ctrl-c r (hold down the Ctrl key and press c;
release and press r) asks Claude for help, Ctrl-c g asks ChatGPT; you must
subscribe to them.")

(define *help-notation*
  "C-x means Ctrl-x.  M-x means Esc, then x (or Alt-x; Option-x on a Mac).")

;;; One key per line: (key description).  Keys in Emacs notation.
(define *help-sections*
  '(("Help and assistants"
     ("C-c h" "this page (also C-h and F1)")
     ("C-h" "this page (also F1)")
     ("C-x ?" "what does a key do?")
     ("C-x v" "the version: 1.42-5 means 5 bugs to 1.42")
     ("M-x" "run a command by name (TAB completes)")
     ("C-c r" "Claude: a menu for hints, a question or a discussion")
     ("C-c y" "insert the answer's code, or make the buffer it proposes")
     ("C-c t" "in the discussion: insert the snippet under the cursor")
     ("C-c q" "close the help menu or page, the assistant's or the shell's window")
     ("C-c g" "write a request for ChatGPT (Codex); C-c g again sends it")
     ("C-c f" "textify a PDF into Markdown, with ChatGPT or Claude")
     ("C-c p" "plot, or show, the table at the cursor (curves or data)"))
    ("Files"
     ("C-x C-f" "open a file")
     ("C-x C-s" "save")
     ("C-x C-w" "save as")
     ("C-x s" "save every modified file, asking")
     ("C-x i" "insert a file at the cursor")
     ("C-x C-v" "open another file in place of this one")
     ("C-x d" "list a directory")
     ("C-x C-c" "quit"))
    ("Lines and rows"
     ("" "A line ends at a newline. The screen cuts a line longer than the")
     ("" "window into rows: between words in Markdown, TeX and text files,")
     ("" "at the window's edge in code (C-c w switches). A line of 64 KB or")
     ("" "more is always cut at the edge. Every line is shown this way:")
     ("" "there is no visual-line-mode to turn on, and C-c w only changes")
     ("" "where the rows are cut.")
     ("C-a" "start of the row the cursor is on (beginning-of-visual-line)")
     ("C-e" "end of the row (end-of-visual-line); on a short line, C-a and")
     ("" "C-e are the line's own ends")
     ("C-n C-p" "next and previous row, keeping the column, not the next line")
     ("M-m" "first non-blank character of the line")
     ("M-x move-beginning-of-line" "")
     ("" "start of the line, however many rows it takes")
     ("M-x move-end-of-line" "")
     ("" "end of the line, however many rows it takes")
     ("" "Both keep to the part of the file shown: narrowed (C-x n n), the")
     ("" "ends of the narrowed part; on a folded Org heading, the end of the")
     ("" "heading's own text; in a file in shards, a line cut between shards")
     ("" "ends at the shard's end (C-c C-v ] goes on to the next shard)."))
    ("Moving"
     ("C-f" "forward one character (also the right arrow)")
     ("C-b" "back one character (also the left arrow)")
     ("C-n" "next line (also the down arrow)")
     ("C-p" "previous line (also the up arrow)")
     ("M-f" "forward one word")
     ("M-b" "back one word")
     ("C-a" "beginning of the row shown (see Lines and rows)")
     ("C-e" "end of the row shown (see Lines and rows)")
     ("M-m" "first non-blank character of the line")
     ("M-a" "back to the start of the sentence")
     ("M-e" "forward to the end of the sentence")
     ("M-{" "back one paragraph")
     ("M-}" "forward one paragraph")
     ("C-v" "next screen")
     ("M-v" "previous screen")
     ("M-<" "beginning of the file")
     ("M->" "end of the file")
     ("M-g" "go to a line number")
     ("C-l" "put the cursor's line in the middle of the window")
     ("C-M-f" "forward over an expression (Lisp: an s-expression)")
     ("C-M-b" "back over an expression")
     ("C-M-u" "out to the enclosing parenthesis")
     ("C-M-d" "into the next parenthesis")
     ("C-M-a" "beginning of the definition (defun, function)")
     ("C-M-e" "end of the definition"))
    ("Selecting (the region is shaded)"
     ("C-SPC" "set the mark: the region runs from it to the cursor")
     ("mouse" "click to move the cursor or choose a window; drag to select")
     ("[SAVE] ..." "the buttons of the mode line do what their keys do")
     ("file name" "click it on the mode line: lines, words, size, full name")
     ("C-x h" "select the whole file")
     ("M-h" "select the paragraph")
     ("M-@" "select to the end of the word")
     ("C-M-SPC" "select to the end of the expression")
     ("C-x C-x" "swap the cursor and the mark")
     ("C-u C-SPC" "back to where the last jump started; again: further back")
     ("" "(jumps: M-< M-> M-g C-s C-r C-SPC; the last 16 in each buffer)")
     ("C-u KEY" "KEY 4 times; C-u C-u KEY 16; C-u 8 KEY 8 times")
     ("C-g" "unselect; cancel a command"))
    ("Killing (cutting) and yanking (pasting)"
     ("C-w" "kill the region")
     ("M-w" "copy the region")
     ("C-y" "yank the last kill")
     ("M-y" "right after C-y: replace it with the kill before")
     ("C-k" "kill to the end of the line (again: joins the kills)")
     ("M-d" "kill the next word")
     ("M-DEL" "kill the previous word")
     ("M-k" "kill to the end of the sentence")
     ("C-M-k" "kill the next expression")
     ("M-z" "kill up to and including a character")
     ("C-d" "delete the character under the cursor")
     ("DEL" "delete the character before the cursor (Backspace)")
     ("C-c i" "choose a kill to insert")
     ("C-c k" "browse the kill ring"))
    ("Changing text"
     ("C-/" "undo the last command; again: the one before (also C-x u)")
     ("C-\\" "redo what undo took back (also C-M-_ and M-_)")
     ("init.scm" "(set! *undo-limit* (* 64 1024 1024)): 64 MB of undo per buffer")
     ("C-t" "swap the two characters at the cursor")
     ("M-t" "swap two words")
     ("C-x C-t" "swap this line with the one above")
     ("M-u" "upper-case the next word")
     ("M-l" "lower-case the next word")
     ("M-c" "capitalize the next word")
     ("C-x C-u" "upper-case the region")
     ("C-x C-l" "lower-case the region")
     ("C-o" "open a line after the cursor")
     ("C-j" "new line, indented")
     ("TAB" "indent the line (again: other levels, in Python)")
     ("C-x TAB" "indent the region (also C-M-\\)")
     ("C-x >" "insert two spaces")
     ("C-x <" "delete two characters back")
     ("M-^" "join this line to the previous one")
     ("M-\\" "delete the spaces around the cursor")
     ("M-SPC" "leave just one space")
     ("C-x C-o" "delete blank lines")
     ("M-q" "refill the paragraph or comment")
     ("C-c w" "word wrap on or off for this file (also MORE > Word wrap)")
     ("C-c TAB" "hide the HTML tags (read-only view); again, show them")
     ("C-c l" "hide the LaTeX commands (read-only view); again, show them")
     ("M-;" "comment: add one, or (un)comment the region")
     ("C-q" "insert the next key as it is (C-q TAB: a tab)")
     ("INS" "overwrite mode on or off")
     ("C-x C-q" "read-only on or off: keys move, nothing edits (see below)"))
    ("Searching and replacing"
     ("C-s" "search forward (C-s again: next match)")
     ("C-r" "search backward")
     ("M-%" "replace, asking each time (also M-r)")
     ("C-x C-g" "grep: search files")
     ("C-x !" "next grep match"))
    ("Narrowing (only a part shown; Narrow on the mode line)"
     ("C-x n n" "narrow to the region")
     ("C-x n s" "narrow to the Org subtree point is in (.org files)")
     ("C-x n w" "widen: the whole text again"))
    ("Files in shards (above 1 GB, or M-x find-file-shards)"
     ("C-c C-v n" "the next shard (the mode line shows [3/41])")
     ("C-c C-v p" "the previous shard")
     ("C-c C-v g" "go to shard N")
     ("C-c C-v [" "the first shard, at its start")
     ("C-c C-v ]" "the last shard, at its end")
     ("M-g" "a line of the whole file")
     ("C-s" "failing in this shard: C-s again searches the shards after it")
     ("C-x C-s" "save the whole file; until then edits stay in memory")
     ("M-%" "replace in this shard; the region and undo stay in it too")
     ("M-:" "(fe-shard-size 1024): shards of 1 KB for files opened next")
     ("M-:" "(fe-shard-threshold 2000000): C-x C-f shards files over 2 MB")
     ("init.scm" "the same lines in ~/.chezemax/init.scm keep the sizes"))
    ("Buffers and windows"
     ("C-x b" "switch to a buffer by name")
     ("C-x C-b" "buffer menu")
     ("C-x <right>" "next buffer (Ctrl-x, then the right arrow)")
     ("C-x <left>" "previous buffer (Ctrl-x, then the left arrow)")
     ("C-x k" "close a buffer")
     ("C-x 2" "split the window top and bottom")
     ("C-x 3" "split the window side by side")
     ("C-x o" "go to the other window (or click it)")
     ("C-x 0" "close this window")
     ("C-x 1" "close the other windows")
     ("C-x w" "make this window taller"))
    ("Keyboard macros"
     ("C-x (" "start recording keys")
     ("C-x )" "stop recording")
     ("C-x e" "replay them; then e replays again"))
    ("Terminal (M-x term: a shell in a buffer)"
     ("M-x term" "open *terminal*, or go to it; vim, less, htop work in it")
     ("" "The keys go to the shell, except C-c, which is the editor's:")
     ("C-c C-c" "C-c to the shell: interrupt the program")
     ("C-c C-j" "copy mode (Copy on the mode line): the editor's keys in the")
     ("" "terminal's text and history: C-s, C-SPC, M-w ... it does not")
     ("" "change; the shell's output keeps coming in")
     ("C-c C-k" "back from copy mode to the shell (Term on the mode line)")
     ("C-y" "in the shell: paste what M-w copied, as one paste")
     ("C-c b" "another buffer; C-c o, the other window; C-c 2, C-c 3 split")
     ("C-c k" "close the terminal, and its shell with it")
     ("C-c M-x" "M-x; C-c C-x is C-x (C-c C-x C-c quits the editor)")
     ("" "Copying: C-c C-j, move to the text, C-SPC, move to its end,")
     ("" "M-w, C-c C-k, then C-y in the shell or C-y in another buffer.")
     ("" "The mouse stays the editor's: clicks and the wheel. Not in the")
     ("" "browser: a web page cannot start a shell."))
    ("Backups and auto-save (in ~/.chezemax)"
     ("" "Saving. C-x C-s writes a temporary file beside yours, forces it")
     ("" "onto the disk and renames it over the file in one step: after a")
     ("" "power cut there is the old file or the new one, whole.")
     ("" "Backups. The first C-x C-s of a file in a session keeps the")
     ("" "version before it in ~/.chezemax/backup, named by its whole path")
     ("" "with / as !: !Users!you!notes.md.~1~ the newest, then .~2~, .~3~.")
     ("" "None for files in the temporary folder ($TMPDIR), as in Emacs.")
     ("" "Auto-save. Changes not saved go to ~/.chezemax/auto-save, as")
     ("" "#!Users!you!notes.md#, after 30 s without a key and every 300")
     ("" "keys, for files up to 10 MB (not in shards, not in the browser).")
     ("" "A larger file, or one in shards, is not auto-saved: changed, it")
     ("" "shows ** after its name on the mode line, not *, and its first")
     ("" "change says so. Only C-x C-s keeps its changes.")
     ("" "C-x C-s removes the auto-save; opening a file with a newer one")
     ("" "says so. Each auto-save says: Auto-saving notes.md...done")
     ("M-x recover-file" "")
     ("" "the auto-save's text in place of the buffer's (C-/ undoes it)")
     ("C-x d" "~/.chezemax/backup RET (or auto-save): look at them")
     ("" "A backup is an ordinary file: C-x C-f opens it, C-x i inserts it.")
     ("" "Cleaning. Both commands ask how many days (30; 0: all), then say")
     ("" "how many go and how many stay, and ask y/n before deleting:")
     ("M-x delete-old-backups" "")
     ("" "the backups older than that many days")
     ("M-x delete-auto-saves" "")
     ("" "the auto-saves older than that, never those of buffers open now")
     ("" "with changes (an auto-save is the one copy of changes not saved)")
     ("" "Only files the editor made there are deleted. In a shell, the")
     ("" "same: find ~/.chezemax/auto-save -type f -mtime +30 -delete"))
    ("Grammar checking"
     ("C-x m" "select the sentence at the cursor")
     ("C-x g" "check that sentence")
     ("C-x r" "check the selected text")
     ("C-x a" "add a rule so that LinkGram accepts the sentence")
     ("C-x l" "record selected sentences known to be correct"))
    ("Scheme"
     ("C-x C-e" "evaluate the expression before the cursor")
     ("C-M-x" "evaluate the top-level form around the cursor")
     ("M-:" "evaluate an expression typed at the bottom")
     ("M-]" "evaluate the block and insert the value")
     ("M-!" "shell command window (TAB completes; Enter: more lines)")
     ("C-c m" "shell command in minibuffer (TAB completes; Enter runs)")
     ("C-c s" "in that window: run the command; its output follows it")
     ("C-c q" "close the shell window ([CLOSE]); back to the file")
     ("C-x C-r" "reload the Scheme scripts (no rebuild needed)"))))

;;; Read-only and vim-mode (read-only.scm): the keys, as in nvim's normal mode.
(define *help-vim*
  '(("Read-only, vim and normal mode (C-x C-q; M-x vim-mode; C-])")
    ("h j k l" "left, down, up, right (the arrows too; space: right)")
    ("w b e" "next word, back a word, end of the word")
    ("0 ^ $" "start of the line, its first non-blank, its last character")
    ("gg G" "first line, last line (5G: line 5)")
    ("Enter + -" "next visual row, next visual row, previous visual row")
    ("C-d C-u" "a page down, a page up")
    ("/ ? n N" "search forward / back; next / previous match")
    ("%" "jump to the matching paren, bracket or brace")
    ("5j 3w ..." "a count first repeats a motion")
    ("yy" "yy copies a whole line; 3yy copies 3 lines")
    ("v" "select by moving; then y copies (both modes are copy-only)")
    ("i" "back to Emacs, from either mode (on this help page: close it)")
    ("vim-mode" "copy-only: v selects, yy and v-move-y copy; i returns to Emacs")
    ("" "delete, paste, undo, redo, replace and open-line keys are disabled")
    ("C-]" "normal mode (M-x normal-mode): the keys above, and they edit")
    ("x X" "delete the character under / before the cursor")
    ("d{motion}" "delete: dw, d$, dgg, 3dd; D to the line's end")
    ("c{motion}" "change: delete, then type in Emacs mode; cc C s S")
    ("y{motion}" "copy: yw, y$; Y and yy copy lines")
    ("p P" "paste after / before (whole lines: below / above)")
    ("u C-r" "undo, redo")
    ("r J ~" "replace a character; join lines; swap a letter's case")
    (">> <<" "indent, outdent the line (>j, <G ... with a motion)")
    ("." "repeat the last change")
    ("C-o" "back to where the last jump started; again: further back")
    ("" "(jumps: G gg / ? n N % :42; the same places as C-u C-SPC)")
    ("`` ''" "back to where the last jump started, and `` again returns")
    (":42 :$" "go to line 42, to the last line")
    (":w" "save (a file with no name: asks for one, as C-x C-s does)")
    (":w FILE" "save as FILE (C-x C-w); :w! FILE writes over a file that exists")
    ("" "TAB completes commands, files and buffers; backspace on : cancels")
    (":q" "close the window; the last one quits, not with changes unsaved")
    (":q!" "quit even with changes not saved (their auto-saves stay)")
    (":b NAME" "the buffer named NAME, or whose name has it; :b 2, the 2nd")
    ("" "of C-x C-b's list; :b alone, the buffer picker (C-x b)")
    (":e FILE" "open FILE in normal mode; :e alone reads the file again")
    (":e!" "read the file again, dropping the changes (u brings them back)")
    (":sp :vsp" "split the window top and bottom / side by side (:sp FILE too)")
    ("" ":vsp, as C-x 3, splits only a single window")
    (":only" "close the other windows (C-x 1)")
    (":x NAME" "an M-x command, also as :NAME: :toggle-rasp; TAB completes it")
    (":term" "a shell in a new window (M-x term; C-c k closes it)")
    ("i a I A o O" "type in Emacs mode: at, after, line start, end, below, above")
    ("C-]" "in normal mode: back to Emacs mode; on this page: vim-mode")
    ("" "d, x and y fill the kill ring: C-y pastes them, p pastes C-w's")))

;;; Commands with no key of their own: type M-x and the name (TAB completes).
(define *help-commands*
  '(("M-x commands (M-x, then the name; TAB completes)")
    ("tutor-start" "in a .tutor lesson: a fresh practice file (C-c C-c)")
    ("tutor-check" "in a practice file: check the frame at the cursor (C-c C-c)")
    ("run-tester" "alias for chez-tester: current Lean buffer and a chosen text file")
    ("chez-tester" "run current Lean protocol on a chosen existing text file")
    ("toggle-word-wrap" "word wrap on or off for this file (also C-c w)")
    ("visual-line-mode" "the same, by its Emacs name")
    ("polytonic" "polytonic Greek in Beta Code (a)/ ἄ, *)/a Ἄ)")
    ("chinese-input" "Chinese in tonal pinyin (zhong1 then 1: 中; again: off)")
    ("korean-input" "Korean on the 2-set keyboard (gksrmf: 한글; again: off)")
    ("toggle-grammar" "the grammar checker on or off (C-h: Grammar)")
    ("toggle-rasp" "the grammar checker with RASP, on or off")
    ("toggle-linkgrammar" "the grammar checker with Link Grammar, on or off")
    ("latex-export" "this .org or .md file to LaTeX beside it (Org: C-c C-e l l)")
    ("term" "a shell (C-c C-c interrupts; C-c KEY is C-x KEY)")
    ("html-mode" "colour this file as HTML, whatever its name")
    ("latex-mode" "colour this file as LaTeX, whatever its name")
    ("fill-paragraph" "refill the paragraph or comment (also M-q)")
    ("indent-buffer" "indent the whole file")
    ("indent-region" "indent the region (also C-x TAB)")
    ("python-mode" "Python colours, indentation and menu")
    ("nim-mode" "Nim colours, indentation and menu")
    ("reload-mode" "reload the active modes from their files")
    ("dark-theme" "the dark palette (yellow cursor)")
    ("light-theme" "the light palette (blue cursor)")
    ("file-info" "lines, words, size and full name of this file")
    ("buffer-menu" "the list of buffers (also C-x C-b)")
    ("save-some-buffers" "save every modified file, asking (also C-x s)")
    ("undo-status" "how much undo history this buffer has")
    ("ai-help" "what Claude and ChatGPT (Codex) can do here")
    ("close-tool-window" "close the assistant, shell or help window (C-c q)")
    ("assistant-status" "how the assistant reaches Claude")
    ("codex-status" "how the assistant reaches ChatGPT (Codex)")
    ("describe-key" "what does a key do? (also C-x ?)")
    ("read-only" "keys move and copy as in nvim, nothing edits (C-x C-q)")
    ("vim-mode" "copy-only navigation and selection, implemented in C")
    ("normal-mode" "Neovim's normal mode, editing; C-] toggles it")
    ("plot-at-point" "plot, or show, the table at the cursor (also C-c p)")
    ("plot-save" "save the plot table at the cursor as a picture, no window")))

(define (help-documented-keys)
  (apply append (map (lambda (section) (map (lambda (e) (normalize-key (car e))) (cdr section)))
                     *help-sections*)))

(define (help-other-keys)
  "Bindings the sections do not mention (yours, say)."
  (let ((documented (help-documented-keys)) (acc '()))
    (hashtable-walk *keymap*
                    (lambda (key fn)
                      (unless (or (member key documented) (string-search "esc [" key))
                        (set! acc (cons (list (display-key key) (command-name fn)) acc)))))
    (sort (lambda (a b) (string<? (car a) (car b))) acc)))

(define (help-commands-text)
  "The M-x section: the names are longer than keys, so they get a wider column."
  (let* ((entries (filter (lambda (e) (command-procedure (string->symbol (car e))))
                          (cdr *help-commands*)))
         (width (apply max 11 (map (lambda (e) (string-length (car e))) entries))))
    (apply string-append "\n" (caar *help-commands*) "\n"
           (map (lambda (e) (string-append "  " (pad-right (car e) width) " " (cadr e) "\n"))
                entries))))

(define (help-vim-text)
  (let ((width (apply max 11 (map (lambda (e) (string-length (car e))) (cdr *help-vim*)))))
    (apply string-append "\n" (caar *help-vim*) "\n"
           (map (lambda (e) (string-append "  " (pad-right (car e) width) " " (cadr e) "\n"))
                (cdr *help-vim*)))))

(define (help-text)
  (let ((section (lambda (title entries)
                   (apply string-append "\n" title "\n"
                          (map (lambda (e) (string-append "  " (pad-right (car e) 11) " " (cadr e) "\n"))
                               entries)))))
    (string-append *help-header* "\n\n" *help-notation* "\n"
                   (apply string-append (map (lambda (s) (if (string=? (car s) "Grammar checking") (string-append "\n" *grammar-help-text*) (section (car s) (cdr s)))) *help-sections*))
                   (help-commands-text)
                   (help-vim-text)
                   (let ((others (help-other-keys)))
                     (if (pair? others) (section "Other keys" others) "")))))

(define (help-scroll top delta lines rows)
  "The new first line when scrolling by DELTA."
  (max 1 (min (+ top delta) (max 1 (+ (- lines rows) 1)))))

(define (show-help-line line)
  (goto-line line)
  (beginning-of-line)
  (set-window-start (point)))

(defcommand (help)
  "The keys, on a read-only page of their own; i or [CLOSE] closes it."
  (if (help-page-p)
      (message "This is the help page: i or [CLOSE] closes it")
      (let ((origin (get-buffer-name)) (opoint (point)))
        (set! *help-origin* (cons origin opoint))
        (select-buffer *help-buffer*)
        (set-buffer-read-only! #f)
        (erase-buffer)
        (insert (help-text))
        (goto-char 0)
        (fe-set-modified 0)
        (enter-normal-mode 'read)
        (message "Help: j k, gg G, / move; press i or click [CLOSE] to return to " origin)
        #t)))

(set-buffer-hint *help-buffer* "i closes help | j k gg G / % move")

(global-set-key "C-h" 'help)
(global-set-key "C-c h" 'help)
(global-set-key "F1" 'help)
(global-set-key "C-x C-h" 'help)
