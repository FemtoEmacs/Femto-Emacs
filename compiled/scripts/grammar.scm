;;;; grammar.scm -- RASP, the English parser of sbcl-rasp, in the editor
;;;; (29 November 2026); Link Grammar (linkgram) too (30 November 2026)
;;;;
;;;;   M-x toggle-grammar   on and off, with the parser used last (RASP
;;;;                        at first); off (the default), the keys below
;;;;                        say how to turn it on, and nothing else runs
;;;;   M-x toggle-rasp      on with RASP (off when RASP is on)
;;;;   M-x toggle-linkgrammar  on with Link Grammar (off when it is on)
;;;;   C-x m                mark the sentence under the cursor
;;;;   C-x r                check the region with RASP's parser (*grammar*)
;;;;   C-x g                check the sentence under the cursor (C-x m, C-x r)
;;;;   C-x a                add link: the rules that would make Link Grammar
;;;;                        accept the sentence under the cursor; the user
;;;;                        chooses one, or none (29 December 2026)
;;;;   C-x l                record the sentences of the region as correct,
;;;;                        in ~/.chezemax/rasp-correct.scm (RASP) or
;;;;                        ~/.chezemax/lnkgram-correct.scm (Link Grammar)
;;;;
;;;; RASP describes the structure of a sentence it accepts and says which it
;;;; rejects; it never rewrites one.  The results (*grammar*) open below the
;;;; text; the words of the line under the cursor there light up in the
;;;; text, and the sentences RASP rejected stay underlined in it.  It is a chain of programs: a sentence
;;;; splitter, a tokeniser and a tagger in C, and the parser in SBCL.  C-x m
;;;; needs only the splitter, which knows abbreviations ("et al.", "Fig. 2",
;;;; "e.g."): it costs milliseconds, and runs only when asked.  Without it,
;;;; a simple rule marks the sentence.
;;;;
;;;; Where sbcl-rasp is: the folder named in ~/.chezemax/rasp-folder (one
;;;; line), or else ~/sbcl-rasp or ~/csand/c2s-cover/sbcl-rasp.  Only the
;;;; native editor (the terminal and the window) uses RASP: the browser's
;;;; grammar checker is Grammarly ([GRAMMAR]).
;;;;
;;;; Link Grammar is linkgram's build/linkgram-rasp, which writes its
;;;; analyses as RASP writes its own: the same commands show either.  It
;;;; is given one sentence a line, split as C-x m splits them (RASP's
;;;; splitter when sbcl-rasp is found, else the simple rule).  Where
;;;; linkgram is: the folder named in ~/.chezemax/linkgram-folder, or else
;;;; ~/linkgram or ~/csand/c2s-cover/linkgram.

