# Reader design

Folio uses the TurLamAI quiet-reading profile. The product home uses the
site-kit shell. The reader uses warm paper, a restrained accent, system
type and a dark, horizontally scrollable code surface in both themes.

| Width | Chapter layout | Navigation |
| --- | --- | --- |
| Above 1100 px | Book directory, manuscript, chapter outline | Both navigation columns are sticky |
| 761–1100 px | Book directory and manuscript | Outline is hidden |
| 760 px and below | Manuscript | Directory opens as a modal drawer |

The chapter starts with its original title. The book directory indicates the
current chapter and the outline follows scroll position. Each remains separate
from full-book search. The top-right toolbar presents search as a field-shaped
button with a magnifying glass, the book-wide search label and the platform
shortcut. On phones it shows a magnifying glass with a 44 px tap target. The
search dialog opens from this control, Ctrl/⌘+K or slash. Results carry a passage link. Arrow keys move through results, Enter
opens a result and Escape restores focus. On phones, the search uses the
full screen. Reading settings open from the toolbar and expose theme, size
and focus mode. Focus mode hides side columns while keeping the exit reachable.

The manuscript uses a 17 px starting size, 1.8 line height and an 800 px
container cap. Existing section IDs, book-relative URLs, storage keys and
scroll offsets remain part of the compatibility contract. Technical samples
show the source language when available and copy the original code text.

The [running prototype](../examples/quickstart/) is built by the same reader.
Use the viewport controls in a browser to review 1440, 900 and 390 px widths.
