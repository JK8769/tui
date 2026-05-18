## Rune display-width helpers.
##
## Terminal cells are not runes. CJK (Wide/Full) glyphs take 2 cells;
## combining marks, variation selectors (FE00-FE0F), and ZWJ take 0 cells
## and visually overlay the previous base glyph. Everything else is 1.
##
## Components that do layout, wrapping, cursor positioning, or click→rune
## mapping must count cells — not runes — or they misalign on any non-ASCII
## text. See `computeRows` and `renderMultiLine` in `components/input.nim`
## for the canonical usage pattern (walk runes, advance by `cellWidth(r)`).

import std/unicode
import unicodedb/widths

proc cellWidth*(rune: Rune): int =
  ## Display cells a single rune occupies.
  ##   0 — zero-width combining/joiner (FE00-FE0F, ZWJ)
  ##   2 — Wide/Full (CJK) or supplementary-plane neutral (most emoji)
  ##   1 — everything else (ASCII, Latin, etc.)
  let cp = rune.int
  if cp >= 0xFE00 and cp <= 0xFE0F: return 0   # variation selectors
  if cp == 0x200D: return 0                    # ZWJ
  let uw = rune.unicodeWidth()
  if uw in {uwdtWide, uwdtFull}: return 2
  if cp >= 0x10000 and uw == uwdtNeutral: return 2
  return 1

proc cellWidth*(runes: openArray[Rune]): int =
  ## Sum of rune widths, with FE0F presentation handling:
  ## a base rune followed by U+FE0F forces emoji-presentation ⇒ 2 cells,
  ## matching how terminals render `❤️` vs bare `❤`.
  var i = 0
  while i < runes.len:
    let w = runes[i].cellWidth
    if w == 0:
      inc i
      continue
    if i + 1 < runes.len and runes[i + 1].int == 0xFE0F:
      result += max(w, 2)
      i += 2
    else:
      result += w
      inc i
