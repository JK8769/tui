## <Image> — declarative image reference.
##
##   <Image src="/path/to/foo.png"/>
##   <Image src="logo.png" fit="contain" w="20" h="10"/>
##
## Attrs:
##   src="..."          path to the image file (filesystem path, not a URL)
##   fit="fill|contain|cover"   box-fit semantics (default: fill)
##   w="N" h="N"        explicit cell dimensions (default: use rect bounds)
##   alt="..."          text fallback shown when no graphics backend is available
##   fg/bg/...          style applied to the fallback text
##
## This primitive only carries markup and a fallback. Actual pixel rendering
## (Kitty, Sixel, iTerm inline) requires a graphics-capable backend and is
## currently host-provided — hosts that want real rasterization should
## intercept `<Image>` nodes in their Registry or subclass this component.
## When no graphics backend is wired, the fallback draws an `[ alt ]`-style
## label centered in the box so layout isn't broken by missing media.

import std/[strutils, tables]
import ttml/types, ../runtime

type
  ImageFit* = enum
    ifFill, ifContain, ifCover

  Image* = ref object of Component
    src*: string
    alt*: string
    fit*: ImageFit
    width*, height*: int   ## 0 means "use rect bounds"
    style*: Style

proc parseFit(s: string): ImageFit =
  case s.strip.toLowerAscii
  of "contain": ifContain
  of "cover":   ifCover
  else:         ifFill

proc parseDim(s: string): int =
  try: max(0, parseInt(s.strip))
  except CatchableError: 0

proc newImage*(node: TtmlNode): Component =
  result = Image(
    src: node.attrs.getOrDefault("src", ""),
    alt: node.attrs.getOrDefault("alt", ""),
    fit: parseFit(node.attrs.getOrDefault("fit", "")),
    width:  parseDim(node.attrs.getOrDefault("w", "0")),
    height: parseDim(node.attrs.getOrDefault("h", "0")),
    style: styleFromAttrs(node),
  )

proc effectiveSize*(img: Image): (int, int) =
  ## Resolve declared w/h against rect bounds; declared dims win.
  let w = if img.width  > 0: img.width  else: img.rect.w
  let h = if img.height > 0: img.height else: img.rect.h
  (w, h)

method render*(c: Image, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawString == nil: return
  let (w, h) = c.effectiveSize()
  if w <= 0 or h <= 0: return
  let label =
    if c.alt.len > 0: "[ " & c.alt & " ]"
    elif c.src.len > 0: "[ " & c.src & " ]"
    else: "[ image ]"
  let labelLen = label.len
  let x = c.rect.x + max(0, (w - labelLen) div 2)
  let y = c.rect.y + h div 2
  if labelLen <= w:
    ctx.drawString(x, y, label, c.style)

proc registerImageComponents*(r: Registry) =
  r.registerTag("Image", newImage)
