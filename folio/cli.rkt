#lang racket/base
(require racket/cmdline "publication.rkt")
(define manifest "folio.rktd")
(define output "dist")
(command-line
 #:program "raco folio"
 #:once-each
 [("--manifest") path "Book manifest (default: folio.rktd)" (set! manifest path)]
 [("--output") path "Publication directory (default: dist)" (set! output path)]
 #:args (command)
 (case (string->symbol command)
   [(build) (build-book manifest output)]
   [(check) (check-book manifest output)]
   [else (raise-user-error 'folio "unknown command ~a; use build or check" command)]))
