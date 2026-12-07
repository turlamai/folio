#lang racket/base
(require racket/file folio/publication)
(define root (publication-root))
(define title "用 Racket 出版技术书")
(define entries
  (for/list ([slug (in-list '("hello" "publishing"))])
    (define url (string-append "book/" slug "/"))
    (define target (build-path root url "index.html.pmd"))
    (define entry (markdown-chapter (build-path "book" (string-append slug ".md")) slug url target))
    (display-to-file (chapter-template title "../../" slug)
                     (build-path root url "template.html"))
    entry))
(write-chapter-index (hasheq 'id "folio-quickstart" 'title title) entries)
(display-to-file
 (string-append "<!doctype html><html lang=\"zh-CN\"><meta charset=\"utf-8\">"
                "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
                "<title>" title "</title><link rel=\"stylesheet\" href=\"style.css\">"
                "<main><h1>" title "</h1><p>通过两章示例试用目录、全文搜索和阅读设置。</p>"
                "<label for=\"book-search\">搜索全书</label><input id=\"book-search\" type=\"search\">"
                "<p id=\"book-count\"></p><nav id=\"book-toc\" aria-label=\"章节目录\">"
                (grouped-directory entries '("hello" ("出版实战" (("构建与验证" ("publishing")))))) "</nav></main><script src=\"chapters.js\" defer></script>"
                "<script src=\"reader.js\" defer></script></html>")
 (build-path root "index.html"))
