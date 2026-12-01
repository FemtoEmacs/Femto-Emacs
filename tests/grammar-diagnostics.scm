(define (string-contains? text part)
  (let ((n (string-length text)) (m (string-length part)))
    (let loop ((i 0))
      (and (<= (+ i m) n)
           (or (string=? (substring text i (+ i m)) part) (loop (+ i 1)))))))
;;; L-2.6 reader/display regressions, compiled with the real editor scripts.
(define *diag-fixture*
  "(|The| |cats| |ran| |.|) 2 ; ()\ntree-rasp: 1\n(|S| (|NP| |The:0_x| |cats:1_n|) (|VP| |ran:2_v|) |.:3_x|)\ngr-list: 1\n(|ncsubj| |ran:2_v| |cats:1_n| _)\n(|linkgram-diagnostics| (|status| |accepted|) (|timed-out| |no|) (|unknown|) (|guessed| |Ωmega|) (|omitted|) (|connectors| (|Ss| |cats:1_n| |ran:2_v|)))\n\n(|These| |tools| |helps| |.|) 0 ; ()\ntree-rasp: 1\n(|S| |These:0_null| (|NP| |tools:1_n|) |helps:2_v| |.:3_x|)\ngr-list: 1\n(|linkgram-diagnostics| (|status| |rejected|) (|timed-out| |no|) (|unknown| |odd word|) (|guessed|) (|omitted| |These|) (|connectors|))\n\n(|A| |sentence| |.|) 0 ; ()\n(|linkgram-diagnostics| (|status| |timeout|) (|timed-out| |yes|) (|unknown|) (|guessed|) (|omitted|) (|connectors|))\n")
(define *diag-sentences* (grammar-parse-output *diag-fixture*))
(define (diag-position text part)
  (let loop ((i 0))
    (cond ((> (+ i (string-length part)) (string-length text)) #f)
          ((string=? (substring text i (+ i (string-length part))) part) i)
          (else (loop (+ i 1))))))
(define *script-cases*
  (script-cases
   ("legacy record unchanged" (equal? (grammar-parse-output "(|Cat|) 1 ; ()\n") '((("Cat") 1 #f ()))))
   ("metadata per sentence" (equal? (map (lambda (s) (grammar-diagnostic-values s "status")) *diag-sentences*)
                                     '(("accepted") ("rejected") ("timeout"))))
   ("metadata is not a relation" (= (length (cadddr (car *diag-sentences*))) 1))
   ("guessed unicode" (and (string-contains? (grammar-sentence-org 1 (car *diag-sentences*)) "- Dictionary guesses: Ωmega") (equal? (grammar-diagnostic-values (car *diag-sentences*) "guessed") '("Ωmega"))))
   ("unknown with a space" (equal? (grammar-diagnostic-values (cadr *diag-sentences*) "unknown") '("odd word")))
   ("omitted words shown" (string-contains? (grammar-sentence-org 2 (cadr *diag-sentences*)) "- Best partial parse omitted: These"))
   ("no repeated disclaimer" (not (string-contains? (grammar-sentence-org 2 (cadr *diag-sentences*)) "These are clues")))
   ("raw connectors shown" (string-contains? (grammar-sentence-org 1 (car *diag-sentences*)) "Ss: cats -- ran"))
   ("verdict before connector fold"
    (let* ((text (grammar-sentence-org 1 (car *diag-sentences*)))
           (verdict (diag-position text "accepts it")) (links (diag-position text "Connector links")))
      (and verdict links (< verdict links))))
   ("timeout is not rejected" (string=? (grammar-sentence-kind '("A" "sentence" ".") 0 (caddr *diag-sentences*)) "not checked"))
   ("timeout explanation" (string-contains? (grammar-sentence-org 3 (caddr *diag-sentences*)) "- Search reached its time limit."))
   ("timeout not declared ungrammatical" (not (string-contains? (grammar-sentence-org 3 (caddr *diag-sentences*)) "could not join")))
   ("noun-phrase range independent of rows"
    (let* ((s (car *diag-sentences*))
           (text (string->utf8 "The cats ran."))
           (ranges (cdr (grammar-lines (list s) (grammar-align text 0 (list s))))))
      (and (member '((0 . 8)) (vector->list ranges)) #t)))
   ("actual Link Grammar protocol"
    (let ((program (getenv "LINKGRAM_PROGRAM")))
      (if (or (not program) (string=? program "")) 'skipped
          (let ((saved *linkgram-program*))
            (dynamic-wind
             (lambda () (set! *linkgram-program* program))
             (lambda ()
               (let ((sentences (grammar-run-linkgram "The qzxyzzles run.")))
                 (and (pair? sentences)
                      (equal? (grammar-diagnostic-values (car sentences) "status") '("accepted"))
                      (member "qzxyzzles" (grammar-diagnostic-values (car sentences) "guessed")) #t)))
             (lambda () (set! *linkgram-program* saved)))))))))
