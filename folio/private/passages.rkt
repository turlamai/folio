#lang racket/base
(require html xml racket/list racket/string)
(provide index-passages)

(define block-tags '(h1 h2 h3 h4 h5 h6 p pre li td th dt dd figcaption))
(define known-entities
  (hasheq 'nbsp " " 'mdash "—" 'ndash "–" 'hellip "…" 'lsquo "‘" 'rsquo "’"
          'ldquo "“" 'rdquo "”" 'copy "©" 'times "×" 'minus "−"))

(define (node-text node)
  (cond
    [(pcdata? node) (pcdata-string node)]
    [(cdata? node) (cdata-string node)]
    [(entity? node)
     (define entity-value (entity-text node))
     (cond
       [(symbol? entity-value) (hash-ref known-entities entity-value " ")]
       [(or (<= 0 entity-value #xD7FF) (<= #xE000 entity-value #x10FFFF))
        (string (integer->char entity-value))]
       [else " "])]
    [(element? node)
     (if (eq? (element-name node) 'br)
         " "
         (apply string-append (map node-text (element-content node))))]
    [else ""]))

(define (walk nodes visit)
  (for ([node (in-list nodes)] #:when (element? node))
    (visit node)
    (walk (element-content node) visit)))

(define (index-passages html-bytes)
  (define document (read-html-as-xml (open-input-bytes html-bytes)))
  (define main #f)
  (define used (make-hash))
  (define ids (make-hasheq))
  (define seen (make-hash))
  (define changes '())
  (define (unique-id initial)
    (define result
      (let loop ([candidate initial])
        (if (hash-has-key? used candidate) (loop (string-append candidate "-")) candidate)))
    (hash-set! used result #t)
    result)
  (define (record-change! start end value)
    (set! changes (cons (list start end (string->bytes/utf-8 value)) changes)))
  (walk document
        (lambda (node)
          (when (and (eq? (element-name node) 'main) (not main)) (set! main node))
          (define attr (findf (lambda (a) (eq? (attribute-name a) 'id)) (element-attributes node)))
          (when attr
            (hash-set! ids node attr)
            (hash-set! used (attribute-value attr) #t))))
  (define effective-ids (make-hasheq))
  (walk document
        (lambda (node)
          (define attr (hash-ref ids node #f))
          (when attr
            (define id (attribute-value attr))
            (define effective
              (if (hash-has-key? seen id)
                  (unique-id (string-append id "-"))
                  id))
            (hash-set! seen id #t)
            (hash-set! effective-ids node effective)
            (unless (equal? effective id)
              (define start (location-offset (source-start attr)))
              (define end (location-offset (source-stop attr)))
              (define safe (string-replace (string-replace effective "&" "&amp;") "\"" "&quot;"))
              (record-change! start end (format "id=\"~a\"" safe))))))
  (define passages '())
  (define section 0)
  (when main
    (walk
     (element-content main)
     (lambda (node)
       (define name (element-name node))
       (when (memq name '(h2 h3)) (set! section (add1 section)))
       (when (and (memq name block-tags)
                  (not (and (memq name '(li td th dd))
                            (ormap (lambda (child)
                                     (and (element? child) (memq (element-name child) block-tags)))
                                   (element-content node)))))
         (define passage (string-trim (regexp-replace* #px"\\s+" (node-text node) " ")))
         (unless (string=? passage "")
           (define existing (hash-ref effective-ids node #f))
           (define anchor
             (or existing
                 (unique-id (if (memq name '(h2 h3))
                                (format "section-~a" section)
                                (format "folio-passage-~a" (add1 (length passages)))))))
           (unless existing
             (define start (location-offset (source-start node)))
             (define tag (string->bytes/utf-8 (string-append "<" (symbol->string name))))
             (define end (+ start (bytes-length tag)))
             (unless (and (<= 0 start end (bytes-length html-bytes))
                          (string-ci=? (bytes->string/utf-8 (subbytes html-bytes start end))
                                       (bytes->string/utf-8 tag)))
               (error 'folio "cannot anchor rendered ~a at byte ~a" name start))
             (record-change! end end (format " id=\"~a\"" anchor)))
           (set! passages (cons (hasheq 'id anchor 'text passage) passages)))))))
  (define out (open-output-bytes))
  (define end
    (for/fold ([previous 0]) ([change (in-list (sort changes < #:key car))])
      (write-bytes html-bytes out previous (car change))
      (write-bytes (caddr change) out)
      (cadr change)))
  (write-bytes html-bytes out end)
  (values (get-output-bytes out) (reverse passages)))

(module+ test
  (require rackunit)
  (define sample #"<main><h2>Title</h2><p>Chinese: \344\270\255 &amp; <code>work</code>.</p><pre><code>#lang racket</code></pre><p id=\"keep\">Other</p></main>")
  (define-values (anchored passages) (index-passages sample))
  (check-equal? (map (lambda (p) (hash-ref p 'id)) passages)
                '("section-1" "folio-passage-2" "folio-passage-3" "keep"))
  (check-equal? (hash-ref (cadr passages) 'text) "Chinese: 中 & work.")
  (define-values (again reindexed) (index-passages anchored))
  (check-equal? again anchored)
  (check-equal? reindexed passages)
  (define-values (deduplicated duplicate-passages)
    (index-passages #"<main><h2 id='windows'>First</h2><h2 class='example' id='windows'>Second</h2></main>"))
  (check-equal? (map (lambda (p) (hash-ref p 'id)) duplicate-passages) '("windows" "windows-"))
  (check-equal? deduplicated
                #"<main><h2 id='windows'>First</h2><h2 class='example' id=\"windows-\">Second</h2></main>"))
