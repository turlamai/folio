# Publication contract

The manuscript repository supplies a `folio.rktd` hash and Racket stage module.
A normal build uses full Racket 9.3. The installer resolves all additional Pollen
packages from a checked-in catalog, with each source pinned by its Git checksum.

| Manifest key | Meaning |
| --- | --- |
| `stage` | Required stage module path, relative to the manuscript root |
| `files` | Optional list of `(source destination)` paths to copy into staging |
| `verify` | Optional module exporting `verify-book`, called with the publication path and chapter entries |
| `chapter-link` | Optional regex deciding which links in chapter HTML must resolve in the site |

The stage runs with the manifest's directory as the current directory.
`publication-root` points at a temporary publication. `markdown-chapter`
converts a Markdown or compatible MDX source to Pollen, optionally applying a
book-specific compatibility transformation to the render text. It records the
unmodified source for compatibility with the validation and browser checks.

`write-chapter-index` takes a JSON-compatible metadata hash and an ordered
list of chapter entries. Use a stable `id` to keep preferences across versions,
`title` for the reader title, and `repository` and `branch` to enable GitHub
feedback. Entries have `slug`, `url`, `source`, `title` and `text`.
`chapter-template` supplies the reader's Pollen wrapper, and
`static-directory` supplies homepage navigation. Explicitly generated volume,
redirect, sitemap and error routes can be added directly by the stage.

After rendering, Folio indexes visible manuscript blocks and adds IDs without
rewriting the serialized manuscript text. Existing IDs take precedence.
The build verifies rendered files before publishing the staging directory through
a rename. Source templates and Pollen caches are excluded. The resulting site
does not call hosted search or require a JavaScript framework.
