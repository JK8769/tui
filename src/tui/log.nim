## tui/log — Scrollable log component with auto-tailing.
##
## Usage:
##   var log = newLogComponent(maxLines = 100)
##   log.append("Agent btc_trader started")
##   log.append("Tool call: web_search (230ms)")
##   log.render(canvas)

import ./[component, canvas, colors, theme, events]
import std/[options, osproc, streams, terminal]

type
  LogComponent* = ref object of Component
    lines*: seq[string]
    maxLines*: int
    autoTail*: bool  # When true, always show latest lines
    scrollOffset*: int
    textColor*: TuiColor  # Override text color (colorDefault = use theme base300)
    # Mouse text selection
    selectionStart*: Option[(int, int)]  ## (col, lineIdx) in lines[] coords
    selectionEnd*: Option[(int, int)]
    isSelecting*: bool

proc newLogComponent*(maxLines: int = 200): LogComponent =
  result = LogComponent(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: true,
    isFocusable: false,
    children: @[],
    lines: @[],
    maxLines: maxLines,
    autoTail: true,
    scrollOffset: 0,
    textColor: colorDefault(),
    selectionStart: none((int, int)),
    selectionEnd: none((int, int)),
    isSelecting: false
  )

proc append*(self: LogComponent, line: string) =
  self.lines.add(line)
  # Evict oldest if over limit
  if self.lines.len > self.maxLines:
    self.lines.delete(0)
    if self.scrollOffset > 0:
      dec self.scrollOffset
  self.markDirty()

proc clear*(self: LogComponent) =
  self.lines.setLen(0)
  self.scrollOffset = 0
  self.markDirty()

method render*(self: LogComponent, canvas: var Canvas) =
  if not self.visible: return
  let b = self.bounds
  if b.w <= 0 or b.h <= 0: return

  canvas.pushClip(b.x, b.y, b.w, b.h)

  let visibleLines = b.h
  let totalLines = self.lines.len

  # Compute start index
  var startIdx: int
  if self.autoTail:
    startIdx = max(0, totalLines - visibleLines)
  else:
    startIdx = max(0, min(self.scrollOffset, totalLines - visibleLines))

  let fg = if self.textColor == colorDefault(): activeTheme.base300 else: self.textColor

  # Pre-compute normalized selection bounds in lines[] coordinates
  let hasSelection = self.selectionStart.isSome and self.selectionEnd.isSome and
                     self.selectionStart.get != self.selectionEnd.get
  var normSX, normSY, normEX, normEY: int
  if hasSelection:
    let (sx, sy) = self.selectionStart.get
    let (ex, ey) = self.selectionEnd.get
    if sy < ey or (sy == ey and sx <= ex):
      (normSX, normSY, normEX, normEY) = (sx, sy, ex, ey)
    else:
      (normSX, normSY, normEX, normEY) = (ex, ey, sx, sy)

  for i in 0 ..< visibleLines:
    let lineIdx = startIdx + i
    if lineIdx >= totalLines: break
    let line = self.lines[lineIdx]
    let truncated = if line.len > b.w: line[0 ..< b.w] else: line

    if hasSelection and lineIdx >= normSY and lineIdx <= normEY:
      # Render char-by-char with selection highlight
      for c in 0 ..< truncated.len:
        let isSelected = if lineIdx > normSY and lineIdx < normEY: true
                         elif lineIdx == normSY and lineIdx == normEY: (c >= normSX and c <= normEX)
                         elif lineIdx == normSY: (c >= normSX)
                         elif lineIdx == normEY: (c <= normEX)
                         else: false
        let styles: set[Style] = if isSelected: {styleReverse} else: {}
        discard canvas.drawString(b.x + c, b.y + i, $truncated[c], fg, colorDefault(), styles)
    else:
      discard canvas.drawString(b.x, b.y + i, truncated, fg)

  canvas.popClip()

proc visibleStartIdx(self: LogComponent): int =
  ## Compute the first visible line index (same logic as render).
  let visibleLines = self.bounds.h
  let totalLines = self.lines.len
  if self.autoTail:
    max(0, totalLines - visibleLines)
  else:
    max(0, min(self.scrollOffset, totalLines - visibleLines))

proc getSelection*(self: LogComponent): string =
  if self.selectionStart.isNone or self.selectionEnd.isNone: return ""
  let (sx, sy) = self.selectionStart.get
  let (ex, ey) = self.selectionEnd.get
  # Normalize
  var startX, startY, endX, endY: int
  if sy < ey or (sy == ey and sx <= ex):
    (startX, startY, endX, endY) = (sx, sy, ex, ey)
  else:
    (startX, startY, endX, endY) = (ex, ey, sx, sy)
  var res = ""
  for r in startY .. endY:
    if r < 0 or r >= self.lines.len: continue
    let line = self.lines[r]
    let c1 = if r == startY: startX else: 0
    let c2 = if r == endY: min(endX, line.len - 1) else: line.len - 1
    if c1 <= c2 and c1 < line.len:
      res.add(line[c1 .. c2])
    if r < endY:
      res.add("\n")
  return res

method handleEvent*(self: LogComponent, ev: TuiEvent): bool =
  let b = self.bounds
  if ev.kind == Mouse:
    let mx = ev.x - b.x
    let my = ev.y - b.y
    let inside = mx >= 0 and mx < b.w and my >= 0 and my < b.h

    # Mouse wheel scrolling (wheel events arrive with ev.down=true, button 64/65)
    if ev.button == 64: # Scroll up
      self.autoTail = false
      self.scrollOffset = max(0, self.scrollOffset - 3)
      self.markDirty()
      return true
    elif ev.button == 65: # Scroll down
      self.scrollOffset += 3
      let maxScroll = max(0, self.lines.len - self.bounds.h)
      if self.scrollOffset >= maxScroll:
        self.autoTail = true
        self.scrollOffset = maxScroll
      self.markDirty()
      return true

    # Text selection with left mouse button
    if ev.button == 0 and inside:
      let lineIdx = self.visibleStartIdx() + my
      let col = mx
      if ev.down:
        if ev.motion:
          # Dragging
          if self.isSelecting:
            self.selectionEnd = some((col, lineIdx))
            self.markDirty()
        else:
          # Press — start selection
          self.isSelecting = true
          self.selectionStart = some((col, lineIdx))
          self.selectionEnd = some((col, lineIdx))
          self.markDirty()
      else:
        # Release
        if self.isSelecting:
          if self.selectionStart.get == (col, lineIdx):
            # Single click — clear selection
            self.selectionStart = none((int, int))
            self.selectionEnd = none((int, int))
          else:
            self.selectionEnd = some((col, lineIdx))
          self.isSelecting = false
          self.markDirty()
          # Auto-copy to clipboard
          let text = self.getSelection()
          if text.len > 0:
            try:
              var p = startProcess("pbcopy", options = {poUsePath})
              p.inputStream.write(text)
              p.inputStream.close()
              discard p.waitForExit()
              p.close()
            except: discard
      return true

    # Release outside — end selection
    if not ev.down and self.isSelecting:
      self.isSelecting = false
      self.markDirty()

  return false

method resize*(self: LogComponent, w, h: int) =
  self.bounds.w = w
  self.bounds.h = h
