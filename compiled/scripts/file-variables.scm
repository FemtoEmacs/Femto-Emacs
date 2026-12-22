;;;; file-variables.scm -- the -*- line of a file, as Emacs reads it.
;;;;
;;;; The first line of a file (the second, after a #! line) may hold
;;;; settings between two -*- marks:
;;;;
;;;;     ;; -*- buffer-read-only: t; mode: tutor -*-
;;;;
;;;; Chezweb reads them when the file is opened (the "visit" event of
;;;; command.c, and at startup for the file on the command line).  Only
;;;; known names are used, and nothing in the line is ever evaluated:
;;;; opening a file never runs code from it.
;;;;
;;;;     buffer-read-only: t   the buffer opens in READ mode (C-x C-q's):
;;;;                           keys move, nothing edits; C-x C-q edits
;;;;     tutor: PATH           a practice file made from the lesson PATH
;;;;                           (tutor.scm)

(define (file-variables-text)
  "The line that may hold the -*- settings: the first, or the second after
a #! line."
  (let* ((size (buffer-size))
         (first-end (line-end 0))
         (first (buffer-substring 0 (min first-end size))))
    (if (and (starts-with-p "#!" first) (< first-end size))
        (buffer-substring (+ first-end 1) (min (line-end (+ first-end 1)) size))
        first)))

(define (file-variables-parse line)
  "The settings between -*- and -*- in LINE, as ((name . value) ...); a
lone word is the mode, as in Emacs: -*- org -*-."
  (let* ((open (string-search "-*-" line))
         (close (and open (string-search "-*-" line (+ open 3)))))
    (if (not close)
        '()
        (filter-map
         (lambda (part)
           (let ((part (trim part)))
             (cond ((string=? part "") #f)
                   ((string-search ":" part)
                    => (lambda (colon)
                         (cons (trim (substring part 0 colon))
                               (trim (substring part (+ colon 1) (string-length part))))))
                   (else (cons "mode" part)))))
         (string-split (substring line (+ open 3) close) #\;)))))

(define (file-variable name)
  "The value of the setting NAME in the current buffer's -*- line, or #f."
  (let ((entry (assoc name (file-variables-parse (file-variables-text)))))
    (and entry (cdr entry))))

(define *file-variables-hook* '())   ; called after the settings of a file opened

(define (apply-file-variables)
  "Use the -*- settings of the file just opened."
  (when (buffer-filename)
    (let ((read-only (file-variable "buffer-read-only")))
      (when (and read-only (not (member read-only '("nil" "0" ""))) (not (vim-active?)))
        (enter-normal-mode 'read)))
    (run-hook '*file-variables-hook*)))

(add-hook! '*startup-hook* 'apply-file-variables)
