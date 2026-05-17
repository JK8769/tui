import terminal, unicode, strutils
import ./canvas, ./runes, ./terms, ./component, ./colors

type
  TuiEngine* = ref object
    width*, height*: int
    current*, previous*: Canvas
    overlays*: seq[Component]  ## Rendered on top of root, in order
    buf: string  ## Reusable output buffer to avoid allocations

proc newTuiEngine*(w, h: int): TuiEngine =
  TuiEngine(
    width: w,
    height: h,
    current: newCanvas(w, h),
    previous: newCanvas(w, h),
    overlays: @[],
    buf: newStringOfCap(w * h * 4)
  )

proc resize*(self: TuiEngine, w, h: int) =
  self.width = w
  self.height = h
  self.current = newCanvas(w, h)
  self.previous = newCanvas(w, h)

  # Force full redraw: Poison 'previous' so it differs from 'current'
  for r in 0 ..< h:
    for c in 0 ..< w:
      self.previous.grid[r][c].fg = colorStandard(31) # Sentinel (Red)

proc addInt(buf: var string, n: int) {.inline.} =
  ## Fast int-to-string append without allocation
  if n < 0:
    buf.add('-')
    buf.addInt(-n)
    return
  if n >= 10:
    buf.addInt(n div 10)
  buf.add(char(ord('0') + n mod 10))

proc addStyled(buf: var string, styles: set[Style], bg, fg: TuiColor, text: string) {.inline.} =
  buf.add("\e[0")
  let styleStr = stylesToAnsi(styles)
  if styleStr.len > 0:
    buf.add(';')
    buf.add(styleStr)
  buf.add(';')
  buf.add(fg.ansi(false))
  buf.add(';')
  buf.add(bg.ansi(true))
  buf.add('m')
  buf.add(text)

proc addCursorMove(buf: var string, y, x: int) {.inline.} =
  buf.add("\e[")
  buf.addInt(y)
  buf.add(';')
  buf.addInt(x)
  buf.add('H')

proc addRune(buf: var string, r: Rune) {.inline.} =
  ## Append a Rune's UTF-8 bytes directly without allocating a string.
  let v = r.int32
  if v <= 0x7F:
    buf.add(chr(v))
  elif v <= 0x7FF:
    buf.add(chr(0xC0 or (v shr 6)))
    buf.add(chr(0x80 or (v and 0x3F)))
  elif v <= 0xFFFF:
    buf.add(chr(0xE0 or (v shr 12)))
    buf.add(chr(0x80 or ((v shr 6) and 0x3F)))
    buf.add(chr(0x80 or (v and 0x3F)))
  else:
    buf.add(chr(0xF0 or (v shr 18)))
    buf.add(chr(0x80 or ((v shr 12) and 0x3F)))
    buf.add(chr(0x80 or ((v shr 6) and 0x3F)))
    buf.add(chr(0x80 or (v and 0x3F)))

proc reconcile*(self: TuiEngine) =
  ## Diff the current canvas against the previous one and update the terminal.
  self.buf.setLen(0)

  for y in 0 ..< self.height:
    let curRow = addr self.current.grid[y]
    let prevRow = addr self.previous.grid[y]
    var x = 0
    while x < self.width:
      let curr = curRow[][x]
      let prev = prevRow[][x]

      if curr.isPlaceholder:
        x += 1
        continue

      if curr != prev:
        self.buf.addCursorMove(y + 1, x + 1)

        # Emit style prefix for this segment
        let segStyles = curr.styles
        let segFg = curr.fg
        let segBg = curr.bg
        self.buf.addStyled(segStyles, segBg, segFg, "")

        # Accumulate contiguous changed cells with same styles — append runes directly
        while x < self.width:
          let c = curRow[][x]
          let p = prevRow[][x]
          if c == p or c.styles != segStyles or c.fg != segFg or c.bg != segBg or (x > 0 and c.isPlaceholder):
            break
          self.buf.addRune(c.c)
          x += 1
      else:
        x += 1

  # Graphics Overlay Pass
  for op in self.current.graphics:
    self.buf.addCursorMove(op.y + 1, op.x + 1)
    self.buf.add(op.data)

  # Reset styles at end
  if self.buf.len > 0:
    self.buf.add("\e[0m")
    stdout.write(self.buf)
    stdout.flushFile()

  # Swap buffers
  swap(self.current, self.previous)

proc render*(self: TuiEngine, root: Component) =
  self.current.clear()
  root.render(self.current)
  # Overlays render on top (popups, menus, tooltips)
  for overlay in self.overlays:
    if overlay.visible:
      overlay.render(self.current)
  self.reconcile()
