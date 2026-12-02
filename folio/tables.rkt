#lang racket/base
(require racket/list racket/string)
(provide publication-tables)
;; Markdown pipe tables with an explicit separator row. Do not touch fenced code.
(define (cells line)
  (define s (string-trim line))
  (and (>= (string-length s) 2)
       (string-prefix? s "|") (string-suffix? s "|")
       ;; Treat escaped pipes as data, including escaped pipes in code spans.
       (let loop ([chars (string->list (substring s 1 (sub1 (string-length s))))]
                  [cell '()] [parts '()])
         (cond
           [(null? chars)
            (reverse (cons (string-trim (list->string (reverse cell))) parts))]
           [(and (char=? (car chars) #\\)
                 (pair? (cdr chars))
                 (char=? (cadr chars) #\|))
            (loop (cddr chars) (cons #\| cell) parts)]
           [(char=? (car chars) #\|)
            (loop (cdr chars) '()
                  (cons (string-trim (list->string (reverse cell))) parts))]
           [else (loop (cdr chars) (cons (car chars) cell) parts)]))))
(define (separator? row)
  (and row (andmap (lambda (s) (regexp-match? #px"^:?-{3,}:?$" s)) row)))
(define (escape-html s)
  (string-replace (string-replace (string-replace s "&" "&amp;") "<" "&lt;") ">" "&gt;"))
;; Escape text before adding a restricted set of inline elements.
;; Code spans are isolated so emphasis markers in examples remain literal.
(define (emphasis s)
  (define escaped (escape-html s))
  (define strong (regexp-replace* #px"\\*\\*([^*]+)\\*\\*" escaped "<strong>\\1</strong>"))
  (regexp-replace* #px"\\*([^*]+)\\*" strong "<em>\\1</em>"))
;; Only allow ordinary web links, fragments and local paths. Never emit a
;; dangerous or ambiguous URI scheme from manuscript text.
(define (safe-url? url)
  (and (not (regexp-match? #px"[\\s\"<>]" url))
       (or (regexp-match? #px"(?i:^https?://)" url)
           (regexp-match? #px"(?i:^mailto:)" url)
           (and (not (string-prefix? url "//"))
                (not (string-contains? url "\\"))
                (not (regexp-match? #px"^[^/?#]*:" url))))))
(define (prose-inline s)
  (define pattern #px"\\[([^\\[\\]]+)\\]\\(([^()\\s]+)\\)")
  (let loop ([pos 0] [out '()])
    (define m (regexp-match-positions pattern s pos))
    (cond
      [(not m) (apply string-append (reverse (cons (emphasis (substring s pos)) out)))]
      [else
       (define whole (car m))
       (define label (cadr m))
       (define target (caddr m))
       (define url (substring s (car target) (cdr target)))
       (define rendered
         (if (safe-url? url)
             (format "<a href=\"~a\">~a</a>"
                     (escape-html url) (emphasis (substring s (car label) (cdr label))))
             (emphasis (substring s (car whole) (cdr whole)))))
       (loop (cdr whole)
             (cons rendered (cons (emphasis (substring s pos (car whole))) out)))])))
(define (inline s)
  (define pattern #px"[\x60]+")
  (let loop ([pos 0] [out '()])
    (define opening (regexp-match-positions pattern s pos))
    (cond
      [(not opening)
       (apply string-append (reverse (cons (prose-inline (substring s pos)) out)))]
      [else
       (define span (car opening))
       (define start (car span))
       (define end (cdr span))
       (define closing
         (for/first ([candidate (in-list (regexp-match-positions* pattern s end))]
                     #:when (= (- (cdr candidate) (car candidate)) (- end start)))
           candidate))
       (if closing
           (loop (cdr closing)
                 (cons (string-append "<code>" (escape-html (substring s end (car closing))) "</code>")
                       (cons (prose-inline (substring s pos start)) out)))
           (apply string-append (reverse (cons (prose-inline (substring s pos)) out))))])))
(define (alignment s)
  (cond [(and (string-prefix? s ":") (string-suffix? s ":")) "center"]
        [(string-suffix? s ":") "right"]
        [else "left"]))
(define (row-html row tag alignments)
  (string-append "<tr>"
    (apply string-append
      (for/list ([cell (in-list row)] [align (in-list alignments)])
        (format "<~a style=\"text-align:~a\">~a</~a>" tag align (inline cell) tag)))
    "</tr>"))
(define (publication-tables source)
  (let loop ([lines (string-split source "\n" #:trim? #f)] [fence #f] [out '()])
    (cond
      [(null? lines) (string-join (reverse out) "\n")]
      [else
       (define line (car lines))
       (define mark (regexp-match #px"^ {0,3}([\x60]{3,}|~{3,})" line))
       (define header (and (not fence) (not mark) (cells line)))
       (define sep (and header (pair? (cdr lines)) (cells (cadr lines))))
       (cond
         [mark
          (define token (cadr mark))
          (define next-fence
            (cond [(not fence) token]
                  [(and (char=? (string-ref fence 0) (string-ref token 0))
                        (>= (string-length token) (string-length fence))
                        (regexp-match? #px"^ {0,3}([\x60]{3,}|~{3,})[ \t]*$" line)) #f]
                  [else fence]))
          (loop (cdr lines) next-fence (cons line out))]
         [(and header (separator? sep) (= (length header) (length sep)))
          (define alignments (map alignment sep))
          (define-values (rows rest)
            (let gather ([remaining (cddr lines)] [rows '()])
              (define row (and (pair? remaining) (cells (car remaining))))
              (if (and row (= (length row) (length header)))
                  (gather (cdr remaining) (cons row rows))
                  (values (reverse rows) remaining))))
          (define html
            (string-append "<table><thead>" (row-html header "th" alignments)
                           "</thead><tbody>"
                           (apply string-append (map (lambda (r) (row-html r "td" alignments)) rows))
                           "</tbody></table>"))
          (loop rest #f (cons (string-append "\n" html "\n") out))]
         [else (loop (cdr lines) fence (cons line out))])])))
(module+ test
  (require rackunit)
  (check-true (string-contains? (publication-tables "| A | B |\n|---|---:|\n| x | y |") "<table>"))
  (check-true (string-contains? (publication-tables "| A | B |\n|---|---:|\n| x | y |") "text-align:right"))
  (define fenced "\x60\x60\x60\n| A | B |\n|---|---|\n\x60\x60\x60")
  (check-equal? (publication-tables fenced) fenced)
  (check-equal? (cells "| a\\|b | c |") '("a|b" "c"))
  (check-equal? (inline "**bold** and *italic*") "<strong>bold</strong> and <em>italic</em>")
  (check-equal? (inline "\x60**literal**\x60") "<code>**literal**</code>")
  (check-equal? (inline "\x60\x60a\x60b\x60\x60") "<code>a\x60b</code>")
  (check-equal? (inline "\x60<a>&\x60") "<code>&lt;a&gt;&amp;</code>")
  (check-equal? (inline "[文档](https://example.org/a?x=1&y=2)")
                "<a href=\"https://example.org/a?x=1&amp;y=2\">文档</a>")
  (check-equal? (inline "[章节](../chapter.html#part)")
                "<a href=\"../chapter.html#part\">章节</a>")
  (check-equal? (inline "[**文档**](https://example.org)")
                "<a href=\"https://example.org\"><strong>文档</strong></a>")
  (check-equal? (inline "[bad](javascript:alert)") "[bad](javascript:alert)")
  (check-equal? (inline "\x60[a](https://example.org)\x60")
                "<code>[a](https://example.org)</code>")
)
