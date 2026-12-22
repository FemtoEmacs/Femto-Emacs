;;;; tutor.scm -- programmed lessons: .tutor files, learning machines.
;;;;
;;;; A lesson is an Org file named NAME.tutor, read-only by its first line
;;;; (file-variables.scm).  Each frame (a "* " heading) teaches one thing,
;;;; may ask for an exercise, and asks a question.  The lines that start
;;;; with #+ below say what the machine checks; the student never sees them:
;;;;
;;;;     # -*- buffer-read-only: t -*-
;;;;     #+TITLE: Normal mode
;;;;     What a student reads first: press C-c C-c ...
;;;;     * Frame 1: ...
;;;;     Question: which key moves up?
;;;;     Your answer:
;;;;     #+expect:     a line the exercise must leave (several: in order)
;;;;     #+expect-not:     a line the exercise must remove
;;;;     #+answer: k          an answer, exactly (several: any of them)
;;;;     #+answer-word: up    an answer, whatever its case
;;;;     #+explain: k, as ... shown once the answer is right
;;;;
;;;; C-c C-c in the lesson makes a fresh practice file, ~/NAME-practice-N.org,
;;;; the frames without the #+ lines.  There C-c C-c checks the frame at the
;;;; cursor: first its exercise, then it asks the question at the bottom of
;;;; the screen.  A right answer shows the explanation under "Your answer:"
;;;; and marks the frame DONE; a wrong one, "Not yet"; ? shows the answer.
;;;; C-c C-n goes to the next frame.  The student saves the practice file
;;;; when they like.  The teacher edits the lesson after C-x C-q.  The
;;;; lesson is data: it is read, never evaluated.

(define (tutor-lesson-p)
  (let ((file (buffer-filename))) (and file (ends-with-p ".tutor" file))))

(define (tutor-practice-source)
  "The lesson the current buffer is a practice file of, or #f."
  (and (buffer-filename) (file-variable "tutor")))

;;; ------------------------------------------------------------------
;;; Reading a lesson
;;; ------------------------------------------------------------------

(define (tutor-heading-p line) (starts-with-p "* " line))

(define (tutor-frame-name heading)
  "A frame's name: its heading without the star and a DONE mark."
  (let ((name (trim (substring heading 2 (string-length heading)))))
    (if (starts-with-p "DONE " name) (trim (substring name 5 (string-length name))) name)))

