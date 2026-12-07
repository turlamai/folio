#lang racket/base
(require json net/uri-codec racket/file racket/list racket/path racket/runtime-path racket/string
         "tables.rkt" "private/passages.rkt")
(provide publication-root write-chapter-index markdown-chapter html-escape static-directory grouped-directory
         build-book check-book check check-static-directory chapter-template)

(define publication-root (make-parameter #f))
(define-runtime-path assets "assets")

(define (check condition message . args)
  (unless condition (apply error 'folio message args)))

(define (html-escape text)
  (for/fold ([value text]) ([replacement (in-list '(("&" . "&amp;") ("<" . "&lt;")
                                                     (">" . "&gt;") ("\"" . "&quot;")))])
    (string-replace value (car replacement) (cdr replacement))))

(define (static-directory entries [prefix ""])
  (string-append
   "<ol>"
   (apply string-append
          (for/list ([entry (in-list entries)])
            (format "<li><a href=\"~a\">~a</a></li>"
                    (html-escape (string-append prefix (hash-ref entry 'url)))
                    (html-escape (hash-ref entry 'title)))))
   "</ol>"))

;; A directory outline contains chapter slugs or (list title children) groups.
;; Route shape, taxonomy and order belong to the manuscript repository.
(define (grouped-directory entries outline [prefix ""])
  (define (label? v) (and (string? v) (not (string=? (string-trim v) ""))))
  (define by-slug (for/hash ([entry (in-list entries)])
                    (values (hash-ref entry 'slug) entry)))
  (check (= (hash-count by-slug) (length entries)) "Duplicate entry slug")
  (define (slugs nodes)
    (check (and (list? nodes) (pair? nodes)) "Empty or invalid directory group")
    (append-map
     (lambda (node)
       (cond [(string? node) (list node)]
             [(and (list? node) (= (length node) 2) (label? (car node)))
              (slugs (cadr node))]
             [else (error 'folio "Invalid directory node: ~e" node)]))
     nodes))
  (define assigned (slugs outline))
  (check (equal? (sort assigned string<?) (sort (hash-keys by-slug) string<?))
         "Grouped directory must contain each chapter exactly once")
  (define (render nodes)
    (string-append
     "<ul class=\"folio-directory-tree\">"
     (apply string-append
            (for/list ([node (in-list nodes)])
              (if (string? node)
                  (let ([entry (hash-ref by-slug node)])
                    (format "<li><a href=\"~a\">~a</a></li>"
                            (html-escape (string-append prefix (hash-ref entry 'url)))
                            (html-escape (hash-ref entry 'title))))
                  (format "<li><details><summary>~a（~a 章）</summary>~a</details></li>"
                          (html-escape (car node))
                          (length (slugs (cadr node)))
                          (render (cadr node))))))
     "</ul>"))
  (render outline))

(define (chapter-template title prefix slug #:lang [lang "zh-CN"] #:icon [icon #f])
  (format #<<HTML
<!doctype html>
<html lang="~a">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>~a</title>~a
<link rel="stylesheet" href="~astyle.css">
</head>
<body data-chapter="true" data-root="~a" data-slug="~a">
<main><nav aria-label="书籍导航"><a href="~aindex.html">返回目录</a></nav>
◊(->html doc)
<nav id="chapter-nav" aria-label="章节翻页"></nav>
<details><summary>全书目录与搜索</summary><label for="book-search">搜索全书</label><input id="book-search" type="search"><p id="book-count" role="status"></p><nav id="book-toc" aria-label="章节目录"></nav></details>
</main>
<script src="~achapters.js" charset="utf-8" defer></script>
<script src="~areader.js" charset="utf-8" defer></script>
</body>
</html>
HTML
          (html-escape lang) (html-escape title)
          (if icon (format "<link rel=\"icon\" href=\"~a\" type=\"image/svg+xml\">" (html-escape icon)) "")
          prefix prefix (html-escape slug) prefix prefix prefix))

(define (markdown-chapter source slug url target #:publication-text [adapt values])
  (define raw (file->string source))
  (define heading (regexp-match #px"(?m:^# +([^\r\n]+))" raw))
  (check heading "Missing chapter title in ~a" source)
  (make-parent-directory* target)
  (display-to-file
   (string-append "#lang pollen\n"
                  (string-replace (publication-tables (adapt raw)) "◊" "◊|\"◊\"|"))
   target #:exists 'truncate/replace)
  (hasheq 'slug slug 'url url 'source (path->string source)
          'title (string-trim (cadr heading)) 'text raw))

(define (write-chapter-index config entries)
  (call-with-output-file (build-path (publication-root) "chapters.js")
    (lambda (out)
      (display "window.BOOK_CONFIG = " out)
      (write-json config out)
      (display ";\nwindow.BOOK_CHAPTERS = " out)
      (write-json entries out)
      (display ";\n" out))
    #:exists 'truncate/replace))

(define (target-path root page url)
  (define clean (uri-decode (car (regexp-split #rx"[?#]" url))))
  (simplify-path
   (if (string-prefix? clean "/")
       (build-path root (substring clean 1))
       (build-path (path-only page) clean))
   #f))

(define (published? path)
  (or (file-exists? path) (file-exists? (build-path path "index.html"))))

(define (chapter-file root entry)
  (define route (hash-ref entry 'url))
  (build-path root (if (string-suffix? route "/") (string-append route "index.html") route)))

(define (check-static-directory root entries)
  (define home (file->string (build-path root "index.html")))
  (define toc (regexp-match #px"(?s:<nav id=\"book-toc\"[^>]*>(.*?)</nav>)" home))
  (check toc "Missing static homepage directory")
  (for ([entry (in-list entries)])
    (define url (hash-ref entry 'url))
    (check (string-contains? (cadr toc) (format "href=\"~a\"" (html-escape url)))
           "Missing homepage chapter link: ~a" url)))

(define (read-chapter-index root)
  (define index
    (regexp-match #px"(?s:^window[.]BOOK_CONFIG = (.*?);\nwindow[.]BOOK_CHAPTERS = (.*);\\s*$)"
                  (file->string (build-path root "chapters.js"))))
  (check index "Missing chapter index")
  (values (string->jsexpr (cadr index)) (string->jsexpr (caddr index))))

(define (index-rendered-chapters! root)
  (define-values (config entries) (read-chapter-index root))
  (define indexed
    (for/list ([entry (in-list entries)])
      (define page (chapter-file root entry))
      (define-values (html passages) (index-passages (file->bytes page)))
      (display-to-file html page #:exists 'truncate/replace #:mode 'binary)
      (hash-set entry 'passages passages)))
  (write-chapter-index config indexed))

(define (validate-chapters root chapter-link?)
  (define-values (_config entries) (read-chapter-index root))
  (check (pair? entries) "Empty chapter index")
  (define slugs (map (lambda (entry) (hash-ref entry 'slug)) entries))
  (define urls (map (lambda (entry) (hash-ref entry 'url)) entries))
  (check (not (check-duplicates slugs)) "Duplicate chapter slug")
  (check (not (check-duplicates urls)) "Duplicate chapter URL")
  (define table-total
    (for/sum ([entry (in-list entries)])
      (define source (hash-ref entry 'source))
      (define text (file->string source))
      (define page (chapter-file root entry))
      (check (equal? text (hash-ref entry 'text)) "Stale search index for ~a" source)
      (define html (file->string page))
      (define-values (_anchored passages) (index-passages (string->bytes/utf-8 html)))
      (check (equal? passages (hash-ref entry 'passages)) "Stale passage index for ~a" source)
      (check (and (string-contains? html "data-chapter=\"true\"")
                  (string-contains? html "id=\"chapter-nav\"")
                  (regexp-match? #px"<h1(?:\\s|>)" html))
             "Missing reader shell or chapter heading in ~a" page)
      (define refs (regexp-match* #px"(?:href|src)=\"([^\"]+)\"" html #:match-select cadr))
      (for ([asset (in-list '("reader.js" "chapters.js" "style.css" "index.html"))])
        (check (and (member (path->string (build-path root asset))
                            (map path->string
                                 (for/list ([ref (in-list refs)]
                                            #:when (regexp-match? #px"^(?:[.][.]/)*(?:reader[.]js|chapters[.]js|style[.]css|index[.]html)$" ref))
                                   (target-path root page ref))))
                    (file-exists? (build-path root asset)))
               "Missing reader reference or asset ~a in ~a" asset page))
      (for ([image (in-list (regexp-match* #px"<img\\b[^>]*\\bsrc=\"([^\"]+)\"" html #:match-select cadr))]
            #:unless (regexp-match? #px"^(?:[a-zA-Z][a-zA-Z0-9+.-]*:|//)" image))
        (check (file-exists? (target-path root page image)) "Broken image ~a in ~a" image page))
      (for ([ref (in-list refs)] #:when (chapter-link? ref))
        (check (published? (target-path root page ref)) "Broken chapter link ~a in ~a" ref page))
      (define expected (length (regexp-match* #rx"<table>" (publication-tables text))))
      (define actual (length (regexp-match* #px"<table(?:\\s|>)" html)))
      (check (>= actual expected) "Missing rendered tables in ~a (expected ~a, got ~a)" page expected actual)
      expected))
  (check-static-directory root entries)
  (printf "Verified ~a chapters, their source index, reader assets, local links and ~a tables.\n"
          (length entries) table-total)
  entries)

(define (call-with-book manifest proc)
  (define full (path->complete-path manifest))
  (parameterize ([current-directory (path-only full)])
    (define config (call-with-input-file full read))
    (proc config)))

(define (verify! config root)
  (define matcher (hash-ref config 'chapter-link #px"^(?:[.][.]/)*(?:ch/|book/)"))
  (define entries (validate-chapters root (lambda (url) (regexp-match? matcher url))))
  (define verify (hash-ref config 'verify #f))
  (when verify ((dynamic-require (path->complete-path verify) 'verify-book) root entries)))

(define (check-book manifest output)
  (define root (path->complete-path output))
  (call-with-book manifest (lambda (config) (verify! config root))))

(define (copy-entry! source target)
  (make-parent-directory* target)
  (if (directory-exists? source)
      (copy-directory/files source target)
      (copy-file source target #t)))

(define (pollen-input? path)
  (regexp-match? #rx"[.]html[.]pm[d]?$" (path->string path)))

(define (build-book manifest output)
  (define root (simplify-path (path->complete-path output) #f))
  (check (not (or (file-exists? root) (directory-exists? root) (link-exists? root)))
         "Build output already exists: ~a. Choose a fresh directory." root)
  (make-parent-directory* root)
  (define temporary (make-temporary-file ".folio-~a" 'directory (path-only root)))
  (dynamic-wind
    void
    (lambda ()
      (call-with-book
       manifest
       (lambda (config)
         (parameterize ([publication-root temporary])
           (for ([mapping (in-list (hash-ref config 'files '()))])
             (copy-entry! (car mapping) (build-path temporary (cadr mapping))))
           (for ([asset (in-list '("reader.js" "style.css"))])
             (copy-file (build-path assets asset) (build-path temporary asset)))
           (dynamic-require (path->complete-path (hash-ref config 'stage)) #f)
           (define render (dynamic-require 'pollen/render 'render-to-file))
           (define setup-root (dynamic-require 'pollen/setup 'current-project-root))
           (parameterize ([current-directory temporary] [setup-root temporary])
             (for ([input (in-list (sort (find-files pollen-input? temporary) path<?))])
               (render input)))
           (index-rendered-chapters! temporary)
           (verify! config temporary)
           (for ([file (in-list (find-files
                                 (lambda (path)
                                   (and (file-exists? path)
                                        (or (pollen-input? path)
                                            (equal? (file-name-from-path path) (string->path "template.html")))))
                                 temporary))])
             (delete-file file))
           (for ([dir (in-list (find-files
                                (lambda (path)
                                  (and (directory-exists? path)
                                       (member (file-name-from-path path) (list (string->path "compiled")))))
                                temporary #:skip-filtered-directory? #f))])
             (when (directory-exists? dir) (delete-directory/files dir)))
           (display-to-file "" (build-path temporary ".nojekyll") #:exists 'truncate/replace)
           (rename-file-or-directory temporary root)))))
    (lambda ()
      (when (directory-exists? temporary) (delete-directory/files temporary)))))

(module+ test
  (require rackunit)
  (define sample
    (list (hasheq 'slug "a" 'url "a.html" 'title "A & B")
          (hasheq 'slug "b" 'url "b.html" 'title "B < C")))
  (define outline '("a" ("Practice & tools" (("Topic" ("b"))))))
  (define rendered (grouped-directory sample outline "../"))
  (check-true (string-contains? rendered "href=\"../a.html\">A &amp; B"))
  (check-true (string-contains? rendered "href=\"../b.html\">B &lt; C"))
  (check-true (string-contains? rendered "Practice &amp; tools（1 章）"))
  (check-equal? (length (regexp-match* #rx"<details>" rendered)) 2)
  (check-equal? (length (regexp-match* #rx"<a href=" rendered)) 2)
  (check-false (string-contains? (static-directory sample) "<details>"))
  (for ([bad (in-list '(() ("a") ("a" "b" "a") ("a" "unknown")
                       ("a" ("" ("b"))) ("a" ("Empty" ()))
                       ("a" ("Malformed" "b"))))])
    (check-exn exn:fail? (lambda () (grouped-directory sample bad))))
  (check-exn exn:fail? (lambda () (grouped-directory (append sample sample) outline))))