(define *grammar-on* #f)
(define *rasp-folder* #f)          ; the sbcl-rasp folder, once found
(define *rasp-splitter* #f)        ; its rasp/bin/ARCH/sentence, or #f
(define *rasp-correct-file* "rasp-correct.scm")
(define *linkgram-correct-file* "lnkgram-correct.scm")
(define *grammar-parser* 'rasp)    ; the parser toggle-grammar turns on: rasp or linkgram
(define *linkgram-program* #f)     ; linkgram's build/linkgram-rasp, once found

(define (grammar-parser-name)
  (if (eq? *grammar-parser* 'linkgram) "Link Grammar" "RASP"))

;;; ------------------------------------------------------------------
;;; Finding RASP (only when M-x toggle-grammar turns it on)
;;; ------------------------------------------------------------------

(define (grammar-expand-home path)
  (if (and (> (string-length path) 1) (char=? (string-ref path 0) #\~) (char=? (string-ref path 1) #\/))
      (string-append (home-directory) (substring path 1 (string-length path)))
      path))

(define (grammar-folder-candidates)
  "The folders where sbcl-rasp may be, the one in ~/.chezemax/rasp-folder first."
  (let* ((named (file-contents (config-file "rasp-folder")))
         (named (and (string? named) (trim named)))
         (named (and named (> (string-length named) 0) (grammar-expand-home named))))
    (append (if named (list named) '())
            (list (string-append (home-directory) "/sbcl-rasp")
                  (string-append (home-directory) "/csand/c2s-cover/sbcl-rasp")))))

(define (grammar-directory? path)
  (let ((a (file-attributes path))) (and a (car a))))

(define (grammar-find-folder)
  "The first candidate that holds RASP (rasp/scripts/rasp.sh), or #f."
  (find (lambda (dir) (path.exists? (string-append dir "/rasp/scripts/rasp.sh")))
        (grammar-folder-candidates)))

(define (grammar-find-splitter folder)
  "rasp/bin/ARCH/sentence of FOLDER, for this system (ARCH ends in _darwin
or _linux), or #f when RASP was not built (make in sbcl-rasp)."
  (let* ((bin (string-append folder "/rasp/bin"))
         (names (or (and (grammar-directory? bin) (guard (e (#t #f)) (directory-files bin))) '()))
         (os (string-downcase (os-name)))
         (mine (filter (lambda (n) (string-suffix? (string-append "_" os) n)) names)))
    (let loop ((ns (append mine names)))
      (cond ((null? ns) #f)
            ;; a program of 0 bytes is a build that did not finish (29
            ;; November 2026: it answered nothing, and C-x m found no
            ;; sentence)
            ((let* ((f (string-append bin "/" (car ns) "/sentence")) (a (file-attributes f)))
               (and (file-executable? f) a (pair? (cdr a)) (> (cadr a) 0)))
             (string-append bin "/" (car ns) "/sentence"))
            (else (loop (cdr ns)))))))

(define (grammar-linkgram-candidates)
  "The folders where linkgram may be, the one in ~/.chezemax/linkgram-folder first."
  (let* ((named (file-contents (config-file "linkgram-folder")))
         (named (and (string? named) (trim named)))
         (named (and named (> (string-length named) 0) (grammar-expand-home named))))
    (append (if named (list named) '())
            (list (string-append (home-directory) "/linkgram")
                  (string-append (home-directory) "/csand/c2s-cover/linkgram")))))

(define (grammar-find-linkgram)
  "build/linkgram-rasp of the first candidate where make built it, or #f
(a program of 0 bytes is a build that did not finish)."
  (let loop ((ds (grammar-linkgram-candidates)))
    (if (null? ds) #f
        (let* ((f (string-append (car ds) "/build/linkgram-rasp")) (a (file-attributes f)))
          (if (and (file-executable? f) a (pair? (cdr a)) (> (cadr a) 0)) f (loop (cdr ds)))))))

(define (grammar-linkgram-version program)
  "What PROGRAM --version says (\"Link Grammar L-1.1 (linkgram, ...)\"):
\"Link Grammar L-1.1\", or \"Link Grammar\" when it does not say (a build
older than its --version)."
  (let* ((r (guard (e (#t #f)) (run-program program (list "--version") "" 10 #f)))
         (out (and (pair? r) (eqv? (caddr r) 0) (string? (car r)) (car r)))
         (line (and out (car (grammar-split-string out #\newline))))
         (words (and line (grammar-split-string line #\space))))
    (if (and words (>= (length words) 3) (equal? (car words) "Link") (equal? (cadr words) "Grammar"))
        (string-append "Link Grammar " (caddr words))
        "Link Grammar")))

(define (grammar-turn-off!)
  (set! *grammar-on* #f)
  (grammar-clear-marks! #f)
  (message "Grammar checker off"))

(define *grammar-help-buffer* "*grammar-help*")

(defcommand (linkgram-help)
  "Installation and use of LinkGram and RASP, on a page of their own."
  (let ((origin (get-buffer-name)) (saved-point (point)))
    (dynamic-wind
     (lambda () #f)
     (lambda ()
       (select-buffer *grammar-help-buffer*)
       (set-buffer-read-only! #f)
       (erase-buffer)
       (insert "q, C-c q or C-g: return to your text; arrows and Page Up/Down scroll.\n\n")
       (insert *grammar-help-text*)
       (goto-char 0)
       (fe-set-modified 0)
       (set-buffer-read-only! #t)
       (clear-message-line)
       (let loop ()
         (update-display)
         (let* ((key (get-key))
                (name (if (string=? key "") (get-key-name) ""))
                (binding (if (string=? key "") (get-key-binding) "")))
           (cond ((or (member key '("q" "Q")) (member name '("C-g" "C-c q"))) #t)
                 ((string=? name "C-c")
                  (let ((next (get-key))) (unless (member next '("q" "Q")) (loop))))
                 ((memq (hashtable-ref *keymap* name #f)
                        '(set-mark-command copy-region-command mark-whole-buffer
                          exchange-point-and-mark mark-paragraph mark-word
                          forward-word-command backward-word-command
                          forward-paragraph backward-paragraph))
                  (call-command (hashtable-ref *keymap* name #f)) (loop))
                 ((string=? binding "mouse")
                  (fe-mouse-event)
                  (let back ((k 0))
                    (when (and (< k (fe-window-count))
                               (not (string=? (get-buffer-name) *grammar-help-buffer*)))
                      (fe-other-window) (back (+ k 1))))
                  (loop))
                 ((member binding '("next-line" "previous-line" "forward-character" "backward-character"
                                    "forward-page" "backward-page" "beginning-of-buffer" "end-of-buffer"
                                    "beginning-of-line" "end-of-line" "search-forward" "search-backward" "set-mark" "copy-region"))
                  (execute-builtin binding) (loop))
                 (else (message "q, C-c q or C-g: return to your text") (loop))))))
     (lambda ()
       (select-buffer origin)
       (kill-buffer *grammar-help-buffer*)
       (goto-char saved-point)
       (clear-message-line)))))

(defcommand (linkgrammar-help)
  "Another name for linkgram-help."
  (linkgram-help))

(define (grammar-turn-on! parser)
  "Turn the checker on with PARSER (rasp or linkgram), or say why not.
Link Grammar uses RASP's splitter too, when sbcl-rasp is found.  Only one
parser is on at a time: turning one on turns the other off, and the
sentences the other underlined are no longer underlined (1 December
2026); if PARSER is not found, the other stays on."
  (let* ((folder (grammar-find-folder))
         (other (and *grammar-on* (not (eq? *grammar-parser* parser)) *grammar-parser*))
         (switched (lambda (on text)
                     ;; the other parser off: its marks go
                     (when other (grammar-clear-marks! #f))
                     (message (if other
                                  (string-append on ", " (if (eq? other 'linkgram) "Link Grammar" "RASP") " off" text)
                                  (string-append on text))))))
    (if (eq? parser 'linkgram)
        (let ((program (grammar-find-linkgram)))
          (if (not program)
              (linkgram-help)
              (begin
                (set! *linkgram-program* program)
                (set! *rasp-folder* folder)
                (set! *rasp-splitter* (and folder (grammar-find-splitter folder)))
                (set! *rasp-parser* (and folder (grammar-find-parser folder)))
                (set! *grammar-parser* 'linkgram)
                (set! *grammar-on* #t)
                (switched (string-append (grammar-linkgram-version program) " on")
                          ": C-x g checks a sentence, C-x r the region (C-h: Grammar)"))))
        (if (not folder)
            (linkgram-help)
            (begin
              (set! *rasp-folder* folder)
              (set! *rasp-splitter* (grammar-find-splitter folder))
              (set! *rasp-parser* (grammar-find-parser folder))
              (set! *grammar-parser* 'rasp)
              (set! *grammar-on* #t)
              (switched (if other "RASP on" "Grammar checker on")
                        (cond (*rasp-parser* ": C-x g checks a sentence, C-x r the region (C-h: Grammar)")
                              (*rasp-splitter* ", but RASP's parser is not built (make in sbcl-rasp): C-x m and C-x l only")
                              (else ", but RASP is not built (make in sbcl-rasp): C-x m uses a simple rule"))))))))

(define (grammar-in-browser?)
  (and (string=? (fe-backend) "browser")
       (begin (message "In the browser, the grammar checker is Grammarly ([GRAMMAR]); RASP and Link Grammar are for the terminal and the window")
              #t)))

(defcommand (toggle-grammar)
  "Turn the grammar checker on (with the parser used last: RASP at first)
or off (C-x m, C-x r, C-x g, C-x l)."
  (cond ((grammar-in-browser?) #f)
        (*grammar-on* (grammar-turn-off!))
        (else (grammar-turn-on! *grammar-parser*))))

(defcommand (toggle-rasp)
  "The grammar checker with RASP: on, or off when RASP is on."
  (cond ((grammar-in-browser?) #f)
        ((and *grammar-on* (eq? *grammar-parser* 'rasp)) (grammar-turn-off!))
        (else (grammar-turn-on! 'rasp))))

(defcommand (toggle-linkgrammar)
  "The grammar checker with Link Grammar: on, or off when it is on."
  (cond ((grammar-in-browser?) #f)
        ((and *grammar-on* (eq? *grammar-parser* 'linkgram)) (grammar-turn-off!))
        (else (grammar-turn-on! 'linkgram))))

(define (grammar-off-message key)
  (message key ": the grammar checker is off; M-x toggle-grammar turns it on"))

;;; ------------------------------------------------------------------
;;; Paragraphs and sentences (bytes of the buffer)
;;; ------------------------------------------------------------------

(define *grammar-reach* 65536)     ; how far a paragraph is looked for

(define (grammar-line-boundary? text ls le)
  "Is the line [LS, LE) of TEXT outside a paragraph's prose: blank, an Org
keyword (#+...), an Org or Markdown heading, a table row or a code fence?"
  (let loop ((i ls))
    (cond ((>= i le) #t)                                         ; blank
          ((memv (bytevector-u8-ref text i) '(32 9 13)) (loop (+ i 1)))
          (else
           (let ((b (bytevector-u8-ref text i))
                 (b2 (if (< (+ i 1) le) (bytevector-u8-ref text (+ i 1)) 0)))
             (or (and (= b 35) (= i ls))                         ; # heading, #+keyword
                 (and (= b 42) (= i ls)                          ; * Org heading
                      (let star ((k i)) (cond ((>= k le) #f)
                                              ((= (bytevector-u8-ref text k) 42) (star (+ k 1)))
                                              (else (= (bytevector-u8-ref text k) 32)))))
                 (= b 124)                                       ; | a table
                 (and (= b 96) (= b2 96))))))))                  ; ``` a fence

(define (grammar-list-item? text ls le)
  "Does the line start a list item (- x, + x, 1. x)?  It starts a paragraph."
  (let loop ((i ls))
    (if (>= i le) #f
        (let ((b (bytevector-u8-ref text i)))
          (cond ((memv b '(32 9)) (loop (+ i 1)))
                ((memv b '(45 43)) (and (< (+ i 1) le) (= (bytevector-u8-ref text (+ i 1)) 32)))
                ((and (>= b 48) (<= b 57))
                 (let digits ((k i))
                   (cond ((>= k le) #f)
                         ((let ((c (bytevector-u8-ref text k))) (and (>= c 48) (<= c 57))) (digits (+ k 1)))
                         (else (and (memv (bytevector-u8-ref text k) '(46 41))
                                    (< (+ k 1) le) (= (bytevector-u8-ref text (+ k 1)) 32))))))
                (else #f))))))

(define (grammar-paragraph p)
  "(start . end): the paragraph around P, as buffer offsets, or #f when P
is on a blank line, a heading or another line that is not prose."
  (let* ((size (buffer-size))
         (from (max 0 (- p *grammar-reach*)))
         (to (min size (+ p *grammar-reach*)))
         (text (buffer-bytes from to))
         (n (bytevector-length text))
         (rel (- p from))
         (ls-of (lambda (i) (let loop ((k (- (min i n) 1)))
                              (cond ((< k 0) 0) ((= (bytevector-u8-ref text k) 10) (+ k 1)) (else (loop (- k 1)))))))
         (le-of (lambda (i) (let loop ((k i))
                              (cond ((>= k n) n) ((= (bytevector-u8-ref text k) 10) k) (else (loop (+ k 1))))))))
    (let* ((ls (ls-of rel)) (le (le-of ls)))
      (and (not (grammar-line-boundary? text ls le))
           (not (grammar-in-code? text ls))
           (let ((start (let up ((ls ls))
                          (if (or (= ls 0) (grammar-list-item? text ls (le-of ls))) ls
                              (let* ((pls (ls-of (- ls 1))) (ple (- ls 1)))
                                (if (grammar-line-boundary? text pls ple) ls (up pls))))))
                 (end (let down ((le le))
                        (if (>= le n) le
                            (let* ((nls (+ le 1)) (nle (le-of nls)))
                              (if (or (grammar-line-boundary? text nls nle) (grammar-list-item? text nls nle))
                                  le (down nle)))))))
             ;; a list item: its text starts after the marker (- , + , 1. )
             (cons (+ from (grammar-past-marker text start (le-of start))) (+ from end)))))))

(define (grammar-in-code? text ls)
  "Is the line at LS of TEXT inside a code block: after a ``` line or a
#+begin_src (or _example) line with no closing line in between?  Read
from the start of TEXT (some 64 KB before the cursor)."
  (let loop ((i 0) (in #f))
    (if (>= i ls) in
        (let* ((le (let f ((k i)) (cond ((>= k (bytevector-length text)) k)
                                         ((= (bytevector-u8-ref text k) 10) k)
                                         (else (f (+ k 1))))))
               (line (string-downcase (utf8->string (bytevector-copy text i (min le (+ i 16))))))
               (line (let trim-left ((l line)) (if (and (> (string-length l) 0) (memv (string-ref l 0) '(#\space #\tab)))
                                                   (trim-left (substring l 1 (string-length l))) l)))
               (in (cond ((string-prefix? "```" line) (not in))
                         ((or (string-prefix? "#+begin_src" line) (string-prefix? "#+begin_example" line)) #t)
                         ((or (string-prefix? "#+end_src" line) (string-prefix? "#+end_example" line)) #f)
                         (else in))))
          (loop (+ le 1) in)))))

(define (grammar-past-marker text ls le)
  "Past the list marker at LS, if LS starts a line of TEXT (only the text
there begins a list item: \"2020) used\" in a sentence is no marker)."
  (if (or (and (> ls 0) (not (let back ((k (- ls 1)))
                               (cond ((< k 0) #t)
                                     ((= (bytevector-u8-ref text k) 10) #t)
                                     ((memv (bytevector-u8-ref text k) '(32 9)) (back (- k 1)))
                                     (else #f)))))
          (not (grammar-list-item? text ls le)))
      ls
      (let* ((i (let skip ((i ls)) (if (memv (bytevector-u8-ref text i) '(32 9)) (skip (+ i 1)) i)))
             (j (let mark ((j i)) (if (= (bytevector-u8-ref text j) 32) j (mark (+ j 1))))))
        (+ j 1))))

(define (grammar-blank? b) (memv b '(32 9 10 13)))

(define (grammar-trim text start end)
  "START and END of TEXT moved past white space at both ends: (start . end)."
  (let* ((s (let loop ((i start)) (if (and (< i end) (grammar-blank? (bytevector-u8-ref text i))) (loop (+ i 1)) i)))
         (e (let loop ((j end)) (if (and (> j s) (grammar-blank? (bytevector-u8-ref text (- j 1)))) (loop (- j 1)) j))))
    (cons s e)))

(define (grammar-unwrap text)
  "A copy of TEXT (bytes) with each single newline a space: the lines of a
paragraph become one, and a blank line still ends it.  No byte moves.
RASP's splitter is given this, without its -h: with -h (a single newline
inside a sentence) it never split at a period that ends a line, and
\"...to test drugs.\\nHowever, Perry...\" came back as one sentence
(trnRASP-1.org, 29 November 2026)."
  (let* ((n (bytevector-length text)) (out (bytevector-copy text 0 n)))
    (let loop ((i 0))
      (when (< i n)
        (when (and (= (bytevector-u8-ref text i) 10)
                   (not (and (> i 0) (= (bytevector-u8-ref text (- i 1)) 10)))
                   (not (and (< (+ i 1) n) (= (bytevector-u8-ref text (+ i 1)) 10))))
          (bytevector-u8-set! out i 32))
        (loop (+ i 1))))
    out))

(define (grammar-split-rasp text)
  "The sentence starts in TEXT (bytes) by RASP's splitter: a list of
offsets, or #f when it cannot be run.  The splitter writes the text back
with ^ and a space before each sentence; nothing else changes, so the
offsets come from walking both texts together.  It is given the text
unwrapped (grammar-unwrap): the same bytes, a single newline a space."
  (and *rasp-splitter*
       (let* ((text (grammar-unwrap text))
              (r (guard (e (#t #f)) (run-program *rasp-splitter* '() (utf8->string text) 10 #f)))
              (out (and (pair? r) (string? (car r)) (eqv? (caddr r) 0) (string->utf8 (car r)))))
         (and out
              (let ((n (bytevector-length text)) (m (bytevector-length out)))
                (let loop ((i 0) (j 0) (starts '()))
                  (cond
                    ;; the whole text came back, with a sentence at least;
                    ;; anything else is not RASP's answer: the simple rule
                    ((>= j m) (and (= i n) (pair? starts) (reverse starts)))
                    ((and (< (+ j 1) m) (= (bytevector-u8-ref out j) 94) (= (bytevector-u8-ref out (+ j 1)) 32)
                          (not (and (< (+ i 1) n) (= (bytevector-u8-ref text i) 94) (= (bytevector-u8-ref text (+ i 1)) 32))))
                     (loop i (+ j 2) (cons i starts)))
                    ((>= i n) (and (pair? starts) (reverse starts)))   ; what it added at the end
                    ((= (bytevector-u8-ref out j) (bytevector-u8-ref text i)) (loop (+ i 1) (+ j 1) starts))
                    (else #f))))))))                    ; not the text sent: the simple rule

(define (grammar-split-simple text)
  "The sentence starts in TEXT by a simple rule: after ., ! or ?, white
space, and a capital letter, a digit or an opening quote or bracket."
  (let ((n (bytevector-length text)))
    (let loop ((i 0) (starts (list 0)))
      (if (>= i n) (reverse starts)
          (let ((b (bytevector-u8-ref text i)))
            (cond
              ;; a blank line: the next text starts a sentence
              ((and (= b 10) (let blank ((k (+ i 1)))
                               (and (< k n) (let ((c (bytevector-u8-ref text k)))
                                              (cond ((= c 10) #t) ((memv c '(32 9 13)) (blank (+ k 1))) (else #f))))))
               (let ((j (let skip ((j (+ i 1))) (if (and (< j n) (grammar-blank? (bytevector-u8-ref text j))) (skip (+ j 1)) j))))
                 (loop j (if (< j n) (cons j starts) starts))))
              (else
            (if (and (memv b '(46 33 63)) (< (+ i 1) n) (grammar-blank? (bytevector-u8-ref text (+ i 1))))
                (let* ((j (let skip ((j (+ i 1))) (if (and (< j n) (grammar-blank? (bytevector-u8-ref text j))) (skip (+ j 1)) j)))
                       (c (if (< j n) (bytevector-u8-ref text j) 0)))
                  (if (or (and (>= c 65) (<= c 90)) (and (>= c 48) (<= c 57)) (memv c '(34 39 40 91)) (>= c 192))
                      (loop j (cons j starts))
                      (loop (+ i 1) starts)))
                (loop (+ i 1) starts)))))))))

(define (grammar-sentences text)
  "The sentences of TEXT (bytes): ((start . end) ...) without the white
space around them, and whether RASP's splitter found them."
  (let* ((rasp (grammar-split-rasp text))
         (starts (or rasp (grammar-split-simple text)))
         (n (bytevector-length text)))
    (values
     (let loop ((ss starts) (out '()))
       (if (null? ss) (reverse out)
           (let* ((s (car ss)) (e (if (pair? (cdr ss)) (cadr ss) n)) (t (grammar-trim text s e)))
             (loop (cdr ss) (if (< (car t) (cdr t)) (cons t out) out)))))
     (and rasp #t))))

(define (grammar-sentence-at p)
  "(start end by-rasp): the sentence around P, as buffer offsets, or #f."
  (let ((para (grammar-paragraph p)))
    (and para
         (let* ((from (car para)) (text (buffer-bytes from (cdr para))) (rel (- p from)))
           (let-values (((sentences by-rasp) (grammar-sentences text)))
             (and (pair? sentences)
                  ;; the last sentence that starts at or before P (P between
                  ;; two sentences: the one before); before the first, the first
                  (let loop ((ss sentences) (best (car sentences)))
                    (if (or (null? ss) (> (car (car ss)) rel))
                        (list (+ from (car best)) (+ from (cdr best)) by-rasp)
                        (loop (cdr ss) (car ss))))))))))

;;; ------------------------------------------------------------------
;;; The commands
;;; ------------------------------------------------------------------

(define (grammar-first-words start end)
  (let* ((s (buffer-substring start (min end (+ start 60))))
         (s (list->string (map (lambda (c) (if (memv c '(#\newline #\tab)) #\space c)) (string->list s)))))
    (if (> end (+ start 60)) (string-append s "...") s)))

(define (grammar-title-at p)
  "(start end #t): the title of the heading line at P, or #f."
  (let* ((ls (line-start p)) (le (line-end p)) (text (buffer-bytes ls le))
         (t (grammar-heading-text text 0 (bytevector-length text))))
    (and t (let ((tr (grammar-trim text t (bytevector-length text))))
             (and (< (car tr) (cdr tr)) (list (+ ls (car tr)) (+ ls (cdr tr)) #t))))))

(define (grammar-sentence-or-title-at p)
  (or (grammar-title-at p) (grammar-sentence-at p)))

(defcommand (grammar-mark-sentence)
  "C-x m: mark the sentence (or the title) under the cursor (the cursor at its start)."
  (if (not *grammar-on*) (grammar-off-message "C-x m")
      (let ((s (grammar-sentence-or-title-at (point))))
        (if (not s)
            (message "C-x m: no sentence here (a blank line, a table or code)")
            (begin
              (goto-char (car s))
              (set-mark (cadr s))
              (message (if (caddr s) "Sentence: " "Sentence (simple rule, RASP's splitter not built): ")
                       (grammar-first-words (car s) (cadr s))))))))

(define (grammar-prose-only text)
  "TEXT with only its prose, for C-x l (which keeps the sentences as
strings, so the offsets may change): the lines that are not prose
(headings, #+ lines, tables, code blocks and their fences) become blank
lines, which end a sentence, and a list item gets a blank line before it
and loses its marker, since RASP's splitter does not start a sentence
there."
  (let ((n (bytevector-length text)) (newline (bytevector 10)))
    (let loop ((i 0) (in #f) (chunks '()))
      (if (>= i n) (apply bytevector-append (reverse chunks))
          (let* ((le (let f ((k i)) (cond ((>= k n) k) ((= (bytevector-u8-ref text k) 10) k) (else (f (+ k 1))))))
                 (head (string-downcase (utf8->string (bytevector-copy text i (min le (+ i 16))))))
                 (fence (or (string-prefix? "```" head) (string-prefix? "#+begin_" head) (string-prefix? "#+end_" head)))
                 (in-after (cond ((string-prefix? "```" head) (not in))
                                 ((or (string-prefix? "#+begin_src" head) (string-prefix? "#+begin_example" head)) #t)
                                 ((or (string-prefix? "#+end_src" head) (string-prefix? "#+end_example" head)) #f)
                                 (else in))))
            (loop (+ le 1) in-after
                  (cons newline
                        (cond ((or in fence (grammar-line-boundary? text i le)) chunks)
                              ((grammar-list-item? text i le)
                               (cons (bytevector-copy text (grammar-past-marker text i le) le) (cons newline chunks)))
                              (else (cons (bytevector-copy text i le) chunks))))))))))

;;; What C-x r and C-x g send RASP (29 November 2026).  RASP accepts a
;;; colon followed by what it announces ("They said: A physical symbol
;;; system has ..."), but not a sentence that ends at the colon, nor one
;;; with a dash after it ("They said: - A ...").  In a text, what a colon
;;; announces often comes after a line break, a blank line, a list marker
;;; or a dash: the editor knows those, so it joins the two for RASP.
;;; Titles (Org and Markdown headings) are checked too, each on its own.

(define (grammar-heading-text text i le)
  "The title of the heading line [I, LE) of TEXT (* Title, # Title): the
offset where its text starts, or #f when the line is no heading.  An empty
line has no first byte to read (29 December 2026: C-x g on one stopped
with \"an index out of range\")."
  (let ((b (if (< i le) (bytevector-u8-ref text i) 0)))
    (and (memv b '(42 35))
         (let marks ((k i))
           (cond ((>= k le) #f)
                 ((= (bytevector-u8-ref text k) b) (marks (+ k 1)))
                 ((= (bytevector-u8-ref text k) 32)
                  (let skip ((j k)) (if (and (< j le) (= (bytevector-u8-ref text j) 32)) (skip (+ j 1)) (and (< j le) j))))
                 (else #f))))))

(define (grammar-dash-start text i le)
  "After a dash and a space at the start of the line [I, LE) (-, --, a
dash of two or three bytes), or #f."
  (let* ((i (let skip ((k i)) (if (and (< k le) (memv (bytevector-u8-ref text k) '(32 9))) (skip (+ k 1)) k)))
         (j (cond ((and (< (+ i 1) le) (= (bytevector-u8-ref text i) 45) (= (bytevector-u8-ref text (+ i 1)) 45)) (+ i 2))
                  ((and (< i le) (= (bytevector-u8-ref text i) 45)) (+ i 1))
                  ((and (< (+ i 2) le) (= (bytevector-u8-ref text i) #xE2) (= (bytevector-u8-ref text (+ i 1)) #x80)
                        (memv (bytevector-u8-ref text (+ i 2)) '(#x93 #x94)))
                   (+ i 3))
                  (else #f))))
    (and j (< j le) (= (bytevector-u8-ref text j) 32) (+ j 1))))

(define (grammar-ends-with-colon? text i le)
  (let loop ((k le)) (and (> k i) (let ((b (bytevector-u8-ref text (- k 1))))
                                    (cond ((memv b '(32 9 13)) (loop (- k 1))) (else (= b 58)))))))

(define (grammar-without-colon-dashes str)
  "STR with a dash after a colon dropped: \"said: - A\" -> \"said: A\"."
  (let loop ((cs (string->list str)) (out '()))
    (cond ((null? cs) (list->string (reverse out)))
          ((and (char=? (car cs) #\:) (pair? (cdr cs)) (char=? (cadr cs) #\space))
           (let skip ((r (cddr cs)))
             (cond ((and (pair? r) (memv (car r) '(#\- #\x2014 #\x2013))) (skip (cdr r)))
                   ((and (not (eq? r (cddr cs))) (pair? r) (char=? (car r) #\space))
                    (loop (cdr r) (cons #\space (cons #\: out))))
                   (else (loop (cdr cs) (cons #\: out))))))
          (else (loop (cdr cs) (cons (car cs) out))))))

(define (grammar-check-prose text)
  "What C-x r and C-x g send RASP for TEXT (bytes), as a string: the
prose of grammar-prose-only, but with titles (each its own paragraph),
and a line ending in a colon joined to the prose that follows it, past
blank lines, a list marker or a dash."
  (let ((n (bytevector-length text)) (newline (bytevector 10)) (space (bytevector 32)))
    (let loop ((i 0) (in #f) (join #f) (chunks '()))
      (if (>= i n)
          (grammar-without-colon-dashes (utf8->string (apply bytevector-append (reverse chunks))))
          (let* ((le (let f ((k i)) (cond ((>= k n) k) ((= (bytevector-u8-ref text k) 10) k) (else (f (+ k 1))))))
                 (head (string-downcase (utf8->string (bytevector-copy text i (min le (+ i 16))))))
                 (fence (or (string-prefix? "```" head) (string-prefix? "#+begin_" head) (string-prefix? "#+end_" head)))
                 (in-after (cond ((string-prefix? "```" head) (not in))
                                 ((or (string-prefix? "#+begin_src" head) (string-prefix? "#+begin_example" head)) #t)
                                 ((or (string-prefix? "#+end_src" head) (string-prefix? "#+end_example" head)) #f)
                                 (else in)))
                 ;; a quotation's own lines (#+begin_quote, #+begin_quotation,
                 ;; #+end_quote ...): its text is prose, and a colon before it
                 ;; announces it
                 (quote-line (or (string-prefix? "#+begin_quot" head) (string-prefix? "#+end_quot" head)))
                 (blank (or quote-line
                            (let b ((k i)) (or (>= k le) (and (memv (bytevector-u8-ref text k) '(32 9 13)) (b (+ k 1)))))))
                 (title (and (not in) (not fence) (grammar-heading-text text i le)))
                 (start (cond ((or in fence blank title (grammar-line-boundary? text i le)) #f)
                              ((grammar-list-item? text i le) (grammar-past-marker text i le))
                              ((grammar-dash-start text i le))
                              (else i)))
                 (item (and start (not (= start i)))))
            (cond
              ;; a title: a paragraph of its own, blank lines around it
              (title
               (loop (+ le 1) in-after #f
                     (cons newline (cons newline (cons (bytevector-copy text title le) (cons newline chunks))))))
              (blank (loop (+ le 1) in-after join (cons newline chunks)))
              ((not start) (loop (+ le 1) in-after #f (cons newline chunks)))
              (else
               (let ((chunks (if join
                                 (cons space (let pop ((c chunks)) (if (and (pair? c) (eq? (car c) newline)) (pop (cdr c)) c)))
                                 (if item (cons newline chunks) chunks))))
                 (loop (+ le 1) in-after (grammar-ends-with-colon? text start le)
                       (cons newline (cons (bytevector-copy text start le) chunks)))))))))))

(define (grammar-region-sentences start end)
  "The sentences of the text from START to END, as strings, each on one
line (a newline inside one becomes a space)."
  (let ((text (grammar-prose-only (buffer-bytes start end))))
    (let-values (((sentences by-rasp) (grammar-sentences text)))
      (map (lambda (s)
             (let ((str (utf8->string (bytevector-copy text (grammar-past-marker text (car s) (cdr s)) (cdr s)))))
               (list->string (let loop ((cs (string->list str)) (out '()) (space #f))
                               (cond ((null? cs) (reverse out))
                                     ((memv (car cs) '(#\space #\tab #\newline #\return))
                                      (loop (cdr cs) (if space out (cons #\space out)) #t))
                                     (else (loop (cdr cs) (cons (car cs) out) #f)))))))
           sentences))))

(define (grammar-correct-file)
  "The file C-x l writes, for the parser that is on (1 December 2026: it
was rasp-correct.scm for Link Grammar too)."
  (if (eq? *grammar-parser* 'linkgram) *linkgram-correct-file* *rasp-correct-file*))

(define (grammar-correct-header)
  (if (eq? *grammar-parser* 'linkgram)
      ";;; lnkgram-correct.scm -- sentences recorded as correct with C-x l in\n;;; Chezweb, for teaching Link Grammar (linkgram) to accept them\n"
      ";;; rasp-correct.scm -- sentences recorded as correct with C-x l in\n;;; Chezweb, for teaching RASP (sbcl-rasp) to accept them\n"))

(define (grammar-record! sentences source)
  "Add SENTENCES to the parser's file in ~/.chezemax (grammar-correct-file),
one s-expression each: (sentence TEXT (file SOURCE) (date DATE) (PARSER
not-checked)), PARSER rasp or linkgram.  The date is the file's own time
after a first write, so no clock is needed."
  (let* ((path (config-file (grammar-correct-file)))
         (old (let ((c (file-contents path))) (if (string? c) c (grammar-correct-header))))
         (write-all (lambda (text) (call-with-output-file path (lambda (p) (write-string text p))))))
    (write-all old)
    (let* ((a (file-attributes path))
           (date (if (and a (pair? (cddr a))) (format-time (caddr a)) "unknown"))
           (p (open-output-string)))
      (write-string old p)
      (unless (or (= (string-length old) 0) (char=? (string-ref old (- (string-length old) 1)) #\newline))
        (newline p))
      (for-each (lambda (s)
                  (write (list 'sentence s (list 'file source) (list 'date date) (list *grammar-parser* 'not-checked)) p)
                  (newline p))
                sentences)
      (write-all (get-output-string p))
      path)))

(defcommand (grammar-record-correct)
  "C-x l: record the sentences of the region as correct, for the parser that
is on (RASP or Link Grammar) to learn."
  (cond
    ((not *grammar-on*) (grammar-off-message "C-x l"))
    ((or (not (mark)) (not (region-active-p)) (= (mark) (point)))
     (message "C-x l: mark the sentence first (C-x m)"))
    (else
     (let* ((start (min (mark) (point))) (end (max (mark) (point)))
            (sentences (grammar-region-sentences start end))
            (source (or (buffer-filename) (get-buffer-name))))
       (cond ((null? sentences) (message "C-x l: no sentence in the region"))
             ((and (> (length sentences) 1)
                   (not (yes-p (concat "The region has " (number->string (length sentences))
                                       " sentences; record them all as correct?"))))
              (message "Nothing recorded"))
             (else
              (let ((path (guard (e (#t #f)) (grammar-record! sentences source))))
                (grammar-set-marks! (fe-buffer-id) (get-buffer-name) start end '())
                (deactivate-mark)
                (message (if path
                             (concat "Recorded " (plural (length sentences) "sentence") " as correct in ~/.chezemax/" (grammar-correct-file))
                             (concat "C-x l: could not write ~/.chezemax/" (grammar-correct-file)))))))))))

;;; ------------------------------------------------------------------
;;; Step 2: RASP's parser (C-x r, C-x g) and the *grammar* buffer
;;; ------------------------------------------------------------------
;;;
;;; rasp/scripts/rasp.sh -p "-o gt" runs the whole chain once, on the text
;;; unwrapped (grammar-unwrap: a single newline a space): about a
;;; second, its start included, so it is started for each check and no
;;; process is left running.  For each sentence it writes
;;;
;;;   (|These| |tools| |help| |me| |write| |.|) 1 ; (-5.538)
;;;   tree-rasp: 1
;;;   (|T/txt-sc1/-+| (|S/np_vp| (|NP/det_n1| |these:0_DD2| ...) ...) ...)
;;;   gr-list: 1
;;;   (|ncsubj| |help:2_VV0| |tool+s:1_NN2| _)
;;;
;;; the words, the number of parses (0: rejected) and their scores, the
;;; best tree, and the grammatical relations.  A leaf is LEMMA:N_TAG, N
;;; the word's place in the sentence, TAG its part of speech (CLAWS).  A
;;; rejected sentence gets a tree too, T/frag: the parts RASP found.

(define *grammar-buffer* "*grammar*")
(define *rasp-parser* #f)          ; rasp/scripts/rasp.sh, when the parser is built

(define (grammar-find-parser folder)
  "rasp/scripts/rasp.sh, when rasp/bin/ARCH/gde-sbcl, the parser, is built."
  (and *rasp-splitter*
       (let* ((dir (substring *rasp-splitter* 0 (- (string-length *rasp-splitter*) (string-length "/sentence"))))
              (a (file-attributes (string-append dir "/gde-sbcl"))))
         (and a (pair? (cdr a)) (> (cadr a) 0)
              (string-append folder "/rasp/scripts/rasp.sh")))))

;;; Reading RASP's output: lists, |atoms| and bare atoms

(define (grammar-tokens str)
  "The tokens of STR: open, close, or a string (an atom, | | removed)."
  (let ((n (string-length str)))
    (let loop ((i 0) (out '()))
      (if (>= i n) (reverse out)
          (let ((c (string-ref str i)))
            (cond ((memv c '(#\space #\tab #\newline #\return)) (loop (+ i 1) out))
                  ((char=? c #\() (loop (+ i 1) (cons 'open out)))
                  ((char=? c #\)) (loop (+ i 1) (cons 'close out)))
                  ((char=? c #\|)
                   (let bar ((j (+ i 1)) (acc '()))
                     (cond ((>= j n) (loop j (cons (list->string (reverse acc)) out)))
                           ((char=? (string-ref str j) #\\)
                            (bar (+ j 2) (if (< (+ j 1) n) (cons (string-ref str (+ j 1)) acc) acc)))
                           ((char=? (string-ref str j) #\|) (loop (+ j 1) (cons (list->string (reverse acc)) out)))
                           (else (bar (+ j 1) (cons (string-ref str j) acc))))))
                  (else
                   (let atom ((j i))
                     (if (and (< j n) (not (memv (string-ref str j) '(#\space #\tab #\newline #\return #\( #\)))))
                         (atom (+ j 1))
                         (loop j (cons (substring str i j) out)))))))))))

(define (grammar-read tokens)
  "One datum from TOKENS: (datum . rest).  A list is a Scheme list of
data; an atom, a string."
  (cond ((null? tokens) (cons #f '()))
        ((eq? (car tokens) 'open)
         (let loop ((ts (cdr tokens)) (acc '()))
           (cond ((null? ts) (cons (reverse acc) '()))
                 ((eq? (car ts) 'close) (cons (reverse acc) (cdr ts)))
                 (else (let ((r (grammar-read ts))) (loop (cdr r) (cons (car r) acc)))))))
        ((eq? (car tokens) 'close) (grammar-read (cdr tokens)))
        (else (cons (car tokens) (cdr tokens)))))

(define (grammar-integer? x)
  (and (string? x) (> (string-length x) 0)
       (let loop ((i 0)) (or (= i (string-length x)) (and (char-numeric? (string-ref x i)) (loop (+ i 1)))))))

(define (grammar-parse-output str)
  "RASP's output as a list of sentences, each (words parses tree grs):
WORDS the sentence's words, PARSES how many parses (0: rejected), TREE
the best tree or #f, GRS the grammatical relations."
  (let loop ((ts (grammar-tokens str)) (out '()) (cur #f))
    (define (flush) (if cur (cons (reverse-grs cur) out) out))
    (define (reverse-grs c) (append (list (car c) (cadr c) (caddr c) (reverse (cadddr c))) (cddddr c)))
    (if (null? ts) (reverse (flush))
        (let* ((r (grammar-read ts)) (d (car r)) (rest (cdr r)))
          (cond
            ;; a sentence: (words) N ; (scores)
            ((and (pair? d) (pair? rest) (grammar-integer? (car rest)))
             (let* ((parses (string->number (car rest)))
                    (rest (cdr rest))
                    (rest (if (and (pair? rest) (equal? (car rest) ";")) (cdr (grammar-read (cdr rest))) rest)))
               (loop rest (flush) (list d parses #f '()))))
            ;; tree-rasp: K, then the tree
            ((and (equal? d "tree-rasp:") cur)
             (let* ((rest (if (and (pair? rest) (grammar-integer? (car rest))) (cdr rest) rest))
                    (t (grammar-read rest)))
               (loop (cdr t) out (append (list (car cur) (cadr cur) (car t) (cadddr cur)) (cddddr cur)))))
            ((and (equal? d "gr-list:") cur)
             (loop (if (and (pair? rest) (grammar-integer? (car rest))) (cdr rest) rest) out cur))
            ;; L-2.6 metadata is not a grammatical relation. Legacy RASP
            ;; records retain their four fields; Link Grammar adds a fifth.
            ((and (pair? d) (equal? (car d) "linkgram-diagnostics") cur)
             (loop rest out (list (car cur) (cadr cur) (caddr cur) (cadddr cur) (cdr d))))
            ;; a relation
            ((and (pair? d) cur)
             (loop rest out (append (list (car cur) (cadr cur) (caddr cur) (cons d (cadddr cur))) (cddddr cur))))
            (else (loop rest out cur)))))))

;;; Leaves: LEMMA:N_TAG

(define (grammar-leaf? x) (string? x))

(define (grammar-leaf-parts leaf)
  "(n tag) of LEMMA:N_TAG, or #f."
  (let* ((len (string-length leaf))
         (us (let loop ((i (- len 1))) (cond ((< i 0) #f) ((char=? (string-ref leaf i) #\_) i) (else (loop (- i 1))))))
         (colon (and us (let loop ((i (- us 1))) (cond ((< i 0) #f) ((char=? (string-ref leaf i) #\:) i) (else (loop (- i 1))))))))
    (and colon
         (let ((n (string->number (substring leaf (+ colon 1) us))))
           (and n (list n (substring leaf (+ us 1) len)))))))

(define (grammar-leaf-word words leaf)
  "The word of LEAF as written in the sentence (its place in WORDS)."
  (let ((p (grammar-leaf-parts leaf)))
    (if (and p (< (car p) (length words))) (list-ref words (car p)) leaf)))

(define (grammar-leaves tree)
  (cond ((grammar-leaf? tree) (list tree))
        ((pair? tree) (apply append (map grammar-leaves (cdr tree))))
        (else '())))

(define (grammar-join-words ws)
  "WS joined as text: no space before . , ; : ! ? ) or after (."
  (let loop ((ws ws) (out "") (after-open #t))
    (if (null? ws) out
        (let* ((w (car ws))
               (tight (or after-open (member w '("." "," ";" ":" "!" "?" ")" "'s" "'" "n't" "'re" "'ve" "'ll" "'d" "'m")))))
          (loop (cdr ws) (string-append out (if tight "" " ") w) (equal? w "("))))))

(define (grammar-node-text words tree)
  (grammar-join-words (map (lambda (l) (grammar-leaf-word words l)) (grammar-leaves tree))))

;;; Plain words for RASP's names

(define *grammar-tags*
  ;; CLAWS tags, the longest prefix first
  '(("VBDZ" . "verb \"be\", past (was)") ("VBDR" . "verb \"be\", past (were)") ("VBZ" . "verb \"be\" (is)")
    ("VBR" . "verb \"be\" (are)") ("VBM" . "verb \"be\" (am)") ("VBN" . "verb \"be\", participle (been)")
    ("VBG" . "verb \"be\", -ing (being)") ("VB" . "verb \"be\"")
    ("VH" . "verb \"have\"") ("VD" . "verb \"do\"") ("VM" . "modal verb")
    ("VV0" . "verb, base form") ("VVZ" . "verb, -s form") ("VVD" . "verb, past") ("VVG" . "verb, -ing form")
    ("VVN" . "verb, past participle") ("VVI" . "verb, infinitive") ("VV" . "verb")
    ("NN1" . "noun, singular") ("NN2" . "noun, plural") ("NNL" . "noun of place") ("NNT" . "noun of time")
    ("NNU" . "noun of measure") ("NN" . "noun") ("NP1" . "proper noun") ("NP2" . "proper noun, plural") ("NP" . "proper noun")
    ("APPGE" . "possessive (my, your, its)") ("AT1" . "article (a, an)") ("AT" . "article")
    ("DD1" . "determiner, singular") ("DD2" . "determiner, plural") ("DD" . "determiner")
    ("JJR" . "adjective, comparative") ("JJT" . "adjective, superlative") ("JJ" . "adjective")
    ("RR" . "adverb") ("RG" . "adverb of degree") ("RP" . "particle") ("RL" . "adverb of place") ("RT" . "adverb of time")
    ("II" . "preposition") ("IO" . "preposition (of)") ("IF" . "preposition (for)") ("IW" . "preposition (with)")
    ("CCB" . "conjunction (but)") ("CC" . "conjunction") ("CS" . "subordinating conjunction")
    ("TO" . "to, before a verb") ("XX" . "not") ("EX" . "there (existential)")
    ("PPIS1" . "pronoun (I)") ("PPIO1" . "pronoun (me)") ("PPIS2" . "pronoun (we)") ("PPIO2" . "pronoun (us)")
    ("PPHS1" . "pronoun (he, she)") ("PPHO1" . "pronoun (him, her)") ("PPHS2" . "pronoun (they)")
    ("PPHO2" . "pronoun (them)") ("PPH1" . "pronoun (it)") ("PPY" . "pronoun (you)") ("PP" . "pronoun")
    ("MC" . "number") ("MD" . "ordinal number") ("&FW" . "foreign word") ("ZZ" . "letter")))

(define *grammar-lg-tags*
  ;; Link Grammar's subscripts (did.v-d: v-d), lower case: the whole
  ;; subscript, else the part before its dash
  '(("v-d" . "verb, past") ("v" . "verb") ("g" . "verb, -ing form") ("w" . "verb")
    ("q-d" . "verb of saying, past") ("q" . "verb of saying")
    ("n-u" . "noun, uncountable") ("n" . "noun") ("s" . "noun, singular") ("p" . "noun, plural")
    ("a-c" . "adjective, comparative") ("a-s" . "adjective, superlative") ("a" . "adjective") ("adj" . "adjective")
    ("e" . "adverb") ("ee" . "adverb") ("adv" . "adverb") ("r" . "preposition")
    ("ij" . "conjunction") ("j" . "conjunction") ("c" . "currency") ("u" . "unit")
    ("b" . "given name") ("f" . "given name") ("m" . "given name") ("l" . "name of a place")
    ("t" . "title") ("ti" . "time") ("ord" . "ordinal number") ("i" . "idiom") ("d" . "determiner")
    ("null" . "word left out") ("x" . "word")))

(define (grammar-tag-words tag)
  (if (and (> (string-length tag) 0) (char-lower-case? (string-ref tag 0)))
      (let ((whole (assoc tag *grammar-lg-tags*)))
        (cond (whole (cdr whole))
              ((assoc (car (grammar-split-string tag #\-)) *grammar-lg-tags*) => cdr)
              (else "word")))
  (let loop ((ts *grammar-tags*))
    (cond ((null? ts) (if (and (> (string-length tag) 0) (not (char-alphabetic? (string-ref tag 0)))) "punctuation" "word"))
          ((string-prefix? (car (car ts)) tag) (cdr (car ts)))
          (else (loop (cdr ts)))))))

(define (grammar-leaf-words tag word)
  "The part of speech of WORD, tagged TAG: Link Grammar's x is a word
without a subscript, or punctuation when it has no letter or digit."
  (if (and (string=? tag "x")
           (not (let loop ((i 0)) (and (< i (string-length word))
                                       (or (char-alphabetic? (string-ref word i)) (char-numeric? (string-ref word i))
                                           (loop (+ i 1)))))))
      "punctuation"
      (grammar-tag-words tag)))

(define *grammar-categories*
  '(("S" . "Clause") ("NP" . "Noun phrase") ("N1" . "Noun") ("V1" . "Verb phrase") ("VP" . "Verb phrase")
    ("PP" . "Prepositional phrase") ("P1" . "Prepositional phrase") ("AP" . "Adjective phrase") ("A1" . "Adjective phrase")
    ("AdvP" . "Adverb phrase") ("Taph" . "Parenthesis") ("Tph" . "Phrase") ("Tacl" . "Clause")
    ("End-punct3" . "Punctuation") ("End-punct" . "Punctuation") ("T" . "Phrase")
    ;; Link Grammar's (Penn's names)
    ("SBAR" . "Subordinate clause") ("SINV" . "Clause, inverted") ("SQ" . "Question") ("ADJP" . "Adjective phrase")
    ("ADVP" . "Adverb phrase") ("WHNP" . "Noun phrase (wh-)") ("WHPP" . "Prepositional phrase (wh-)")
    ("WHADVP" . "Adverb phrase (wh-)") ("QP" . "Quantity") ("PRT" . "Particle")))

(define *grammar-parts*
  ;; the daughters named in a rule (S/np_vp: noun phrase, verb phrase)
  '(("np" . "noun phrase") ("vp" . "verb phrase") ("v" . "verb") ("n" . "noun") ("n1" . "noun") ("det" . "determiner")
    ("s" . "clause") ("pp" . "prepositional phrase") ("p" . "preposition") ("a" . "adjective") ("ap" . "adjective phrase")
    ("adv" . "adverb") ("pro" . "pronoun") ("inf" . "to-infinitive") ("bse" . "base verb") ("to" . "to")
    ("name" . "name") ("num" . "number") ("plu" . "plural") ("cj" . "conjunction") ("poss" . "possessive")))

(define (grammar-split-string s ch)
  (let loop ((i 0) (start 0) (out '()))
    (cond ((= i (string-length s)) (reverse (cons (substring s start i) out)))
          ((char=? (string-ref s i) ch) (loop (+ i 1) (+ i 1) (cons (substring s start i) out)))
          (else (loop (+ i 1) start out)))))

(define (grammar-label-words label)
  "Plain words for a rule's name: S/np_vp, Clause (noun phrase + verb phrase)."
  (let* ((parts (grammar-split-string label #\/))
         (cat (car parts))
         (name (let ((c (assoc cat *grammar-categories*)))
                 (cond (c (cdr c))
                       ((string-prefix? "End-punct" cat) "Punctuation")
                       (else "Phrase"))))
         (rule (if (pair? (cdr parts)) (cadr parts) ""))
         (daughters (filter (lambda (x) x)
                            (map (lambda (d) (let ((p (assoc (string-downcase d) *grammar-parts*))) (and p (cdr p))))
                                 (grammar-split-string rule #\_)))))
    (if (>= (length daughters) 2)
        (string-append name " (" (string-join daughters " + ") ")")
        name)))

;;; Grammatical relations: "subject of help: tools"

(define *grammar-relations*
  '(("ncsubj" . "subject of") ("csubj" . "clause as subject of") ("xsubj" . "subject of")
    ("dobj" . "object of") ("obj2" . "second object of") ("iobj" . "indirect object of")
    ("xcomp" . "verb phrase after") ("ccomp" . "clause after") ("pcomp" . "clause after")
    ("ncmod" . "modifier of") ("xmod" . "modifier of") ("cmod" . "modifier of") ("pmod" . "modifier of")
    ("det" . "determiner of") ("aux" . "auxiliary of") ("conj" . "joined with") ("ta" . "aside in")
    ("arg_mod" . "agent of") ("passive" . "passive verb")))

(define (grammar-relation-line words gr)
  "One line of Who does what for the relation GR, or #f."
  (let* ((rel (and (pair? gr) (string? (car gr)) (car gr)))
         (ws (filter (lambda (x) (and (string? x) (grammar-leaf-parts x))) (if (pair? gr) (cdr gr) '())))
         (plain (and rel (assoc rel *grammar-relations*))))
    (cond ((not rel) #f)
          ((and plain (>= (length ws) 2))
           (string-append "- " (cdr plain) " \"" (grammar-leaf-word words (car ws)) "\": \""
                          (grammar-leaf-word words (cadr ws)) "\""))
          ((and plain (= (length ws) 1))
           (string-append "- " (cdr plain) ": \"" (grammar-leaf-word words (car ws)) "\""))
          (else
           (string-append "- " rel ": "
                          (string-join (map (lambda (w) (string-append "\"" (grammar-leaf-word words w) "\"")) ws) ", "))))))

;;; The Org text of the results

;;; A heading names a part of the tree, in plain words, with RASP's own
;;; name as its tag; the text under it quotes the words of the sentence it
;;; covers (29 November 2026: Eduardo, "reserve the headings to the tags
;;; of the syntax tree").

(define (grammar-heading level text tag)
  (string-append (make-string level #\*) " " text (if tag (string-append ":" tag ":") "") "\n"))

(define (grammar-category-words label)
  "The plain name of a rule's category: S/np_vp, Clause."
  (let* ((cat (car (grammar-split-string label #\/)))
         (c (assoc cat *grammar-categories*)))
    (cond (c (cdr c)) ((string-prefix? "End-punct" cat) "Punctuation") (else "Phrase"))))

;;; The Org text is made of pieces, (text . words): WORDS the places in
;;; the sentence of the words the lines of TEXT are about, 'all for the
;;; whole sentence, or '() (step 3, 29 November 2026: the words of the
;;; line under the cursor light up in the text above *grammar*).

(define (grammar-node-indices tree)
  (filter (lambda (n) n)
          (map (lambda (l) (let ((p (grammar-leaf-parts l))) (and p (car p)))) (grammar-leaves tree))))

(define (grammar-tree-lines words tree level)
  "Org pieces for TREE, from LEVEL down: each heading a part of the tree
(a rule: its category; a word: its part of speech) with RASP's name as a
tag, and under it the words it covers, as written."
  (cond ((grammar-leaf? tree)
         (let* ((p (grammar-leaf-parts tree)) (ix (if p (list (car p)) '())))
           (list (cons (if p
                           (grammar-heading level (string-append (grammar-leaf-words (cadr p) (grammar-leaf-word words tree)) " - ") (cadr p))
                           (grammar-heading level "word" #f))
                       ix)
                 (cons (string-append (grammar-leaf-word words tree) "\n") ix))))
        ;; a rule with a single part (N1/n over a noun): the part alone
        ((and (pair? tree) (pair? (cdr tree)) (null? (cddr tree)))
         (grammar-tree-lines words (cadr tree) level))
        ((pair? tree)
         (let ((ix (grammar-node-indices tree)))
           (cons (cons (grammar-heading level (string-append (grammar-category-words (car tree)) ": ") (car tree)) ix)
                 (cons (cons (string-append (grammar-node-text words tree) "\n") ix)
                       (apply append (map (lambda (c) (grammar-tree-lines words c (+ level 1))) (cdr tree)))))))
        (else '())))

(define (grammar-punctuation? x)
  (if (string? x)
      (let ((p (grammar-leaf-parts x))) (and p (let ((t (cadr p))) (and (> (string-length t) 0) (not (char-alphabetic? (string-ref t 0)))))))
      (and (pair? x) (string? (car x)) (string-prefix? "End-punct" (car x)))))

(define (grammar-noun-phrase s)
  "For a sentence RASP rejected, its one noun phrase when that is all it
is (titles, list items): the tree, under T/frag, holds a single phrase
-- NP, N1, Tph/np or Tph/n1 (a noun phrase without an article:
\"Introduction\", \"Objective reasoning\") -- and punctuation.  #f otherwise."
  (let ((tree (caddr s)))
    (and (= (cadr s) 0) (pair? tree) (equal? (car tree) "T/frag")
         (let ((parts (filter (lambda (c) (not (grammar-punctuation? c))) (cdr tree))))
           (and (= (length parts) 1) (pair? (car parts)) (string? (car (car parts)))
                (let ((label (car (car parts))))
                  (or (string-prefix? "NP/" label) (string-prefix? "N1/" label)
                      (string-prefix? "Tph/np" label) (string-prefix? "Tph/n1" label)))
                (car parts))))))

(define (grammar-diagnostic-values s key)
  (let* ((metadata (if (pair? (cddddr s)) (car (cddddr s)) '()))
         (entry (assoc key metadata)))
    (if entry (cdr entry) '())))

(define (grammar-inconclusive? s)
  (let ((status (grammar-diagnostic-values s "status")))
    (and (pair? status) (member (car status) '("timeout" "error")))))

(define (grammar-diagnostic-pieces s)
  "Diagnostic lines for dictionary lookup and partial parsing."
  (let ((unknown (grammar-diagnostic-values s "unknown"))
        (guessed (grammar-diagnostic-values s "guessed"))
        (omitted (grammar-diagnostic-values s "omitted"))
        (timed (grammar-diagnostic-values s "timed-out"))
        (added (grammar-diagnostic-values s "added-rule")))
    (append
     (map (lambda (title) (cons (string-append "- Accepted by a rule you added: " title "\n") 'all)) added)
     (if (equal? timed '("yes"))
         (list (cons "- Search reached its time limit.\n" 'all)) '())
     (if (pair? unknown)
         (list (cons (string-append "- Unknown words: " (string-join unknown ", ") "\n") 'all)) '())
     (if (pair? guessed)
         (list (cons (string-append "- Dictionary guesses: " (string-join guessed ", ") "\n") 'all)) '())
     (if (pair? omitted)
         (list (cons (string-append "- Best partial parse omitted: " (string-join omitted ", ")
                                   "\n") 'all)) '()))))

(define (grammar-connector-pieces s)
  "Raw links follow the explanation, so they cannot bury the verdict."
  (let ((links (grammar-diagnostic-values s "connectors")))
    (if (null? links) '()
        (cons (cons (grammar-heading 3 "Connector links (chosen reading)" #f) 'all)
              (map (lambda (link)
                     (cons (string-append (car link) ": "
                                          (grammar-node-text (car s) (cadr link)) " -- "
                                          (grammar-node-text (car s) (caddr link)) "\n")
                           (grammar-relation-indices link))) links)))))

(define (grammar-sentence-kind words parses . s)
  "rejected, noun phrase, or what the sentence's last mark says: question,
exclamation, statement (RASP's own top rule is the same for all)."
  (cond ((and (pair? s) (grammar-inconclusive? (car s))) "not checked")
        ((and (pair? s) (grammar-noun-phrase (car s))) "noun phrase")
        ((= parses 0) "rejected")
        ((and (pair? words) (equal? (list-ref words (- (length words) 1)) "?")) "question")
        ((and (pair? words) (equal? (list-ref words (- (length words) 1)) "!")) "exclamation")
        (else "statement")))

(define (grammar-relation-indices gr)
  (filter (lambda (n) n)
          (map (lambda (x) (and (string? x) (let ((p (grammar-leaf-parts x))) (and p (car p)))))
               (if (pair? gr) (cdr gr) '()))))

(define (grammar-sentence-pieces k s)
  "The Org pieces of sentence number K: S is (words parses tree grs)."
  (let* ((words (car s)) (parses (cadr s)) (tree (caddr s)) (grs (cadddr s))
         (children (if (pair? tree) (cdr tree) '())))
    (append
     (list (cons (grammar-heading 1 (string-append "Sentence " (number->string k) " - " (grammar-sentence-kind words parses s)) #f) 'all)
           (cons (string-append (grammar-join-words words) "\n") 'all))
     (grammar-diagnostic-pieces s)
     (if (grammar-noun-phrase s)
         (cons (cons "RASP reads it as one noun phrase, not a sentence: right for a title or a\nlist item.\n" 'all)
               (grammar-tree-lines words (grammar-noun-phrase s) 2))
         (cons
          (cons (cond ((grammar-inconclusive? s)
                       "- Checking stopped: time limit or parser failure.\n")
                      ((= parses 0)
                    (string-append (grammar-parser-name) " could not join these parts into one sentence; if it is\ncorrect, "
                                   (if (eq? *grammar-parser* 'linkgram)
                                       "C-x a offers rules that accept it, and "
                                       "")
                                   "C-x l records it.\n"))
                      (else (string-append (grammar-parser-name) " accepts it; its chosen reading below.\n")))
                'all)
          (if (= parses 0)
              (let loop ((cs children) (i 1) (out '()))
                (if (null? cs) (apply append (reverse out))
                    (let* ((c (car cs)) (ix (if (pair? c) (grammar-node-indices c) (grammar-node-indices (list "x" c)))))
                      (loop (cdr cs) (+ i 1)
                            (cons (append
                                   (list (cons (grammar-heading 2 (string-append "Part " (number->string i) ": ")
                                                                (if (pair? c) (car c) #f))
                                               ix)
                                         (cons (string-append (grammar-node-text words c) "\n") ix))
                                   (if (pair? c)
                                       (apply append (map (lambda (d) (grammar-tree-lines words d 3)) (cdr c)))
                                       (grammar-tree-lines words c 3)))
                                  out)))))
              (apply append (map (lambda (c) (grammar-tree-lines words c 2)) children)))))
     (let ((lines (filter (lambda (x) (car x))
                          (map (lambda (g) (cons (grammar-relation-line words g) (grammar-relation-indices g))) grs))))
       (if (null? lines) '()
           (cons (cons (grammar-heading 2 "Who does what" #f) 'all)
                 (map (lambda (l) (cons (string-append (car l) "\n") (cdr l))) lines))))
     (grammar-connector-pieces s))))

(define (grammar-sentence-org k s)
  "The Org text of sentence number K: S is (words parses tree grs)."
  (apply string-append (map car (grammar-sentence-pieces k s))))

(define *grammar-first-line*
  "q, C-c q or C-g: back to the text.  TAB or RET: fold.  C-SPC, M-w: select, copy.\n")

;;; ------------------------------------------------------------------
;;; Step 3: the results in the text (29 November 2026)
;;; ------------------------------------------------------------------
;;;
;;; RASP gives each sentence's words, not where they are, so the words
;;; are found again in the text that was checked, one after another
;;; (grammar-align).  With them, the sentences RASP rejected stay
;;; underlined (the face grammar) until they are changed, checked again
;;; or recorded with C-x l; and while the cursor moves in *grammar*, the
;;; words of the line under it light up (the face grammar-node) in the
;;; text, shown above *grammar*.  Nothing here runs until RASP has checked
;;; something: the highlight hook and the change hook cost one test each.

(define +grammar-face+ 36)          ; ID_COLOR_GRAMMAR (src/header.h)
(define +grammar-node-face+ 37)     ; ID_COLOR_GRAMMAR_NODE
(define *grammar-reach-word* 2000)  ; how far the next word is looked for

(define (grammar-alnum? b)
  (or (and (>= b 48) (<= b 57)) (and (>= b 65) (<= b 90)) (and (>= b 97) (<= b 122)) (>= b 128)))

(define (grammar-find-word text w from)
  "Where the bytes W next start in TEXT, from FROM, within reach: not in
the middle of a word, unless right at FROM (\"n't\" after \"do\"); or #f."
  (let* ((n (bytevector-length text)) (m (bytevector-length w))
         (last (min (- n m) (+ from *grammar-reach-word*))))
    (let loop ((i from))
      (cond ((or (> i last) (= m 0)) #f)
            ((and (let same ((k 0))
                    (or (= k m) (and (= (bytevector-u8-ref text (+ i k)) (bytevector-u8-ref w k)) (same (+ k 1)))))
                  (or (= i from) (= i 0)
                      (not (grammar-alnum? (bytevector-u8-ref text (- i 1))))
                      (not (grammar-alnum? (bytevector-u8-ref w 0)))))
             i)
            (else (loop (+ i 1)))))))

(define (grammar-align text base sentences)
  "For each sentence of SENTENCES (RASP's), a vector with, for each of
its words, (start . end) in the buffer, or #f where the word was not
found: TEXT is the checked text as it is in the buffer, from offset BASE."
  (let loop ((ss sentences) (at 0) (out '()))
    (if (null? ss) (reverse out)
        (let* ((words (car (car ss))) (v (make-vector (length words) #f)))
          (let words-loop ((ws words) (k 0) (at at))
            (if (null? ws)
                (loop (cdr ss) at (cons v out))
                (let* ((w (string->utf8 (car ws))) (i (grammar-find-word text w at)))
                  (if i
                      (begin (vector-set! v k (cons (+ base i) (+ base i (bytevector-length w))))
                             (words-loop (cdr ws) (+ k 1) (+ i (bytevector-length w))))
                      (words-loop (cdr ws) (+ k 1) at)))))))))

(define (grammar-span v)
  "(start . end) from the first word found in V to the last, or #f."
  (let ((found (filter (lambda (x) x) (vector->list v))))
    (and (pair? found) (cons (car (car found)) (cdr (list-ref found (- (length found) 1)))))))

(define (grammar-word-ranges v ix)
  "The ranges of the words IX (places in the sentence) of V, neighbours
joined into one: ((start . end) ...)."
  (let loop ((ix (sort < (filter (lambda (k) (and (< k (vector-length v)) (vector-ref v k))) ix))) (out '()))
    (if (null? ix) (reverse out)
        (let join ((k (car ix)) (rest (cdr ix)) (s (car (vector-ref v (car ix)))) (e (cdr (vector-ref v (car ix)))))
          (if (and (pair? rest) (= (car rest) (+ k 1)))
              (join (car rest) (cdr rest) s (cdr (vector-ref v (car rest))))
              (loop rest (cons (cons s e) out)))))))

;;; The sentences RASP rejected, by buffer: #(id name ranges), RANGES a
;;; list of #(start end bytes), BYTES the sentence as it was checked

(define *grammar-marks* '())
(define *grammar-spot* #f)          ; (buffer ranges) while *grammar* is shown

(define (grammar-marks-entry id)
  (find (lambda (e) (= (vector-ref e 0) id)) *grammar-marks*))

(define (grammar-overlay-update!)
  "The hooks are set while there is something to paint or to follow."
  (set! *grammar-marks* (filter (lambda (e) (pair? (vector-ref e 2))) *grammar-marks*))
  (set! *highlight-overlay* (and (or (pair? *grammar-marks*) *grammar-spot*) grammar-paint))
  (set! *after-change* (and (pair? *grammar-marks*) grammar-after-change)))

(define (grammar-set-marks! id name from to spans)
  "The marks of buffer ID between FROM and TO become SPANS ((start . end) ...)."
  (let* ((e (or (grammar-marks-entry id) (let ((e (vector id name '()))) (set! *grammar-marks* (cons e *grammar-marks*)) e)))
         (kept (filter (lambda (r) (or (<= (vector-ref r 1) from) (>= (vector-ref r 0) to))) (vector-ref e 2))))
    (vector-set! e 1 name)
    (vector-set! e 2 (append kept (map (lambda (sp) (vector (car sp) (cdr sp) (buffer-bytes (car sp) (cdr sp)))) spans)))
    (grammar-overlay-update!)))

(define (grammar-clear-marks! id)
  "Forget the marks of buffer ID, or all of them when ID is #f."
  (set! *grammar-marks* (if id (filter (lambda (e) (not (= (vector-ref e 0) id))) *grammar-marks*) '()))
  (grammar-overlay-update!))

(define (grammar-after-change id kind pos text)
  "A change to buffer ID (src/undo.c): a mark after it moves, one it
touches goes; a text replaced wholesale (114) or too large to report
(111) loses them all."
  (let ((e (grammar-marks-entry id)))
    (when e
      (cond
        ((or (= kind 114) (= kind 111)) (grammar-clear-marks! id))
        ((or (= kind 105) (= kind 100))
         (let ((len (bytevector-length text)))
           (vector-set! e 2
             (filter (lambda (r) r)
                     (map (lambda (r)
                            (let ((s (vector-ref r 0)) (en (vector-ref r 1)))
                              (cond ((= kind 105)
                                     (cond ((<= pos s) (vector (+ s len) (+ en len) (vector-ref r 2)))
                                           ((>= pos en) r)
                                           (else #f)))
                                    ((<= (+ pos len) s) (vector (- s len) (- en len) (vector-ref r 2)))
                                    ((>= pos en) r)
                                    (else #f))))
                          (vector-ref e 2))))
           (grammar-overlay-update!)))))))

(define (grammar-paint buffer start text colors)
  "The highlight hook's overlay: the marks of BUFFER and the words in the
spot, over TEXT (its bytes from START).  A mark whose bytes are no longer
there (a change undo did not report) goes."
  (let ((n (bytevector-length text)) (stale #f))
    (define (paint! s e face)
      (let loop ((i (max s start)))
        (when (< i (min e (+ start n)))
          (unless (= (bytevector-u8-ref text (- i start)) 10)
            (bytevector-u8-set! colors (- i start) face))
          (loop (+ i 1)))))
    (let marks ((es *grammar-marks*))
      (when (pair? es)
        (when (string=? (vector-ref (car es) 1) buffer)
          (let ranges ((rs (vector-ref (car es) 2)))
            (when (pair? rs)
              (let* ((r (car rs)) (s (vector-ref r 0)) (e (vector-ref r 1)) (b (vector-ref r 2)))
                (cond ((or (>= s (+ start n)) (<= e start)) #f)
                      ;; wholly in view: are its bytes still there?
                      ((and (>= s start) (<= e (+ start n)) (= (bytevector-length b) (- e s))
                            (not (let same ((k 0)) (or (= k (- e s)) (and (= (bytevector-u8-ref text (+ (- s start) k)) (bytevector-u8-ref b k))
                                                                         (same (+ k 1)))))))
                       (vector-set! r 1 s) (set! stale #t))
                      (else (paint! s e +grammar-face+))))
              (ranges (cdr rs)))))
        (marks (cdr es))))
    (when (and *grammar-spot* (string=? (car *grammar-spot*) buffer))
      (let spot ((rs (cadr *grammar-spot*)))
        (when (pair? rs) (paint! (car (car rs)) (cdr (car rs)) +grammar-node-face+) (spot (cdr rs)))))
    (when stale
      (for-each (lambda (e) (vector-set! e 2 (filter (lambda (r) (> (vector-ref r 1) (vector-ref r 0))) (vector-ref e 2))))
                *grammar-marks*)
      (grammar-overlay-update!))))

;;; Running RASP

(define (grammar-run-rasp text)
  "RASP's sentences for TEXT (a string), or a string saying what failed."
  (let ((r (guard (e (#t #f)) (run-program *rasp-parser* (list "-p" "-o gt") (utf8->string (grammar-unwrap (string->utf8 text))) 300 #f))))
    (cond ((not (pair? r)) "RASP could not be run")
          ((not (eqv? (caddr r) 0))
           (string-append "RASP failed: " (let ((err (cadr r))) (if (and (string? err) (> (string-length err) 0))
                                                                     (substring err 0 (min 120 (string-length err)))
                                                                     "no message"))))
          (else (let ((ss (grammar-parse-output (car r))))
                  (if (null? ss) "RASP gave no sentences" ss))))))

(define (grammar-sentence-lines text)
  "TEXT (a string) as Link Grammar reads it: its sentences (grammar-sentences),
one a line, the white space inside each a single space."
  (let ((bytes (grammar-unwrap (string->utf8 text))))
    (let-values (((sentences by-rasp) (grammar-sentences bytes)))
      (apply string-append
             (map (lambda (s)
                    (let ((str (utf8->string (bytevector-copy bytes (car s) (cdr s)))))
                      (string-append
                       (list->string (let loop ((cs (string->list str)) (out '()) (space #f))
                                       (cond ((null? cs) (reverse out))
                                             ((memv (car cs) '(#\space #\tab #\newline #\return))
                                              (loop (cdr cs) (if space out (cons #\space out)) #t))
                                             (else (loop (cdr cs) (cons (car cs) out) #f)))))
                       "\n")))
                  sentences)))))

(define (grammar-run-linkgram text)
  "Link Grammar's sentences for TEXT (a string), in RASP's form, or a
string saying what failed."
  (let ((r (guard (e (#t #f)) (run-program *linkgram-program* '() (grammar-sentence-lines text) 300 #f))))
    (cond ((not (pair? r)) "Link Grammar could not be run")
          ((not (eqv? (caddr r) 0))
           (string-append "Link Grammar failed: " (let ((err (cadr r))) (if (and (string? err) (> (string-length err) 0))
                                                                             (substring err 0 (min 120 (string-length err)))
                                                                             "no message"))))
          (else (let ((ss (grammar-parse-output (car r))))
                  (if (null? ss) "Link Grammar gave no sentences" ss))))))

(define (grammar-run text)
  (if (eq? *grammar-parser* 'linkgram) (grammar-run-linkgram text) (grammar-run-rasp text)))

(define (grammar-fold-deep! level)
  "Fold the headings of LEVEL in the current buffer: what is under them
shows with TAB."
  (let ((text (org-buffer-bytes)))
    (let loop ((ls 0))
      (when (< ls (bytevector-length text))
        (let* ((le (org-line-end text ls)) (l (org-heading-level text ls le)))
          (when (and l (= l level))
            (let ((range (org-fold-range text ls))) (when range (org-fold! range))))
          (loop (+ le 1)))))))

(define (grammar-lines sentences aligned)
  "The Org text of SENTENCES and, for each of its lines, the ranges in the
text of the words it is about (or '()): (text . lines), LINES a vector."
  (let loop ((ss sentences) (vs aligned) (k 1)
             (pieces (list (cons *grammar-first-line* '()))))
    (if (pair? ss)
        (let ((v (and (pair? vs) (car vs))))
          (loop (cdr ss) (if (pair? vs) (cdr vs) '()) (+ k 1)
                (append (reverse (map (lambda (p)
                                        (cons (car p)
                                              (cond ((not v) '())
                                                    ((eq? (cdr p) 'all) (let ((sp (grammar-span v))) (if sp (list sp) '())))
                                                    (else (grammar-word-ranges v (cdr p))))))
                                      (grammar-sentence-pieces k (car ss))))
                        pieces)))
        (let* ((pieces (reverse pieces))
               (lines (apply append
                             (map (lambda (p)
                                    (let count ((i 0) (n 0))
                                      (cond ((= i (string-length (car p))) (make-list n (cdr p)))
                                            ((char=? (string-ref (car p) i) #\newline) (count (+ i 1) (+ n 1)))
                                            (else (count (+ i 1) n)))))
                                  pieces))))
          (cons (apply string-append (map car pieces)) (list->vector lines))))))

(define (grammar-line-number)
  "The line of point in the current buffer, from 0."
  (let ((text (buffer-bytes 0 (point))))
    (let loop ((i 0) (n 0))
      (cond ((= i (bytevector-length text)) n)
            ((= (bytevector-u8-ref text i) 10) (loop (+ i 1) (+ n 1)))
            (else (loop (+ i 1) n))))))

(define (grammar-in-text-window windows thunk)
  "Run THUNK in the window of the text, just above *grammar* (the windows
come round in order: WINDOWS - 1 steps back to it, one forward again)."
  (do ((i 1 (+ i 1))) ((= i windows)) (fe-other-window))
  (thunk)
  (fe-other-window))

(define *grammar-buffer-commands*
  ;; the scripts' commands that *grammar* runs: they move, mark or copy
  '(forward-word-command backward-word-command forward-paragraph backward-paragraph
    copy-region-command mark-whole-buffer exchange-point-and-mark mark-paragraph))

(define (grammar-show-results sentences aligned summary)
  "The *grammar* buffer, read-only, until q, C-c q or C-g; SUMMARY on the
message line meanwhile.  It opens below the text, which keeps the upper
half of the window, and the words of the line under the cursor light up
there; when the window cannot be split, *grammar* takes it all."
  (let* ((origin (get-buffer-name)) (here (point))
         (made (grammar-lines sentences aligned))
         (org (car made)) (lines (cdr made))
         (before (fe-window-count))
         (split (begin (fe-split-window) (> (fe-window-count) before)))
         (windows (fe-window-count))
         (shown -1))
    (define (spot!)
      ;; the words of the line under the cursor, in the text above
      (let ((n (grammar-line-number)))
        (unless (= n shown)
          (set! shown n)
          (let ((ranges (if (< n (vector-length lines)) (vector-ref lines n) '())))
            (set! *grammar-spot* (and (pair? ranges) (list origin ranges)))
            (grammar-overlay-update!)
            ;; going there and back also makes the display paint that window again
            (when split
              (grammar-in-text-window windows (lambda () (when (pair? ranges) (goto-char (car (car ranges)))))))))))
    (dynamic-wind
     (lambda () #f)
     (lambda ()
       (when split (fe-other-window))
       (select-buffer *grammar-buffer*)
       (erase-buffer)
       (insert org)
       (fe-set-modified 0)
       (hashtable-set! *buffer-faces* *grammar-buffer* (org-goto-faces org))
       (grammar-fold-deep! 3)
       (goto-line 2)
       (message summary)
       (let loop ()
         (spot!)
         (update-display)
         (let* ((key (get-key))
                (name (if (string=? key "") (get-key-name) ""))
                (binding (if (string=? key "") (get-key-binding) "")))
           (cond
             ;; C-g unselects first, as in Emacs; then it goes back
             ((and (string=? name "C-g") (region-active-p)) (deactivate-mark) (message "Unselected") (loop))
             ((or (member key '("q" "Q")) (member name '("C-g" "C-c q"))) #f)
             ((string=? name "C-c")
              (let ((k2 (get-key))) (if (member k2 '("q" "Q")) #f (loop))))
             ((or (member key '("\t" "\r" "\n")) (member name '("TAB" "RET" "C-m" "C-i")))
              (let* ((text (org-buffer-bytes)) (ls (org-line-start text (point))))
                (when (org-heading-level text ls (org-line-end text ls)) (org-cycle)))
              (loop))
             ;; moving, marking, selecting and copying (29 November 2026);
             ;; nothing that edits
             ((memq (hashtable-ref *keymap* name #f) *grammar-buffer-commands*)
              (call-command (hashtable-ref *keymap* name #f))
              (loop))
             ((member binding '("next-line" "previous-line" "forward-character" "backward-character"
                                "forward-page" "backward-page" "beginning-of-buffer" "end-of-buffer"
                                "beginning-of-line" "end-of-line" "search-forward" "search-backward"
                                "forward-word" "backward-word" "set-mark" "copy-region"))
              (execute-builtin binding)
              (loop))
             ;; a click in the text above selects that window: back to *grammar*
             ((string=? binding "mouse")
              (fe-mouse-event)
              (let back ((k 0))
                (when (and (< k windows) (not (string=? (get-buffer-name) *grammar-buffer*)))
                  (fe-other-window) (back (+ k 1))))
              (loop))
             (else (message "*grammar* cannot be changed: q goes back to the text; M-w copies the region") (loop))))))
     (lambda ()
       (set! *grammar-spot* #f)
       (grammar-overlay-update!)
       (hashtable-delete! *buffer-faces* *grammar-buffer*)
       (if (and split (string=? (get-buffer-name) *grammar-buffer*) (> (fe-window-count) 1))
           (fe-delete-window)
           (select-buffer origin))
       (unless (string=? (get-buffer-name) origin) (select-buffer origin))
       (kill-buffer *grammar-buffer*)
       (goto-char here)))))

(define (grammar-check from to)
  "Check the text from FROM to TO with the parser (RASP or Link Grammar),
underline in it the sentences it rejected, and show the results."
  (let ((text (grammar-check-prose (buffer-bytes from to))) (name (grammar-parser-name)))
    (cond
      ((and (eq? *grammar-parser* 'linkgram) (not *linkgram-program*))
       (message "Link Grammar is not built: run make in linkgram"))
      ((and (eq? *grammar-parser* 'rasp) (not *rasp-parser*))
       (message "RASP's parser is not built: run make in " (or *rasp-folder* "sbcl-rasp")))
      ((= (string-length (trim text)) 0) (message "Nothing to check"))
      (else
       (message (string-append "Checking with " name "..."))
       (update-display)
       (let ((r (grammar-run text)))
         (if (string? r) (message r)
             (let* ((aligned (grammar-align (buffer-bytes from to) from r))
                    (phrases (length (filter grammar-noun-phrase r)))
                    (rejected (length (filter (lambda (s) (and (= (cadr s) 0)
                                                        (not (grammar-noun-phrase s))
                                                        (not (grammar-inconclusive? s)))) r)))
                    (inconclusive (length (filter grammar-inconclusive? r))))
               ;; the rejected sentences stay underlined in the text
               (grammar-set-marks! (fe-buffer-id) (get-buffer-name) from to
                                   (filter (lambda (x) x)
                                           (map (lambda (s v) (and (= (cadr s) 0) (not (grammar-inconclusive? s)) (not (grammar-noun-phrase s)) (grammar-span v)))
                                                r aligned)))
               (grammar-show-results
                r aligned
                (string-append (plural (length r) "sentence") ": "
                               (cond ((> inconclusive 0) (string-append (number->string inconclusive) " not checked; " (number->string rejected) " rejected"))
                                     ((and (= rejected 0) (= phrases 0)) (string-append name " accepts them all"))
                                     ((= rejected 0) (string-append name " accepts them all (" (plural phrases "noun phrase") ")"))
                                     (else (string-append (number->string rejected) " outside " name "'s grammar, underlined"
                                                          (if (> phrases 0) (string-append ", " (plural phrases "noun phrase")) ""))))
                               "; q: back"))
               (clear-message-line))))))))

(defcommand (grammar-check-region)
  "C-x r: check the sentences (and titles) of the region with RASP."
  (cond ((not *grammar-on*) (grammar-off-message "C-x r"))
        ((or (not (mark)) (= (mark) (point))) (message "C-x r: mark a region first (C-x m marks a sentence)"))
        (else (grammar-check (min (mark) (point)) (max (mark) (point))))))

(define (grammar-after-colon end)
  "The sentence that a colon at END announces: the next prose, past
blank lines, a list marker or a dash, within a few hundred bytes; its
end, or #f."
  (let* ((size (buffer-size)) (to (min size (+ end 400))) (text (buffer-bytes end to)))
    (let skip ((k 0))
      (cond ((>= k (bytevector-length text)) #f)
            ((memv (bytevector-u8-ref text k) '(32 9 10 13)) (skip (+ k 1)))
            (else (let ((s (grammar-sentence-at (+ end k)))) (and s (cadr s))))))))

(defcommand (grammar-check-sentence)
  "C-x g: check the sentence (or the title) under the cursor; a sentence
that ends in a colon with what it announces."
  (if (not *grammar-on*) (grammar-off-message "C-x g")
      (let ((s (grammar-sentence-or-title-at (point))))
        (if (not s) (message "C-x g: no sentence here (a blank line, a table or code)")
            (let* ((colon (and (> (cadr s) (car s)) (equal? (buffer-substring (- (cadr s) 1) (cadr s)) ":")))
                   (end (or (and colon (grammar-after-colon (cadr s))) (cadr s))))
              (goto-char (car s)) (set-mark end)
              (grammar-check (car s) end))))))

;;; ------------------------------------------------------------------
;;; C-x a: add link (29 December 2026)
;;; ------------------------------------------------------------------
;;;
;;; linkgram-rasp --suggest writes the rules that would make a rejected
;;; sentence acceptable (linkgram, src/added-rules.lisp):
;;;
;;;   (|link-rules| |rejected|)      or |accepted|, or |added|: accepted by
;;;                                  rules the user added, which follow
;;;   (|link-rule| TITLE (EXAMPLE ...) (WRONG ...) RULE)
;;;
;;; The page *add-link* numbers them.  Only a number typed there adds a
;;; rule (or takes one away): linkgram-rasp --add-rule, --remove-rule,
;;; with RULE on its input.  Link Grammar reads the rules when it starts,
;;; so the next check has them, with no make.

(define *add-link-buffer* "*add-link*")

(define (grammar-data str)
  "The data of STR, as grammar-read gives them."
  (let loop ((ts (grammar-tokens str)) (out '()))
    (if (null? ts) (reverse out)
        (let ((r (grammar-read ts))) (loop (cdr r) (cons (car r) out))))))

(define (add-link-run option input)
  "What linkgram-rasp OPTION answers for INPUT, as data, or a string
saying what failed."
  (let ((r (guard (e (#t #f)) (run-program *linkgram-program* (list option) (string-append input "\n") 60 #f))))
    (cond ((not (pair? r)) "Link Grammar could not be run")
          ((not (eqv? (caddr r) 0))
           (let ((err (cadr r)))
             (string-append "Link Grammar failed: "
                            (if (and (string? err) (> (string-length err) 0)) (add-link-last-line err) "no message"))))
          (else (grammar-data (car r))))))

(define (add-link-last-line text)
  "The last line of TEXT that is not empty, not too long for the message
line: Link Grammar's own warnings come before the reason."
  (let* ((lines (filter (lambda (l) (> (string-length (trim l)) 0)) (grammar-split-string text #\newline)))
         (line (if (null? lines) "" (list-ref lines (- (length lines) 1)))))
    (substring line 0 (min 160 (string-length line)))))

(define (add-link-offer? d)
  (and (pair? d) (equal? (car d) "link-rule") (= (length d) 5)
       (string? (cadr d)) (string? (list-ref d 4))))

(define (add-link-wrap text margin)
  "TEXT on lines of some 76 columns, each after the first moved MARGIN
columns to the right."
  (let loop ((words (grammar-split-string text #\space)) (column margin) (out ""))
    (if (null? words) out
        (let* ((w (car words)) (n (string-length w)))
          (cond ((string=? out "") (loop (cdr words) (+ margin n) w))
                ((> (+ column 1 n) 76)
                 (loop (cdr words) (+ margin n) (string-append out "\n" (make-string margin #\space) w)))
                (else (loop (cdr words) (+ column 1 n) (string-append out " " w))))))))

(define (add-link-page text offers added)
  "The page for the sentence TEXT, and the line each offer starts at."
  (let loop ((os offers) (k 1) (starts '())
             (page (string-append
                    (if added "Rules you added that make this sentence acceptable:\n\n"
                        "Rules that would make this sentence acceptable:\n\n")
                    "  " (add-link-wrap text 2) "\n\n"
                    (if added "Type the number of a rule to take it away; q: leave them.\n"
                        "Type the number of the rule to add; q: add none.\n"))))
    (if (null? os) (cons page (reverse starts))
        (let* ((o (car os))
               (lines (lambda (label sentences)
                        (apply string-append
                               (map (lambda (s) (string-append "     " label " " (add-link-wrap s 7) "\n")) sentences))))
               (piece (string-append "\n" (number->string k) "  " (add-link-wrap (cadr o) 5) "\n"
                                     (lines "it would also accept:" (caddr o))
                                     (lines "WRONG, but it would accept:" (cadddr o)))))
          (loop (cdr os) (+ k 1)
                (cons (+ 1 (length (grammar-split-string page #\newline))) starts)
                (string-append page piece))))))

(define (add-link-choose text offers added)
  "Show OFFERS and wait: the one chosen, by its number or by RET on it, or
#f.  The text's buffer and cursor are as before afterwards."
  (let* ((origin (get-buffer-name)) (here (point))
         (made (add-link-page text offers added)) (starts (cdr made))
         (n (length offers)) (chosen #f))
    (dynamic-wind
     (lambda () #f)
     (lambda ()
       (select-buffer *add-link-buffer*)
       (set-buffer-read-only! #f)
       (erase-buffer)
       (insert (car made))
       (goto-char 0)
       (fe-set-modified 0)
       (set-buffer-read-only! #t)
       (goto-line (car starts))
       (clear-message-line)
       (let loop ()
         (update-display)
         (let* ((key (get-key))
                (name (if (string=? key "") (get-key-name) ""))
                (binding (if (string=? key "") (get-key-binding) ""))
                (number (and (= (string-length key) 1) (string->number key))))
           (cond ((and number (>= number 1) (<= number n)) (set! chosen (list-ref offers (- number 1))))
                 ((or (member key '("q" "Q")) (member name '("C-g" "C-c q"))) #f)
                 ((string=? name "C-c")
                  (let ((next (get-key))) (unless (member next '("q" "Q")) (loop))))
                 ((or (member key '("\r" "\n")) (member name '("RET" "C-m")))
                  ;; the offer whose lines the cursor is on
                  (let ((line (+ 1 (grammar-line-number))))
                    (let find-offer ((os offers) (ls starts) (at #f))
                      (if (and (pair? os) (>= line (car ls)))
                          (find-offer (cdr os) (cdr ls) (car os))
                          (if at (set! chosen at)
                              (begin (message "Move to a rule, or type its number") (loop)))))))
                 ((string=? binding "mouse")
                  (fe-mouse-event)
                  (let back ((k 0))
                    (when (and (< k (fe-window-count)) (not (string=? (get-buffer-name) *add-link-buffer*)))
                      (fe-other-window) (back (+ k 1))))
                  (loop))
                 ((member binding '("next-line" "previous-line" "forward-character" "backward-character"
                                    "forward-page" "backward-page" "beginning-of-buffer" "end-of-buffer"
                                    "beginning-of-line" "end-of-line"))
                  (execute-builtin binding) (loop))
                 (else (message "Type a number from 1 to " (number->string n) ", or q") (loop))))))
     (lambda ()
       (select-buffer origin)
       (kill-buffer *add-link-buffer*)
       (goto-char here)
       (clear-message-line)))
    chosen))

(define (add-link-change! offer added from to)
  "Add the rule of OFFER, or take it away when it is one of those ADDED."
  (let ((r (add-link-run (if added "--remove-rule" "--add-rule") (list-ref offer 4))))
    (cond ((string? r) (message r))
          ((not (find (lambda (d) (and (pair? d) (member (car d) '("rule-added" "rule-removed")))) r))
           (message "Link Grammar did not say that the rule was changed"))
          (added (message "Rule taken away: " (cadr offer)))
          (else
           ;; accepted from now on: no longer underlined
           (grammar-set-marks! (fe-buffer-id) (get-buffer-name) from to '())
           (message "Rule added: " (cadr offer) ". C-x a here again takes it away")))))

(defcommand (grammar-add-link)
  "C-x a: add link.  The rules that would make Link Grammar accept the
sentence under the cursor; the number typed adds that one, q none.  On a
sentence that such a rule already accepts, it takes the rule away."
  (cond
    ((not *grammar-on*) (grammar-off-message "C-x a"))
    ((not (eq? *grammar-parser* 'linkgram))
     (message "C-x a adds rules to Link Grammar: M-x toggle-linkgrammar first"))
    ((not *linkgram-program*) (message "Link Grammar is not built: run make in linkgram"))
    (else
     (let ((s (grammar-sentence-or-title-at (point))))
       (if (not s) (message "C-x a: no sentence here (a blank line, a table or code)")
           (let* ((from (car s)) (to (cadr s))
                  (text (trim (grammar-sentence-lines (grammar-check-prose (buffer-bytes from to))))))
             (message "Looking for rules that accept this sentence...")
             (update-display)
             (let* ((r (add-link-run "--suggest" text))
                    (head (and (pair? r) (find (lambda (d) (and (pair? d) (equal? (car d) "link-rules") (pair? (cdr d)))) r)))
                    (status (and head (cadr head)))
                    (offers (if (pair? r) (filter add-link-offer? r) '()))
                    (added (equal? status "added")))
               (cond ((string? r) (message r))
                     ;; an older linkgram checks the sentence and offers nothing
                     ((not status) (message "C-x a needs linkgram L-2.17j or later: run make in linkgram"))
                     ((equal? status "accepted") (message "Link Grammar already accepts this sentence"))
                     ((null? offers) (message "No rule found; C-x l records the sentence"))
                     (else
                      (let ((offer (add-link-choose text (if (> (length offers) 9) (list-head offers 9) offers) added)))
                        (if offer (add-link-change! offer added from to)
                            (message (if added "No rule taken away" "No rule added")))))))))))))

(global-set-key "C-x a" 'grammar-add-link)
(global-set-key "C-x m" 'grammar-mark-sentence)
(global-set-key "C-x r" 'grammar-check-region)
(global-set-key "C-x g" 'grammar-check-sentence)
(global-set-key "C-x l" 'grammar-record-correct)
