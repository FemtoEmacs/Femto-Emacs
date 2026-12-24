;;;; normal.scm -- normal mode: Neovim's normal mode, editing.
;;;;
;;;; C-] or M-x normal-mode enters it; C-] again, or i a I A o O, goes back
;;;; to Emacs mode to type.  Motions, counts, v and y in visual mode run in
;;;; C (src/read-mode.c, mode 3); this file edits: x X d c y p P u C-r r J
;;;; ~ >> << D C s S Y and the dot.  The registers are Emacs's kill ring
;;;; and clipboard: what d, x or y take, C-y pastes, and what C-w or M-w
;;;; took, p pastes.  A text ending in a newline pastes as whole lines.
;;;; Where the buffer cannot be edited (the help page, a read-only file),
;;;; C-] gives the copy-only vim-mode of read-only.scm instead.

(define *normal-count* 0)     ; a count being typed (3 in 3dd)
(define *normal-op* #f)       ; "d" "c" "y" ">" "<" "r" "g" "dg"...: waits for a key
(define *normal-op-count* 1)  ; the count typed before the operator
(define *normal-dot* #f)      ; (procedure . count) of the last change
(define *normal-shift* "    ") ; what >> adds and << removes

(define (normal-active?) (memv (fe-read-state (get-buffer-name)) '(5 6)))
(define (normal-visual?) (= (fe-read-state (get-buffer-name)) 6))

(define (normal-reset)
  (set! *normal-count* 0)
  (set! *normal-op* #f)
  (set! *normal-op-count* 1))

(define (normal-enter)
  (fe-read-mode 3)
  (hashtable-set! *vim-states* (get-buffer-name) 'normal)
  (hashtable-set! *vim-kinds* (get-buffer-name) 'normal)
  (deactivate-mark)
  (normal-reset)
  (update-display)
  (message "NORMAL: hjkl move, x d c y p u r edit; i a o or C-] to type"))

(define (normal-leave)
  (normal-reset)
  (leave-normal-mode- "Emacs mode: C-] returns to normal mode"))

(defcommand (normal-mode)
  "Neovim's normal mode, editing (also C-]): x d c y p u C-r r J . and
the motions; i a I A o O or C-] return to Emacs mode to type.  Where the
text cannot be edited (the help page), the copy-only vim-mode."
  (cond ((normal-active?) (normal-leave))
        ;; the help page: copy-only vim-mode, and again its read mode
        ((help-page-p) (enter-normal-mode (if (eq? (vim-kind) 'vim) 'read 'vim)))
        ((or (tag-view-p) (memv (fe-term-state) '(1 2)))
         (message "This view cannot be edited: i returns to the text"))
        ;; from read or vim-mode: normal mode edits
        ((vim-active?) (leave-normal-mode- "") (normal-enter))
        ;; a file that cannot be written: copy-only
        ((buffer-read-only?) (enter-normal-mode 'vim))
        (else (normal-enter))))

(global-set-key "C-]" 'normal-mode)

;;; ------------------------------------------------------------------
;;; Text
;;; ------------------------------------------------------------------

(define (normal-next-char-pos p)
  "Where the character after the one at P starts (UTF-8)."
  (let ((size (buffer-size)))
    (let loop ((q (+ p 1)))
      (if (and (< q size) (= (bitwise-and (byte-at q) #xC0) #x80)) (loop (+ q 1)) (min q size)))))

(define (normal-prev-char-pos p)
  (let loop ((q (- p 1)))
    (cond ((<= q 0) 0)
          ((= (bitwise-and (byte-at q) #xC0) #x80) (loop (- q 1)))
          (else q))))

(define (normal-chars-forward p n limit)
  "N characters after P, not past LIMIT."
  (if (or (<= n 0) (>= p limit)) (min p limit) (normal-chars-forward (normal-next-char-pos p) (- n 1) limit)))

(define (normal-next-line-start p)
  "The start of the line after P's, or the buffer's end."
  (let ((e (line-end p))) (if (< e (buffer-size)) (+ e 1) e)))

(define (normal-lines-end p n)
  "The end of N lines starting with P's, its newline included."
  (if (<= n 1) (normal-next-line-start p) (normal-lines-end (normal-next-line-start p) (- n 1))))

(define (normal-remember text)
  "Put TEXT where p and C-y find it, as d, x and y do in vim."
  (when (> (string-length text) 0) (push-kill text) (set-clipboard text)))

(define (normal-take start end)
  "Delete START..END into the registers; the cursor at START."
  (when (< start end)
    (normal-remember (buffer-substring start end))
    (fe-delete-region start end)
    (goto-char start)))

(define (normal-take-lines start end)
  "Delete the whole lines START..END as lines: a last line without a
newline takes the newline before it, so no empty line is left."
  (let* ((text (buffer-substring start end))
         (whole (if (and (> (string-length text) 0)
                         (char=? (string-ref text (- (string-length text) 1)) #\newline))
                    text (string-append text "\n"))))
    (if (and (= end (buffer-size)) (> start 0)
             (not (= (byte-at (- end 1)) 10)))
        (begin (fe-delete-region (- start 1) end) (goto-char (line-start (- start 1))))
        (begin (fe-delete-region start end) (goto-char (min start (buffer-size)))))
    (normal-remember whole)
    (goto-char (first-non-blank (point)))))

;;; ------------------------------------------------------------------
;;; The changes
;;; ------------------------------------------------------------------

(define (normal-change! f n)
  "Run the change F with count N, and keep it for the dot."
  (set! *normal-dot* (cons f n))
  (f n))

(define (normal-delete-chars n)
  (let ((p (point)) (e (line-end (point))))
    (normal-take p (normal-chars-forward p n e))
    (goto-char (min (point) (last-char-of-line (point))))))

(define (normal-delete-chars-before n)
  (let* ((p (point)) (s (line-start p)))
    (let loop ((q p) (k n))
      (if (or (<= k 0) (<= q s)) (normal-take q p) (loop (normal-prev-char-pos q) (- k 1))))))

(define (normal-delete-lines n)
  (normal-take-lines (line-start (point)) (normal-lines-end (point) n)))

(define (normal-delete-to-end n)
  (let ((p (point)))
    (normal-take p (line-end (vertical p (- n 1))))
    (goto-char (last-char-of-line (point)))))

(define (normal-motion-range key n)
  "(start end linewise?) that operator + KEY covers, or #f."
  (let* ((p (point))
         (m (begin (set! *vim-count* (if (> n 1) n 0)) (motion key p n))))
    (set! *vim-count* 0)
    (and m
         (let ((t (car m)) (linewise (cdr m)))
           (if linewise
               (list (line-start (min p t)) (normal-lines-end (max p t) 1) #t)
               (let* ((a (min p t)) (b (max p t))
                      ;; inclusive motions (e, $, %) take the target too
                      (b (if (member key *exclusive-motions*) b (normal-next-char-pos b))))
                 (list a (min b (if (string=? key "$") (line-end b) (buffer-size))) #f)))))))

(define (normal-operate op key n)
  "OP (d c y > <) over the motion KEY, N times."
  (let* ((cw (and (string=? op "c") (string=? key "w")))
         (key (if cw "e" key))                ; cw is ce
         (r (if (and cw (= n 1) (normal-word-last? (point)))
                ;; on a word's last character, cw changes just that one
                (list (point) (normal-next-char-pos (point)) #f)
                (normal-motion-range key n)))
         ;; dw on a line's last word stops at the line's end, as in vim
         (r (if (and r (string=? key "w") (> (cadr r) (line-end (car r)))
                     (< (car r) (line-end (car r))))
                (list (car r) (line-end (car r)) #f)
                r)))
    (if (not r) (message "No motion: " key)
        (let ((a (car r)) (b (cadr r)) (lines (caddr r)))
          (cond ((string=? op "y")
                 (normal-remember (buffer-substring a b))
                 (goto-char a))
                ((member op '(">" "<"))
                 (normal-shift-lines a b (string=? op ">")))
                (lines (normal-take-lines a b)
                       (when (string=? op "c")
                         (insert "\n") (goto-char (- (point) 1)) (normal-leave)))
                (else (normal-take a b)
                      (when (string=? op "c") (normal-leave))))))))

(define (normal-word-last? p)
  "P is on a word's (or punctuation run's) last character."
  (let ((c (char-class (byte-at p))))
    (and c (not (eq? c 'space))
         (not (eq? (char-class (byte-at (normal-next-char-pos p))) c)))))

(define (normal-clamp)
  "Normal mode's cursor sits on a character, never after a line's last."
  (let ((p (point)))
    (when (and (= p (line-end p)) (> p (line-start p)))
      (goto-char (normal-prev-char-pos p)))))

(define (normal-paste after n)
  (let ((text (get-clipboard)))
    (cond ((= (string-length text) 0) (message "Nothing to paste: d, x or y first"))
          ((char=? (string-ref text (- (string-length text) 1)) #\newline)
           ;; whole lines: below or above the cursor's line
           (let* ((p (point))
                  (at (if after (normal-next-line-start p) (line-start p)))
                  (no-newline (and after (= at (buffer-size))
                                   (not (and (> at 0) (= (byte-at (- at 1)) 10))))))
             (goto-char at)
             (when no-newline (insert "\n"))
             (let loop ((k n)) (when (> k 0) (insert text) (loop (- k 1))))
             (when no-newline (fe-delete-region (- (point) 1) (point)))
             (goto-char (first-non-blank (if no-newline (+ at 1) at)))))
          (else
           (let ((p (point)))
             (when (and after (< p (line-end p))) (goto-char (normal-next-char-pos p)))
             (let loop ((k n)) (when (> k 0) (insert text) (loop (- k 1))))
             (goto-char (normal-prev-char-pos (point))))))))

(define (normal-replace-chars c n)
  "r: the N characters under the cursor become C."
  (let* ((p (point)) (e (normal-chars-forward p n (line-end p))))
    (when (and (> (string-length c) 0) (< p e))
      (fe-delete-region p e)
      (goto-char p)
      (let loop ((k n)) (when (> k 0) (insert c) (loop (- k 1))))
      (goto-char (normal-prev-char-pos (point))))))

(define (normal-join-lines n)
  "J: the next N-1 lines (at least one) join this one, a space between."
  (let loop ((k (max 1 (- n 1))))
    (let ((e (line-end (point))))
      (when (and (> k 0) (< e (buffer-size)))
        (let skip ((q (+ e 1)))
          (if (memv (byte-at q) '(32 9))
              (skip (+ q 1))
              (let ((closing (= (byte-at q) 41)) (empty (memv (byte-at q) '(10 -1))))
                (fe-delete-region e q)
                (goto-char e)
                (unless (or closing empty) (insert " ") (goto-char e)))))
        (loop (- k 1))))))

(define (normal-toggle-case n)
  "~: swap the case of N letters (ASCII), moving right."
  (let ((p (point)) (e (line-end (point))))
    (let loop ((q p) (k n))
      (when (and (> k 0) (< q e))
        (let* ((b (byte-at q))
               (other (cond ((and (>= b 97) (<= b 122)) (- b 32))
                            ((and (>= b 65) (<= b 90)) (+ b 32))
                            (else #f))))
          (when other
            (fe-delete-region q (+ q 1)) (goto-char q) (insert (string (integer->char other))))
          (loop (normal-next-char-pos q) (- k 1)))))
    (goto-char (min (normal-chars-forward p n e) (last-char-of-line p)))))

(define (normal-shift-lines start end right)
  "> and <: indent or outdent the lines START..END by *normal-shift*."
  (let loop ((s (line-start start)) (end end))
    (when (and (< s end) (< s (buffer-size)))
      (let ((w (string-length *normal-shift*)))
        (cond (right (unless (= (byte-at s) 10) (goto-char s) (insert *normal-shift*))
                     (loop (normal-next-line-start (+ s (if (= (byte-at s) 10) 0 w))) (+ end w)))
              (else
               (let ((k (let count ((q s) (k 0))
                          (if (and (< k w) (memv (byte-at q) '(32 9))) (count (+ q 1) (+ k 1)) k))))
                 (fe-delete-region s (+ s k))
                 (loop (normal-next-line-start s) (- end k))))))))
  (goto-char (first-non-blank start)))

(define (normal-visual-range)
  "(start . end) of the visual selection, the last character included."
  (let ((p (point)) (m (fe-get-mark)))
    (cons (min p m) (normal-next-char-pos (max p m)))))

(define (normal-open-line below)
  "o and O: a new line, with this one's indentation, then Emacs mode."
  (let* ((p (point)) (s (line-start p))
         (indent (buffer-substring s (first-non-blank p))))
    (if below
        (begin (goto-char (line-end p)) (insert "\n" indent))
        (begin (goto-char s) (insert indent "\n") (goto-char (+ s (string-length indent)))))
    (normal-leave)))

;;; ------------------------------------------------------------------
;;; The keys
;;; ------------------------------------------------------------------

(define (normal-count) (if (> *normal-count* 0) *normal-count* 1))

(define (normal-pending key)
  "The key after an operator: a motion, the operator again, or r's char."
  (let ((op *normal-op*) (n (* *normal-op-count* (normal-count))))
    (normal-reset)
    (cond ((string=? op "r") (normal-change! (lambda (n) (normal-replace-chars key n)) n))
          ((and (string=? op "g") (string=? key "g")) (fe-read-key "g") (fe-read-key "g"))
          ((and (string=? op "g") (string=? key "J")) (normal-change! normal-join-lines n))
          ((string=? op "g") #f)
          ((string=? key op)                       ; dd cc yy >> <<
           (cond ((string=? op "d") (normal-change! normal-delete-lines n))
                 ((string=? op "y")
                  (normal-remember (buffer-substring (line-start (point)) (normal-lines-end (point) n))))
                 ((string=? op "c")
                  (let ((s (first-non-blank (point))))
                    (normal-take s (line-end (vertical (point) (- n 1)))) (normal-leave)))
                 (else (normal-change! (lambda (n) (normal-shift-lines (point) (normal-lines-end (point) n)
                                                         (string=? op ">")))
                                n))))
          ((and (member op '("d" "c" "y" ">" "<")) (string=? key "g"))
           (set! *normal-op* (string-append op "g")) (set! *normal-op-count* n))
          ((and (= (string-length op) 2) (string=? key "g"))
           (normal-operate (substring op 0 1) "gg" n))
          ((string=? op "y") (normal-operate op key n))
          (else (normal-change! (lambda (n) (normal-operate op key n)) n)))))

(define (normal-visual key)
  "An editing key with a visual selection: it acts on the selection."
  (let* ((r (normal-visual-range)) (a (car r)) (b (cdr r)))
    (fe-read-mode 3)
    (deactivate-mark)
    (cond ((member key '("d" "x")) (normal-take a b))
          ((string=? key "c") (normal-take a b) (normal-leave))
          ((member key '(">" "<")) (normal-shift-lines a b (string=? key ">")))
          ((string=? key "J") (goto-char a) (normal-join-lines (+ 1 (- (line-number b) (line-number a)))))
          ((string=? key "~") (goto-char a) (normal-toggle-case (count-characters (buffer-bytes a b))))
          (else #f))
    #t))

;;; ------------------------------------------------------------------
;;; The command line: :w :q :q! :b :e :e! :sp :vsp :only :term :N
;;; ------------------------------------------------------------------

(define (normal-ex-split line)
  "(command . argument) of a command line: \"e! notes.md\" gives
(\"e!\" . \"notes.md\"); \"b2\" gives (\"b\" . \"2\")."
  (let* ((s (trim line)) (n (string-length s)))
    (let loop ((i 0))
      (if (and (< i n) (char-alphabetic? (string-ref s i)))
          (loop (+ i 1))
          (let ((i (if (and (< i n) (char=? (string-ref s i) #\!)) (+ i 1) i)))
            (cons (substring s 0 i) (trim (substring s i n))))))))

(define (normal-ex-enter)
  "After :b or :e, normal mode in the buffer shown, unless it is already
in normal or vim-mode."
  (unless (vim-active?) (normal-mode)))

(define (normal-ex-revert bang)
  "The file's text again in place of the buffer's; without BANG, only
when nothing would be lost.  u takes it back."
  (cond ((not (buffer-filename)) (message "E32: No file name"))
        ((and (not bang) (buffer-modified-p))
         (message "E37: No write since last change (add ! to override)"))
        (else
         (let* ((line (line-number (point))) (column (- (point) (line-start (point))))
                (r (fe-revert-buffer)))
           (cond ((= r 1)
                  (let ((s (point-of-line (min line (line-count)))))
                    (goto-char (min (+ s column) (line-end s))))
                  (normal-clamp)
                  (message "\"" (buffer-filename) "\" read again"
                           (if bang "; u brings your changes back" "")))
                 ((= r -1) (message "Not in a file in shards, nor narrowed (C-x n w widens)"))
                 ((= r -2) (message "E211: File \"" (buffer-filename) "\" no longer available"))
                 (else (message "Cannot read \"" (buffer-filename) "\"")))))))

(define (normal-ex-buffer arg)
  ":b NAME: the buffer of that name, or the one whose name contains it;
:b N the Nth of C-x C-b's list; :b alone, the buffer picker (C-x b)."
  (if (string=? arg "")
      (switch-to-buffer)
      (let* ((names (buffer-picker-buffer-names))
             (n (and (string->number arg) (exact-integer? (string->number arg)) (string->number arg)))
             (found
              (cond ((member arg names) (list arg))
                    ((and n (>= n 1) (<= n (length names))) (list (list-ref names (- n 1))))
                    (else (filter (lambda (name) (string-search arg name)) names)))))
        (cond ((null? found) (message "E94: No matching buffer for " arg))
              ((pair? (cdr found)) (message "E93: More than one match for " arg))
              (else (select-buffer (car found)) (normal-ex-enter))))))

(define (normal-ex-quit bang)
  ":q closes the window, or with the last one quits; :q! quits even with
changes not saved."
  (cond ((> (window-count) 1) (delete-window))
        (bang (quit-editor))
        (else
         (let ((name (fe-modified-buffer)))
           (if (and (string? name) (not (string=? name "")))
               (message (if (string=? name (get-buffer-name))
                            "E37: No write since last change (add ! to override)"
                            (concat "E162: No write since last change for buffer \"" name "\"")))
               ;; C-x C-c: it still asks when a terminal runs
               (execute-builtin "exit"))))))

;;; M-x commands on the command line: :toggle-linkgrammar, or :x NAME

(define (normal-mx-names)
  "The names M-x knows: the C core's and the scripts', sorted, each once."
  (let ((seen (make-hashtable string-hash string=?)) (out '()))
    (for-each (lambda (n) (unless (hashtable-ref seen n #f) (hashtable-set! seen n #t) (set! out (cons n out))))
              (append (builtin-command-names) (vector->list (hashtable-keys *commands*))))
    (list-sort string<? out)))

(define (normal-mx-matches prefix)
  (filter (lambda (n) (starts-with-p prefix n)) (normal-mx-names)))

(define (normal-ex-own-word? word)
  "A word the command line itself knows, with or without !."
  (let ((w (if (ends-with-p "!" word) (substring word 0 (- (string-length word) 1)) word)))
    (member w '("w" "write" "q" "quit" "b" "buffer" "e" "edit" "sp" "split" "vs" "vsp"
                "vsplit" "on" "only" "ter" "term" "terminal" "x"))))

(define (normal-mx-run name)
  "Run the M-x command NAME, or the only one whose name starts with it."
  (let ((matches (normal-mx-matches name)))
    (cond ((member name matches) (command name))
          ((and (pair? matches) (null? (cdr matches))) (command (car matches)))
          ((pair? matches) (message "E464: Ambiguous use of user-defined command: " name))
          (else (message "E492: Not an editor command: " name)))))

(define (normal-ex line)
  "Run a command line typed after :."
  (let* ((word (let* ((s (trim line)) (sp (string-search " " s))) (if sp (substring s 0 sp) s)))
         (rest (trim (substring (trim line) (string-length word) (string-length (trim line)))))
         (parts (normal-ex-split line)) (cmd (car parts)) (arg (cdr parts))
         (bang (and (> (string-length cmd) 0)
                    (char=? (string-ref cmd (- (string-length cmd) 1)) #\!)))
         (name (if bang (substring cmd 0 (- (string-length cmd) 1)) cmd)))
    (cond ((string=? (trim line) "") #f)
          ;; :x NAME, and a name M-x knows exactly: that command
          ((string=? word "x")
           (if (string=? rest "") (message "E471: Argument required: :x NAME runs M-x NAME") (normal-mx-run rest)))
          ((and (string=? rest "") (not (normal-ex-own-word? word)) (member word (normal-mx-names)))
           (command word))
          ;; :42 line 42, :$ the last line, on the first non-blank
          ((and (string=? cmd "") (or (string=? arg "$")
                                      (let ((n (string->number arg))) (and n (exact-integer? n) (>= n 0)))))
           (let ((n (if (string=? arg "$") (line-count) (max 1 (min (string->number arg) (line-count))))))
             (goto-char (first-non-blank (point-of-line n)))
             (normal-clamp)))
          ((member name '("w" "write"))
           (if (string=? arg "") (execute-builtin "save-buffer") (normal-ex-write (normal-ex-path arg) bang)))
          ((member name '("q" "quit"))
           (if (string=? arg "") (normal-ex-quit bang) (message "E488: Trailing characters: " arg)))
          ((member name '("b" "buffer"))
           (normal-ex-buffer arg))
          ((member name '("e" "edit"))
           (cond ((or (string=? arg "") (and (buffer-filename) (string=? (normal-ex-path arg) (buffer-filename))))
                  (normal-ex-revert bang))
                 (else
                  ;; :e! FILE leaves this buffer's changes as they are: buffers
                  ;; stay open in Chezweb, and C-x b comes back to them
                  (find-file (normal-ex-path arg)) (normal-ex-enter))))
          ((member name '("sp" "split" "vs" "vsp" "vsplit"))
           (execute-builtin (if (member name '("sp" "split")) "split-window" "split-window-right"))
           (unless (string=? arg "") (find-file (normal-ex-path arg)) (normal-ex-enter)))
          ((member name '("ter" "term" "terminal"))
           ;; as in Vim, in a new window above; M-x term (terminal.scm, loaded later)
           (execute-builtin "split-window")
           ((command-procedure 'term)))
          ((member name '("on" "only"))
           (if (string=? arg "") (delete-other-windows) (message "E488: Trailing characters: " arg)))
          ;; else a beginning of an M-x name, if only one command has it
          ((and (string=? rest "") (not (string=? word "")))
           (normal-mx-run word))
          (else (message "E492: Not an editor command: " (trim line))))))

;;; TAB on the command line: the C line editor (complete.c, fe-ex-prompt)
;;; asks for the lines that complete the whole line typed.

(define *normal-ex-commands*
  '("b" "buffer" "e" "e!" "edit" "only" "q" "q!" "quit" "sp" "split" "term" "vsp" "vsplit" "w" "w!" "write"))

(define (normal-ex-path s)
  "S with ~/ as the home folder, as C-x C-f reads it."
  (if (starts-with-p "~/" s) (concat (home-directory) (substring s 1 (string-length s))) s))

(define (normal-ex-completions line)
  "The command lines that complete LINE: command names, then file names
after :e :sp :vsp :w, buffer names after :b."
  (let* ((space (string-search " " line))
         (cmd (if space (substring line 0 space) line))
         (arg (if space (trim (substring line space (string-length line))) ""))
         (name (if (ends-with-p "!" cmd) (substring cmd 0 (- (string-length cmd) 1)) cmd)))
    (cond ((not space)
           (let ((own (filter (lambda (c) (starts-with-p cmd c)) *normal-ex-commands*)))
             (append own (filter (lambda (n) (not (member n own))) (normal-mx-matches cmd)))))
          ((string=? cmd "x")
           (map (lambda (n) (concat "x " n)) (normal-mx-matches arg)))
          ((member name '("e" "edit" "sp" "split" "vs" "vsp" "vsplit" "w" "write"))
           (map (lambda (f) (concat cmd " " f)) (file-name-completions arg)))
          ((member name '("b" "buffer"))
           (let* ((names (buffer-picker-buffer-names))
                  (starting (filter (lambda (n) (starts-with-p arg n)) names))
                  (found (if (null? starting) (filter (lambda (n) (string-search arg n)) names) starting)))
             (map (lambda (n) (concat cmd " " n)) found)))
          (else '()))))

(define (normal-ex-write file bang)
  ":w FILE saves the buffer as FILE (C-x C-w); another file that exists
only with :w!."
  (let* ((old (get-buffer-name)) (r (fe-write-file file (if bang 1 0))))
    (cond ((= r 1)
           ;; vim-mode's tables follow the buffer's new name
           (let ((new (get-buffer-name)))
             (unless (string=? new old)
               (hashtable-set! *vim-states* new (hashtable-ref *vim-states* old 'normal))
               (hashtable-set! *vim-kinds* new (hashtable-ref *vim-kinds* old 'normal))
               (hashtable-delete! *vim-states* old)
               (hashtable-delete! *vim-kinds* old)))
           (message "\"" file "\" written"))
          ((= r -1) (message "E13: File exists (add ! to override)"))
          ((= r -2) (message "E139: File is loaded in another buffer"))
          (else (message "E212: Cannot write \"" file "\"")))))

(define (normal-command-line)
  (normal-ex (fe-ex-prompt)))

(define *normal-editing-keys*
  '("x" "X" "d" "D" "c" "C" "s" "S" "y" "Y" "p" "P" "u" "C-r" "r" "J" "~"
    ">" "<" "." "i" "a" "I" "A" "o" "O" "C-]" ":"))

(define (normal-digit? key)
  "A digit that is part of a count (0 alone is a motion)."
  (and (= (string-length key) 1) (char-numeric? (string-ref key 0))
       (or (> *normal-count* 0) (not (string=? key "0")))))

(define (normal-add-digit key)
  (set! *normal-count* (min 1000000 (+ (* 10 *normal-count*) (- (char->integer (string-ref key 0)) 48)))))

(define (normal-jump-back line?)
  "`` and '': to where the last jump started, and again back; '' to the
line's first non-blank."
  (swap-with-jump-origin)
  (when line? (goto-char (first-non-blank (point))))
  (normal-clamp))

(define (normal-key key)
  (cond
   ;; `` and '' (Vim's marks are not kept: ` or ' then another key does nothing)
   ((member *normal-op* '("`" "'"))
    (let ((op *normal-op*)) (normal-reset) (when (string=? key op) (normal-jump-back (string=? op "'"))))
    #t)
   ((and (not *normal-op*) (member key '("`" "'")))
    (set! *normal-op* key) #t)
   ((and (not *normal-op*) (string=? key "C-o"))
    (normal-reset) (pop-to-mark) (normal-clamp) #t)
   ;; d3w: a count after the operator (r3 replaces with 3)
   ((and *normal-op* (not (string=? *normal-op* "r")) (normal-digit? key))
    (normal-add-digit key) #t)
   (*normal-op* (normal-pending key) #t)
   ;; a count: Scheme keeps it for the changes, C for the motions
   ((normal-digit? key) (normal-add-digit key) (fe-read-key key) #t)
   ((and (normal-visual?) (member key '("d" "x" "c" ">" "<" "J" "~")))
    (normal-visual key))
   ((and (string=? key "g") (not (normal-visual?)))
    (set! *normal-op* "g") (set! *normal-op-count* (normal-count)) (set! *normal-count* 0) #t)
   ((or (not (member key *normal-editing-keys*))
        (and (normal-visual?) (string=? key "y")))
    ;; motions, v, visual y, /, n, z ...: as in vim-mode, in C
    (set! *normal-count* 0)
    (let ((taken (or (= (fe-read-key key) 1) (vim-key key))))
      (unless (normal-visual?) (normal-clamp))
      taken))
   (else
    (let ((n (normal-count)) (counted (> *normal-count* 0)))
      (set! *normal-count* 0)
      (fe-read-mode 3)                     ; C forgets its count
      (cond
       ((member key '("d" "c" "y" ">" "<" "r"))
        (set! *normal-op* key) (set! *normal-op-count* n))
       ((string=? key "x") (normal-change! normal-delete-chars n))
       ((string=? key "X") (normal-change! normal-delete-chars-before n))
       ((string=? key "D") (normal-change! normal-delete-to-end n))
       ((string=? key "C") (normal-delete-to-end n) (goto-char (line-end (point))) (normal-leave))
       ((string=? key "s") (normal-delete-chars n) (normal-leave))
       ((string=? key "S") (normal-pending-cc n))
       ((string=? key "Y") (normal-remember (buffer-substring (line-start (point)) (normal-lines-end (point) n))))
       ((string=? key "p") (normal-change! (lambda (n) (normal-paste #t n)) n))
       ((string=? key "P") (normal-change! (lambda (n) (normal-paste #f n)) n))
       ((string=? key "u") (let loop ((k n)) (when (> k 0) (undo) (loop (- k 1)))))
       ((string=? key "C-r") (let loop ((k n)) (when (> k 0) (redo) (loop (- k 1)))))
       ((string=? key "J") (normal-change! normal-join-lines n))
       ((string=? key "~") (normal-change! normal-toggle-case n))
       ((string=? key ".")
        (if *normal-dot*
            ((car *normal-dot*) (if counted n (cdr *normal-dot*)))
            (message "Nothing to repeat")))
       ((string=? key "i") (normal-leave))
       ((string=? key "a")
        (let ((p (point))) (when (< p (line-end p)) (goto-char (normal-next-char-pos p))))
        (normal-leave))
       ((string=? key "I") (goto-char (first-non-blank (point))) (normal-leave))
       ((string=? key "A") (goto-char (line-end (point))) (normal-leave))
       ((string=? key "o") (normal-open-line #t))
       ((string=? key "O") (normal-open-line #f))
       ((string=? key ":") (normal-command-line))
       ((string=? key "C-]") (normal-leave)))
      #t))))

(define (normal-pending-cc n)
  (set! *normal-op* "c") (set! *normal-op-count* n) (normal-pending "c"))

;; loading this file again must not make the handler its own previous one
(define *normal-previous-handler*
  (if (eq? *modal-key-handler* 'normal-key-handler) 'vim-key-handler *modal-key-handler*))

(define (normal-jump-key? key op)
  "Keys that jump, as Vim's jump list counts them: the place they leave
goes to the mark ring (C-o and `` come back to it)."
  (or (member key '("G" "n" "N" "%" "/" "?" ":"))
      (and (equal? op "g") (string=? key "g"))))

(define (normal-key-recording-jumps key)
  (let ((op *normal-op*))
    (if (normal-jump-key? key op)
        (let ((result #f))
          (record-jump (lambda () (set! result (normal-key key))))
          result)
        (normal-key key))))

(define (normal-key-handler kind key)
  "The modal key handler (core.scm): normal mode first, then vim-mode's."
  (if (normal-active?)
      (if (eq? kind 'char)
          ;; each key's changes undo together, as each Emacs command's do
          (begin (command-boundary key) (normal-key-recording-jumps key))
          ;; named keys: arrows and the control keys of normal mode;
          ;; anything else (C-x C-s, M-x ...) is Emacs's
          (and (member key '("up" "down" "left" "right" "C-r" "C-d" "C-u" "C-g" "C-o" "RET" "C-]"))
               (begin (command-boundary key)
                      (normal-key (if (string=? key "RET") "\r" key)))))
      (and *normal-previous-handler*
           ((command-procedure *normal-previous-handler*) kind key))))

(set! *modal-key-handler* 'normal-key-handler)
