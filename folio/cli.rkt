#lang racket/base
(require racket/cmdline racket/runtime-path racket/system "publication.rkt")
(define manifest "folio.rktd")
(define output "dist")
(define export-format #f)
(define destination #f)
(define-runtime-path exporter "../tools/export-book.mjs")
(command-line
 #:program "raco folio"
 #:once-each
 [("--manifest") path "Book manifest (default: folio.rktd)" (set! manifest path)]
 [("--output") path "Publication directory (default: dist)" (set! output path)]
 [("--format") name "Export format (pdf or epub)" (set! export-format name)]
 [("--destination") path "New file for an export" (set! destination path)]
 #:args (command)
 (case (string->symbol command)
   [(build) (build-book manifest output)]
   [(check) (check-book manifest output)]
   [(export)
    (unless (and (member export-format '("pdf" "epub")) destination)
      (raise-user-error 'folio "export requires --format pdf|epub and --destination <file>"))
    (define node (find-executable-path "node"))
    (unless node (raise-user-error 'folio "export requires Node.js and the optional export tools"))
    (unless (system* node exporter export-format output destination)
      (raise-user-error 'folio "export failed"))]
   [else (raise-user-error 'folio "unknown command ~a; use build, check or export" command)]))
