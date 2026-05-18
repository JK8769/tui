## <Rule> — horizontal or vertical line across the component's rect.
##
##   <Rule/>                          horizontal, spans rect.w
##   <Rule dir="vertical"/>           vertical, spans rect.h
##   <Rule char="═"/>                 custom glyph (first rune used)
##
## Styling attrs: fg, bg, bold, italic, underline, reverse.
## Default glyph: U+2500 `─` horizontal, U+2502 `│` vertical.

import std/[strutils, tables, unicode]
import ttml/types, ../runtime

type
  RuleDir* = enum
    rdHorizontal, rdVertical

  Rule* = ref object of Component
    dir*: RuleDir
    ch*: Rune
    style*: Style

proc parseDir(s: string): RuleDir =
  case s.strip.toLowerAscii
  of "vertical", "v", "col", "column": rdVertical
  else: rdHorizontal

proc newRule*(node: TtmlNode): Component =
  var dir = rdHorizontal
  if node.attrs.hasKey("dir"):
    dir = parseDir(node.attrs["dir"])
  var ch = if dir == rdHorizontal: Rune(0x2500) else: Rune(0x2502)
  if node.attrs.hasKey("char") and node.attrs["char"].len > 0:
    for r in node.attrs["char"].runes:
      ch = r
      break
  result = Rule(dir: dir, ch: ch, style: styleFromAttrs(node))

method render*(c: Rule, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  case c.dir
  of rdHorizontal:
    for i in 0 ..< c.rect.w:
      ctx.drawRune(c.rect.x + i, c.rect.y, c.ch, c.style)
  of rdVertical:
    for i in 0 ..< c.rect.h:
      ctx.drawRune(c.rect.x, c.rect.y + i, c.ch, c.style)

proc registerRuleComponents*(r: Registry) =
  r.registerTag("Rule", newRule)
