## <Icon> — single-cell Unicode glyph (with raster hook for later).
##
##   <Icon name="check"/>             built-in glyph by name
##   <Icon glyph="★"/>                literal glyph (first rune used)
##
## Attrs:
##   name="..."    pick from the built-in icon library
##   glyph="..."   literal glyph (takes precedence over name)
##   fg/bg/...     standard style attrs
##
## Unicode-only for now. A `raster=""` opt-in that emits a tiny bitmap via
## emitBytes for terminals that support graphics is the planned phase 2 —
## host capability gating belongs on RuntimeCtx, not here.

import std/[tables, unicode]
import ttml/types, ../runtime, ../widths

type
  Icon* = ref object of Component
    glyph*: Rune
    style*: Style

const BuiltinIcons = {
  "check":       "\u2713",   # ✓
  "x":           "\u2717",   # ✗
  "cross":       "\u2717",
  "warning":     "\u26A0",   # ⚠
  "info":        "\u2139",   # ℹ
  "star":        "\u2605",   # ★
  "circle":      "\u25CF",   # ●
  "circle-open": "\u25CB",   # ○
  "dot":         "\u2022",   # •
  "square":      "\u25A0",   # ■
  "triangle":    "\u25B2",   # ▲
  "arrow-right": "\u2192",   # →
  "arrow-left":  "\u2190",   # ←
  "arrow-up":    "\u2191",   # ↑
  "arrow-down":  "\u2193",   # ↓
  "ellipsis":    "\u2026",   # …
  "gear":        "\u2699",   # ⚙
  "heart":       "\u2665",   # ♥
  "play":        "\u25B6",   # ▶
  "pause":       "\u23F8",   # ⏸
  "stop":        "\u25A0",
  "lock":        "\u{1F512}",
  "unlock":      "\u{1F513}",
  "folder":      "\u{1F4C1}",
  "file":        "\u{1F4C4}",
  "bell":        "\u{1F514}",
  "rocket":      "\u{1F680}",
  "wrench":      "\u{1F527}",
  "crystal":     "\u{1F52E}",
  "scroll":      "\u{1F4DC}",
  "hamburger":   "\u2630",    # ☰
  "menu":        "\u2630",
  "pencil":      "\u270E",    # ✎
  "edit":        "\u270E",
  "chevron-up":    "\u25B2",  # ▲
  "chevron-down":  "\u25BC",  # ▼
  "chevron-left":  "\u25C0",  # ◀
  "chevron-right": "\u25B6",  # ▶
  "expand":      "\u25BC",
  "collapse":    "\u25B6",
  "search":      "\u{1F50D}", # 🔍
  "trash":       "\u{1F5D1}", # 🗑
  "save":        "\u{1F4BE}", # 💾
  "refresh":     "\u21BB",    # ↻
  "upload":      "\u2B06",    # ⬆
  "download":    "\u2B07",    # ⬇
  "plus":        "\u002B",    # +
  "minus":       "\u002D",    # -
}.toTable

proc firstRune*(s: string, fallback = Rune('?')): Rune =
  for r in s.runes:
    return r
  fallback

proc iconGlyph*(name: string, fallback = Rune('?')): Rune =
  ## Look up a named glyph from the built-in icon library. Returns `fallback`
  ## if the name is unknown. Exposed so other components (e.g. <List>) can
  ## accept `icon="name"` attrs and resolve through the same registry.
  if BuiltinIcons.hasKey(name):
    return firstRune(BuiltinIcons[name], fallback)
  fallback

proc resolveGlyph(node: TtmlNode): Rune =
  if node.attrs.hasKey("glyph") and node.attrs["glyph"].len > 0:
    return firstRune(node.attrs["glyph"])
  if node.attrs.hasKey("name"):
    return iconGlyph(node.attrs["name"])
  Rune('?')

proc newIcon*(node: TtmlNode): Component =
  result = Icon(
    glyph: resolveGlyph(node),
    style: styleFromAttrs(node)
  )

method naturalWidth*(c: Icon, h: int): int {.gcsafe.} =
  ## Cell width of the glyph (1 for ASCII/Latin, 2 for CJK and most emoji).
  ## Needed so <InputBox> slots reserve the correct width for emoji icons.
  result = max(1, c.glyph.cellWidth)

method naturalHeight*(c: Icon, w: int): int {.gcsafe.} = 1

method render*(c: Icon, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  ctx.drawRune(c.rect.x, c.rect.y, c.glyph, c.style)

proc registerIconComponents*(r: Registry) =
  r.registerTag("Icon", newIcon)
