## <Spinner> — client-animated activity indicator.
##
##   <Spinner/>                   default braille pattern, ~12 FPS, always active
##   <Spinner active=""/>         same; the empty value is the "on" sentinel
##   <Spinner frames="…"/>        custom glyph cycle (each rune is one frame)
##   <Spinner fps="20"/>          frame-rate override (default 12)
##
## The spinner advances its own frame from `evTick(dt)` events the host
## dispatches each render pass. No daemon round-trip — the host emits
## a single TTML mount with `<Spinner active=""/>` and the client side
## animates locally. To hide it again the host clears the `active`
## attribute (via applyUpdate) and the next render skips the glyph.
##
## Styling attrs: fg, bg, bold, italic, underline, reverse.

import std/[strutils, tables, unicode]
import ttml/types, ../runtime, ../widths

const DefaultFrames = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
const DefaultFps = 12.0

type
  Spinner* = ref object of Component
    frames*: seq[Rune]    ## one glyph per frame
    framePeriod*: float   ## seconds between advances
    accum: float          ## time since last advance
    idx: int              ## current frame index
    active*: bool         ## false → render nothing (preserves layout slot)
    style*: Style

proc parseFrames(s: string): seq[Rune] =
  for r in s.runes: result.add r
  if result.len == 0:
    for r in DefaultFrames.runes: result.add r

proc parseFps(s: string): float =
  try:
    let v = parseFloat(s)
    if v > 0.1 and v < 240: return v
  except CatchableError: discard
  DefaultFps

proc newSpinner*(node: TtmlNode): Component =
  let frames = if node.attrs.hasKey("frames"):
                 parseFrames(node.attrs["frames"])
               else: parseFrames(DefaultFrames)
  let fps = if node.attrs.hasKey("fps"):
              parseFps(node.attrs["fps"])
            else: DefaultFps
  # `active=""` (or any value) means on. Element absent ⇒ off, but in
  # that case the daemon just doesn't emit the <Spinner/> at all.
  let active = not node.attrs.hasKey("inactive")
  result = Spinner(
    frames: frames,
    framePeriod: 1.0 / fps,
    accum: 0.0,
    idx: 0,
    active: active,
    style: styleFromAttrs(node)
  )

method naturalWidth*(c: Spinner, h: int): int {.gcsafe.} =
  ## Cell width of the current frame glyph. The spinner reserves the
  ## same slot whether or not it's currently visible (`active`) so the
  ## host's layout doesn't shift when the spinner toggles on/off.
  if c.frames.len == 0: return 1
  max(1, c.frames[c.idx mod c.frames.len].cellWidth)

method naturalHeight*(c: Spinner, w: int): int {.gcsafe.} = 1

method render*(c: Spinner, ctx: RuntimeCtx) {.gcsafe.} =
  if not c.active or ctx.drawRune == nil: return
  if c.frames.len == 0: return
  ctx.drawRune(c.rect.x, c.rect.y, c.frames[c.idx mod c.frames.len], c.style)

method handleEvent*(c: Spinner, ev: Event): bool {.gcsafe.} =
  ## Returns true when the frame advanced — the host (TtmlWidget) treats
  ## that as a redraw signal.
  if not c.active: return false
  if ev.kind != evTick: return false
  c.accum += ev.dt
  if c.accum < c.framePeriod: return false
  while c.accum >= c.framePeriod:
    c.accum -= c.framePeriod
    inc c.idx
  return true

proc registerSpinnerComponents*(r: Registry) =
  r.registerTag("Spinner", newSpinner)
