## <Canvas> — pixel buffer rendered via half-block or Braille packing.
##
##   <Canvas width="40" height="20"/>                     half-block (default)
##   <Canvas width="60" height="40" resolution="braille"/>
##
## TTML attrs carry no pixel data; Canvas starts blank and hosts (or
## higher-level components like plots/sparklines) draw into it via
## `setPixel`, `drawRect`, `clear`. Resolution choice trades glyph
## density for scanner-friendliness:
##
##   half     2×1 px / cell via U+2580 ▀ U+2584 ▄ U+2588 █   (crisp, universal)
##   braille  2×4 px / cell via U+2800..28FF                (8× density, needs font)
##
## Attrs:
##   width="N"             pixel width  (required; 0 = empty)
##   height="N"            pixel height (required; 0 = empty)
##   resolution="half"     (default) or "braille"
##   fg/bg/...             style applied to every drawn rune

import std/[strutils, tables, unicode]
import ttml/types, ../runtime

type
  CanvasRes* = enum
    crHalf, crBraille

  Canvas* = ref object of Component
    w*, h*: int              # pixel dimensions
    res*: CanvasRes
    pixels*: seq[bool]
    style*: Style

proc parseRes(s: string): CanvasRes =
  case s.strip.toLowerAscii
  of "braille", "b": crBraille
  else: crHalf

proc parseDim(s: string, default = 0): int =
  try: result = parseInt(s.strip)
  except CatchableError: result = default
  if result < 0: result = 0

proc newCanvas*(node: TtmlNode): Component =
  let w = parseDim(node.attrs.getOrDefault("width", "0"))
  let h = parseDim(node.attrs.getOrDefault("height", "0"))
  let res = parseRes(node.attrs.getOrDefault("resolution", "half"))
  result = Canvas(
    w: w, h: h, res: res,
    pixels: newSeq[bool](w * h),
    style: styleFromAttrs(node)
  )

proc inBounds(c: Canvas, x, y: int): bool =
  x >= 0 and y >= 0 and x < c.w and y < c.h

proc setPixel*(c: Canvas, x, y: int, on: bool) =
  if not c.inBounds(x, y): return
  c.pixels[y * c.w + x] = on

proc getPixel*(c: Canvas, x, y: int): bool =
  if not c.inBounds(x, y): return false
  c.pixels[y * c.w + x]

proc clear*(c: Canvas, on = false) =
  for i in 0 ..< c.pixels.len: c.pixels[i] = on

proc drawRect*(c: Canvas, x, y, w, h: int, on: bool) =
  for py in y ..< y + h:
    for px in x ..< x + w:
      c.setPixel(px, py, on)

proc cellWidth*(c: Canvas): int =
  case c.res
  of crHalf:    c.w
  of crBraille: (c.w + 1) div 2

proc cellHeight*(c: Canvas): int =
  case c.res
  of crHalf:    (c.h + 1) div 2
  of crBraille: (c.h + 3) div 4

proc halfRune(c: Canvas, cx, cy: int): Rune =
  let top = c.getPixel(cx, cy * 2)
  let bot = c.getPixel(cx, cy * 2 + 1)
  if top and bot: Rune(0x2588)
  elif top:       Rune(0x2580)
  elif bot:       Rune(0x2584)
  else:           Rune(' ')

proc brailleRune(c: Canvas, cx, cy: int): Rune =
  # Braille 2×4 block. Bit layout of U+2800 + n:
  #   dot1 (0,0)=bit0  dot4 (1,0)=bit3
  #   dot2 (0,1)=bit1  dot5 (1,1)=bit4
  #   dot3 (0,2)=bit2  dot6 (1,2)=bit5
  #   dot7 (0,3)=bit6  dot8 (1,3)=bit7
  const offsets: array[8, tuple[dx, dy, b: int]] = [
    (0, 0, 0), (0, 1, 1), (0, 2, 2), (0, 3, 6),
    (1, 0, 3), (1, 1, 4), (1, 2, 5), (1, 3, 7)]
  var bits = 0
  for o in offsets:
    if c.getPixel(cx * 2 + o.dx, cy * 4 + o.dy):
      bits = bits or (1 shl o.b)
  Rune(0x2800 + bits)

method render*(c: Canvas, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  if c.w == 0 or c.h == 0: return
  let cw = c.cellWidth
  let ch = c.cellHeight
  for cy in 0 ..< ch:
    if cy >= c.rect.h: break
    for cx in 0 ..< cw:
      if cx >= c.rect.w: break
      let r = case c.res
              of crHalf:    halfRune(c, cx, cy)
              of crBraille: brailleRune(c, cx, cy)
      ctx.drawRune(c.rect.x + cx, c.rect.y + cy, r, c.style)

proc registerCanvasComponents*(r: Registry) =
  r.registerTag("Canvas", newCanvas)
