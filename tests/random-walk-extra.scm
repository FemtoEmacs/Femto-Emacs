;; Test module only: inspection does not pass through command-boundary.
(let ((original (vector-ref *bridge-hooks* hook-event)))
  (compiled-hook! hook-event
    (lambda (kind arg)
      (cond ((string=? kind "fuzz-probe")
             (let ((h (current-history)))
               (fe-tester-history-stats
                 (if h (length (undo-history-done h)) 0) 0 0 0 0 0 0 0)) #t)
            ((string=? kind "fuzz-reset")
             (record-change (fe-buffer-id) 114 0 (make-bytevector 0)) #t)
            (else (original kind arg))))))
