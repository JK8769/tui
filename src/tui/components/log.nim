## <Log> — append-only streaming log.
##
##   <Log max="100"/>
##
## Attrs:
##   max="N"        max lines retained; older lines scroll off (default 200)
##   fg/bg/...      default style for every line
##
## Runtime:
##   l.append("request received")
##   l.append(@["line a", "line b"])
##   l.clear()
##
## Rendering is bottom-aligned: the most recent line touches the bottom of
## the rect, older lines fill upward until the rect is full. Lines longer
## than `rect.w` are truncated (by rune count). No wrapping — one entry
## is one row.

import std/[strutils, unicode, tables]
import ttml/types, ../runtime

const DefaultMaxLines* = 200

type
  Log* = ref object of Component
    lines*: seq[string]
    maxLines*: int
    style*: Style

proc newLog*(node: TtmlNode): Component =
  var maxL = DefaultMaxLines
  if node.attrs.hasKey("max"):
    try: maxL = max(1, parseInt(node.attrs["max"].strip))
    except CatchableError: maxL = DefaultMaxLines
  result = Log(
    lines: @[],
    maxLines: maxL,
    style: styleFromAttrs(node)
  )

proc append*(l: Log, line: string) =
  l.lines.add line
  if l.lines.len > l.maxLines:
    let drop = l.lines.len - l.maxLines
    l.lines = l.lines[drop .. ^1]

proc append*(l: Log, lines: openArray[string]) =
  for ln in lines: l.append(ln)

proc clear*(l: Log) = l.lines = @[]

proc lineCount*(l: Log): int = l.lines.len

proc runeLen(s: string): int =
  for _ in s.runes: inc result

method render*(c: Log, ctx: RuntimeCtx) {.gcsafe.} =
  if c.lines.len == 0 or c.rect.h <= 0 or c.rect.w <= 0: return
  if ctx.drawString == nil: return
  # Bottom-aligned: show the tail that fits in rect.h.
  let startIdx = max(0, c.lines.len - c.rect.h)
  let visible = c.lines.len - startIdx
  var y = c.rect.y + max(0, c.rect.h - visible)
  for i in startIdx ..< c.lines.len:
    if y >= c.rect.y + c.rect.h: break
    var line = c.lines[i]
    if line.runeLen > c.rect.w:
      var acc = ""
      var n = 0
      for r in line.runes:
        if n >= c.rect.w: break
        acc.add $r
        inc n
      line = acc
    ctx.drawString(c.rect.x, y, line, c.style)
    inc y

method naturalHeight*(c: Log, w: int): int {.gcsafe.} =
  ## Number of lines we'd ideally show — capped at maxLines so the height
  ## reflects retention policy, not raw history length. Floors at 1 so an
  ## empty log still claims a slot when content-sized.
  max(1, min(c.lines.len, c.maxLines))

proc registerLogComponents*(r: Registry) =
  r.registerTag("Log", newLog)