(define *tutor-directives* '("expect" "expect-not" "answer" "answer-word" "explain"))

(define (tutor-directive line)
  "(name . text) for a line #+NAME: TEXT of the machine, or #f."
  (let loop ((names *tutor-directives*))
    (cond ((null? names) #f)
          ((starts-with-p (concat "#+" (car names) ": ") line)
           (cons (car names) (substring line (+ (string-length (car names)) 4) (string-length line))))
          ((string=? line (concat "#+" (car names) ":")) (cons (car names) ""))
          (else (loop (cdr names))))))

(define (tutor-title lines)
  (let loop ((lines lines))
    (cond ((null? lines) "A lesson")
          ((starts-with-p "#+TITLE: " (car lines))
           (trim (substring (car lines) 9 (string-length (car lines)))))
          (else (loop (cdr lines))))))

(define (tutor-frames lines)
  "The lines from the first heading on, without the machine's #+ lines:
what the practice file gets."
  (let skip ((lines lines))
    (cond ((null? lines) '())
          ((tutor-heading-p (car lines))
           (filter (lambda (line) (not (tutor-directive line))) lines))
          (else (skip (cdr lines))))))

;;; A frame, as the machine sees it
(define (make-tutor-frame name) (vector name '() '() '()))   ; checks answers explains
(define (tutor-frame-checks f) (reverse (vector-ref f 1)))
(define (tutor-frame-answers f) (reverse (vector-ref f 2)))
(define (tutor-frame-explains f) (reverse (vector-ref f 3)))

(define (tutor-read-frames lines)
  "The frames of the lesson LINES, as ((name . frame) ...).  A check is
(present line ...), lines that must follow one another, or (absent line);
an answer, (exact . text) or (word . text)."
  (let loop ((lines lines) (frame #f) (group '()) (result '()))
    (define (flush-group!)
      (when (and frame (pair? group))
        (vector-set! frame 1 (cons (cons 'present (reverse group)) (vector-ref frame 1)))))
    (if (null? lines)
        (begin (flush-group!) (reverse (if frame (cons (cons (vector-ref frame 0) frame) result) result)))
        (let* ((line (car lines)) (d (tutor-directive line)))
          (cond ((tutor-heading-p line)
                 (flush-group!)
                 (let ((new (make-tutor-frame (tutor-frame-name line))))
                   (loop (cdr lines) new '()
                         (if frame (cons (cons (vector-ref frame 0) frame) result) result))))
                ((not frame) (loop (cdr lines) frame group result))
                ((and d (string=? (car d) "expect")) (loop (cdr lines) frame (cons (cdr d) group) result))
                (else
                 (flush-group!)
                 (when d
                   (let ((name (car d)) (text (cdr d)))
                     (cond ((string=? name "expect-not")
                            (vector-set! frame 1 (cons (list 'absent text) (vector-ref frame 1))))
                           ((string=? name "answer")
                            (vector-set! frame 2 (cons (cons 'exact (trim text)) (vector-ref frame 2))))
                           ((string=? name "answer-word")
                            (vector-set! frame 2 (cons (cons 'word (trim text)) (vector-ref frame 2))))
                           ((string=? name "explain")
                            (vector-set! frame 3 (cons text (vector-ref frame 3)))))))
                 (loop (cdr lines) frame '() result)))))))

;;; ------------------------------------------------------------------
;;; C-c C-c in the lesson: a fresh practice file
;;; ------------------------------------------------------------------

(define (tutor-base-name file)
  (let* ((slash (string-search-back "/" file))
         (name (if slash (substring file (+ slash 1) (string-length file)) file)))
    (substring name 0 (- (string-length name) (string-length ".tutor")))))

(define (tutor-practice-path base)
  "~/BASE-practice-N.org, the first N with no such file."
  (let loop ((n 1))
    (let ((path (concat (home-directory) "/" base "-practice-" n ".org")))
      (if (path.exists? path) (loop (+ n 1)) path))))

(define (tutor-make-practice)
  "Make a fresh practice file from the lesson in this buffer, and open it."
  (let* ((source (absolute-path (buffer-filename)))
         (lines (split-lines (buffer-substring 0 (buffer-size))))
         (frames (tutor-frames lines))
         (path (tutor-practice-path (tutor-base-name source))))
    (if (null? frames)
        (message "This lesson has no frames: no line starts with \"* \"")
        (begin
          (find-file path)
          (insert (concat "# -*- tutor: " source " -*-\n"
                          "#+TITLE: " (tutor-title lines) "\n\n"
                          "Your practice file.  In each frame: read, do what it asks,\n"
                          "then press C-c C-c.  Chezweb checks your work and asks the\n"
                          "question; type your answer and press Return.  C-c C-n goes\n"
                          "to the next frame, C-c C-p to the one before.  Save with\n"
                          "C-x C-s (or :w) whenever you like and come back later.\n\n"
                          (string-join frames "\n")))
          (save-buffer (get-buffer-name))
          (goto-char 0)
          (search-forward "\n* ")
          (goto-char (line-start (point)))
          (message "Your practice file: " path "; C-c C-c in a frame checks it")))))

;;; ------------------------------------------------------------------
;;; C-c C-c in the practice file: check the frame at the cursor
;;; ------------------------------------------------------------------

(define (tutor-line-at p) (buffer-substring (line-start p) (line-end p)))

(define (tutor-frame-start)
  "Where the heading of the frame at the cursor starts, or #f."
  (let loop ((p (line-start (point))))
    (cond ((tutor-heading-p (tutor-line-at p)) p)
          ((= p 0) #f)
          (else (loop (line-start (- p 1)))))))

(define (tutor-frame-end start)
  "Where the next heading after START starts, or the end of the buffer."
  (let loop ((p (line-end start)))
    (cond ((>= p (buffer-size)) (buffer-size))
          ((tutor-heading-p (tutor-line-at (+ p 1))) (+ p 1))
          (else (loop (line-end (+ p 1)))))))

(define (tutor-find-line start end prefix)
  "Where the first line between START and END that starts with PREFIX
starts, or #f."
  (let loop ((p start))
    (cond ((>= p end) #f)
          ((starts-with-p prefix (tutor-line-at p)) p)
          (else (loop (+ (line-end p) 1))))))

(define (tutor-follow? group lines)
  "Do the lines of GROUP appear one after the other in LINES?"
  (let loop ((lines lines))
    (cond ((null? lines) #f)
          ((let match ((g group) (l lines))
             (cond ((null? g) #t)
                   ((null? l) #f)
                   ((string=? (car g) (car l)) (match (cdr g) (cdr l)))
                   (else #f)))
           #t)
          (else (loop (cdr lines))))))

(define (tutor-failed-check checks lines)
  "The first of CHECKS that LINES do not meet, or #f."
  (let loop ((checks checks))
    (cond ((null? checks) #f)
          ((eq? (caar checks) 'present)
           (if (tutor-follow? (cdar checks) lines) (loop (cdr checks)) (car checks)))
          ((member (cadar checks) lines) (car checks))
          (else (loop (cdr checks))))))

(define (tutor-squeeze s)
  "S without spaces at its ends, its inner runs of spaces made one."
  (string-join (filter (lambda (w) (not (string=? w ""))) (string-split (trim s) #\space)) " "))

(define (tutor-right-answer? given answers)
  (let* ((given (tutor-squeeze given))
         (word (if (ends-with-p "." given) (substring given 0 (- (string-length given) 1)) given)))
    (let loop ((answers answers))
      (cond ((null? answers) #f)
            ((eq? (caar answers) 'exact)
             (or (string=? given (tutor-squeeze (cdar answers))) (loop (cdr answers))))
            ((string-ci=? word (tutor-squeeze (cdar answers))) #t)
            (else (loop (cdr answers)))))))

(define *tutor-answer-prefix* "Your answer:")
(define *tutor-shown-prefix* "=> ")

(define (tutor-mark-done start)
  (unless (starts-with-p "* DONE " (tutor-line-at start))
    (let ((p (point)))
      (goto-char (+ start 2))
      (insert "DONE ")
      (goto-char (if (> p start) (+ p 5) p)))))

(define (tutor-set-answer line-start text)
  "The answer line at LINE-START becomes \"Your answer: TEXT\"."
  (goto-char line-start)
  (fe-delete-region line-start (line-end line-start))
  (insert (if (string=? text "") *tutor-answer-prefix* (concat *tutor-answer-prefix* " " text))))

(define (tutor-show lines answer-line)
  "LINES, each after \"=> \", under the answer line, unless shown already."
  (let ((after (line-end answer-line)))
    (unless (and (< after (buffer-size))
                 (starts-with-p *tutor-shown-prefix* (tutor-line-at (+ after 1))))
      (goto-char after)
      (insert (apply concat (map (lambda (l) (concat "\n" *tutor-shown-prefix* l)) lines))))))

(define (tutor-short-name name)
  "How messages name a frame: \"frame 7\" for \"Frame 7: Deleting ...\"."
  (let* ((colon (string-search ":" name))
         (short (if colon (substring name 0 colon) name)))
    (if (starts-with-p "Frame " short)
        (concat "frame " (substring short 6 (string-length short)))
        short)))

(define (tutor-answer-below line end)
  "An answer typed on the line under the answer line at LINE, as
(start . text): a line that is not empty, not a heading, not shown text."
  (let ((next (+ (line-end line) 1)))
    (and (< next end)
         (let ((text (tutor-line-at next)))
           (and (not (string=? (trim text) ""))
                (not (tutor-heading-p text))
                (not (starts-with-p *tutor-shown-prefix* text))
                (cons next (trim text)))))))

(define (tutor-ask full-name frame start end)
  "The frame's exercise is right: ask its question, and judge the answer."
  (let ((name (tutor-short-name full-name))
        (answers (tutor-frame-answers frame))
        (explains (tutor-frame-explains frame))
        (line (tutor-find-line start end *tutor-answer-prefix*)))
    (cond
     ((null? answers)
      (tutor-mark-done start)
      (message "Right! " name " is done; C-c C-n goes to the next frame"))
     ((not line)
      (message name ": no line \"" *tutor-answer-prefix* "\" to answer on"))
     (else
      (let* ((written (tutor-squeeze (substring (tutor-line-at line) (string-length *tutor-answer-prefix*)
                                                (string-length (tutor-line-at line)))))
             (below (and (string=? written "") (tutor-answer-below line end)))
             (given (cond ((not (string=? written "")) written)
                          ;; typed under "Your answer:": it moves up onto it
                          (below (fe-delete-region (- (car below) 1) (line-end (car below)))
                                 (tutor-squeeze (cdr below)))
                          (else (tutor-squeeze
                                 (prompt (concat "Your answer to " name "'s question (? shows it): ") ""))))))
        (cond
         ((string=? given "") (message "No answer: C-c C-c asks again"))
         ((string=? given "?")
          (tutor-set-answer line "")
          (tutor-show (cons (concat "The answer: " (cdar answers) ".") explains) line)
          (goto-char line)
          (message "There it is.  C-c C-c and type it to finish " name))
         ((tutor-right-answer? given answers)
          (tutor-set-answer line given)
          (tutor-show (if (null? explains) (list "Right.") explains) line)
          (tutor-mark-done start)
          (goto-char line)
          (message "Right! " name " is done; C-c C-n goes to the next frame"))
         (else
          (tutor-set-answer line "")
          (goto-char line)
          (message "Not yet: \"" given "\" is not it.  C-c C-c to answer again; ? shows the answer"))))))))

(define (tutor-check-here)
  "Check the frame at the cursor against its lesson."
  (let* ((source (tutor-practice-source))
         (text (and source (file-contents source)))
         (start (tutor-frame-start)))
    (cond ((not text) (message "The lesson " source " cannot be read: nothing to check against"))
          ((not start) (message "Put the cursor in a frame (under a line that starts with \"* \")"))
          ((starts-with-p "* DONE " (tutor-line-at start))
           (message "This frame is done; C-c C-n goes to the next one"))
          (else
           (let* ((name (tutor-frame-name (tutor-line-at start)))
                  (entry (assoc name (tutor-read-frames (split-lines text))))
                  (end (tutor-frame-end start))
                  (lines (split-lines (buffer-substring start end))))
             (cond ((not entry)
                    (message "\"" name "\" is not a frame of the lesson " source))
                   ((tutor-failed-check (tutor-frame-checks (cdr entry)) lines)
                    => (lambda (check)
                         (message "Not yet: the exercise of " (tutor-short-name name)
                                  (if (eq? (car check) 'present)
                                      (concat " should leave the line \"" (trim (cadr check)) "\"")
                                      (concat " should remove the line \"" (trim (cadr check)) "\"")))))
                   (else (tutor-ask name (cdr entry) start end))))))))

(defcommand (tutor-start)
  "In a .tutor lesson: make a fresh practice file (also C-c C-c)."
  (if (tutor-lesson-p) (tutor-make-practice) (message "Not a lesson: open a .tutor file")))

(defcommand (tutor-check)
  "In a practice file: check the frame at the cursor (also C-c C-c)."
  (if (tutor-practice-source) (tutor-check-here) (message "Not a practice file of a lesson")))

;;; C-c C-c: Org's key (.tutor files are Org files too)
(org-c-c-c! "tutor"
            (lambda () (or (tutor-lesson-p) (and (tutor-practice-source) #t)))
            (lambda () (if (tutor-lesson-p) (tutor-make-practice) (tutor-check-here))))

(define (tutor-opened)
  (when (tutor-lesson-p)
    (message "A lesson: C-c C-c makes your practice file (C-x C-q edits the lesson)")))
(add-hook! '*file-variables-hook* 'tutor-opened)
