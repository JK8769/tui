## <QR> — QR code rendered with half-block Unicode (2 modules / cell vertically).
##
##   <QR content="https://example.com"/>
##   <QR content="..." level="H"/>                  high error correction
##   <QR content="..." invert=""/>                  swap for dark terminals
##   <QR content="..." quiet="0"/>                  no quiet zone padding
##
## Attrs:
##   content="..."   required — payload to encode (empty = nothing rendered)
##   level="L|M|Q|H" error correction level (default M)
##   quiet="N"       quiet-zone width in modules (default 4; spec minimum 4)
##   invert=""       flip dark/light polarity (for dark-background terminals)
##   fg/bg/...       standard style attrs applied to every drawn rune
##
## Rendering:
##   Each terminal cell represents 2 QR modules stacked vertically via
##   U+2580 (▀), U+2584 (▄), U+2588 (█) and space. That means a V1 QR
##   (21×21 modules) fits in 21×11 cells (plus any quiet zone).
##
## Encoding is lazy and cached — the first render calls QRgen; re-renders
## reuse the cached `DrawedQRCode`.

import std/[strutils, tables, unicode]
import QRgen
import QRgen/private/Drawing
import QRgen/private/DrawedQRCode/type as drawedType
import ttml/types, ../runtime

type
  QR* = ref object of Component
    content*: string
    level*: QRECLevel
    quiet*: int
    invert*: bool
    style*: Style
    encoded: bool
    code: DrawedQRCode

proc parseLevel(s: string): QRECLevel =
  case s.strip.toUpperAscii
  of "L": qrECL
  of "M": qrECM
  of "Q": qrECQ
  of "H": qrECH
  else: qrECM

proc parseQuiet(s: string): int =
  try: result = parseInt(s.strip)
  except CatchableError: result = 4
  if result < 0: result = 0

proc newQrComp*(node: TtmlNode): Component =
  let content = node.attrs.getOrDefault("content", "")
  let level = parseLevel(node.attrs.getOrDefault("level", "M"))
  let quiet = if node.attrs.hasKey("quiet"): parseQuiet(node.attrs["quiet"])
              else: 4
  result = QR(
    content: content,
    level: level,
    quiet: quiet,
    invert: node.attrs.hasKey("invert"),
    style: styleFromAttrs(node),
    code: drawedType.newDrawedQRCode(1.QRVersion)
  )

proc ensureEncoded(q: QR) =
  if q.encoded or q.content.len == 0: return
  try:
    q.code = newQR(q.content, q.level)
    q.encoded = true
  except CatchableError:
    q.encoded = false  # leave unencoded; render becomes no-op

proc moduleSize*(q: QR): int =
  ## Matrix side length in QR modules (0 if not yet encoded or empty).
  ensureEncoded(q)
  if q.encoded: int(q.code.drawing.size) else: 0

proc cellWidth*(q: QR): int =
  ## Total cells wide including quiet zone.
  let s = q.moduleSize
  if s == 0: 0 else: s + q.quiet * 2

proc cellHeight*(q: QR): int =
  ## Total cells tall (half-block packed, ceil).
  let s = q.moduleSize
  if s == 0: 0 else: (s + q.quiet * 2 + 1) div 2

proc isDarkModule(q: QR, x, y: int): bool =
  ## Module at matrix coords (x,y). Outside the matrix = light (quiet zone).
  if not q.encoded: return false
  let size = int(q.code.drawing.size)
  if x < 0 or y < 0 or x >= size or y >= size: return false
  q.code.drawing[uint8(x), uint8(y)]

method render*(c: QR, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  if c.content.len == 0: return
  ensureEncoded(c)
  if not c.encoded: return
  let size = int(c.code.drawing.size)
  let total = size + c.quiet * 2
  let cellsTall = (total + 1) div 2
  # rune palette: when not inverted, dark module == filled glyph.
  # When inverted, dark module == empty cell (for dark-bg terminals).
  let (rTop, rBot, rBoth, rNone) =
    if c.invert:
      (Rune(0x2584), Rune(0x2580), Rune(' '), Rune(0x2588))
    else:
      (Rune(0x2580), Rune(0x2584), Rune(0x2588), Rune(' '))
  for cy in 0 ..< cellsTall:
    if cy >= c.rect.h: break
    for cx in 0 ..< total:
      if cx >= c.rect.w: break
      let mx  = cx - c.quiet
      let my0 = cy * 2 - c.quiet         # top module
      let my1 = cy * 2 + 1 - c.quiet     # bottom module
      let top = isDarkModule(c, mx, my0)
      let bot = my1 < size + c.quiet and isDarkModule(c, mx, my1)
      let rune =
        if top and bot: rBoth
        elif top:       rTop
        elif bot:       rBot
        else:           rNone
      ctx.drawRune(c.rect.x + cx, c.rect.y + cy, rune, c.style)

proc registerQrComponents*(r: Registry) =
  r.registerTag("QR", newQrComp)
