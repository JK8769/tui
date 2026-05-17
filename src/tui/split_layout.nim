import ./[component, canvas, events, colors, runes, pane]
import terminal, unicode

type
  SplitOrientation* = enum
    Horizontal, Vertical

  SplitLayout* = ref object of Component
    orientation*: SplitOrientation
    ratio*: float # 0.0 to 1.0 (e.g. 0.5 for half)
    childA*: Component
    childB*: Component
    showSeparator*: bool
    hideChildB*: bool
    isResizing*: bool
    isHoveringSeparator*: bool
    # Toggle Button Support
    toggleIcon*: string
    onToggle*: proc() {.closure, gcsafe.}

proc newSplitLayout*(x, y, w, h: int, orientation: SplitOrientation = Horizontal, ratio: float = 0.5): SplitLayout =
  result = SplitLayout(
    bounds: Rect(x: x, y: y, w: w, h: h),
    visible: true,
    isFocusable: true,
    children: @[],
    orientation: orientation,
    ratio: ratio,
    showSeparator: true,
    hideChildB: false,
    isResizing: false,
    toggleIcon: "",
    onToggle: nil
  )

method render*(self: SplitLayout, canvas: var Canvas) =
  if not self.visible: return

  if self.childA != nil:
    self.childA.render(canvas)

  if not self.hideChildB and self.childB != nil:
    self.childB.render(canvas)

  # Draw Separator
  if self.showSeparator and not self.hideChildB:
    let isHilighted = self.isResizing or self.isHoveringSeparator
    let style = if isHilighted: {styleBright} else: {styleDim}
    let color = if isHilighted: colorCyan() else: colorDefault()

    if self.orientation == Horizontal:
      let splitPoint = (self.bounds.w.float * self.ratio).int
      let sx = self.bounds.x + splitPoint
      for i in 1 ..< self.bounds.h - 1:
        discard canvas.drawString(sx, self.bounds.y + i, "│", color, colorDefault(), style)

      # Junctions
      discard canvas.drawString(sx, self.bounds.y, "┬", color, colorDefault(), style)
      discard canvas.drawString(sx, self.bounds.y + self.bounds.h - 1, "┴", color, colorDefault(), style)
    else:
      let splitPoint = (self.bounds.h.float * self.ratio).int
      let sy = self.bounds.y + splitPoint
      for i in 1 ..< self.bounds.w - 1:
        discard canvas.drawString(self.bounds.x + i, sy, "─", color, colorDefault(), style)

      # Junctions
      discard canvas.drawString(self.bounds.x, sy, "├", color, colorDefault(), style)
      discard canvas.drawString(self.bounds.x + self.bounds.w - 1, sy, "┤", color, colorDefault(), style)

  # Draw Toggle Button (Centered on Top)
  if self.toggleIcon.len > 0:
      let center = self.bounds.x + (self.bounds.w.float * self.ratio).int
      let w = self.toggleIcon.toRunes.width.int
      let fx = center - (w div 2)
      discard canvas.drawString(fx, self.bounds.y, self.toggleIcon, colorGreen(), colorDefault(), {styleBright})


method clearFocus*(self: SplitLayout) {.gcsafe.} =
  procCall component.Component(self).clearFocus()
  if self.childA != nil: self.childA.clearFocus()
  if self.childB != nil: self.childB.clearFocus()

method handleEvent*(self: SplitLayout, ev: TuiEvent): bool =
  if not self.visible: return false

  # Handle Mouse Focus & Resizing
  if ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1

    # 0. Toggle Button Hit Test
    if ev.down and self.toggleIcon.len > 0 and self.onToggle != nil:
        if my == self.bounds.y:
            let center = self.bounds.x + (self.bounds.w.float * self.ratio).int
            let runes = self.toggleIcon.toRunes
            let w = runes.width.int
            let bx = center - (w div 2)
            if mx >= bx and mx < bx + w:
                self.onToggle()
                return true

    # 1. Resizing Logic (Motion)
    if self.isResizing and not self.hideChildB:
      if not ev.down: # Mouse Up stops resizing
        self.isResizing = false
        self.resize(self.bounds.w, self.bounds.h) # Final sync
        return true

      # Update ratio while dragging
      if self.orientation == Horizontal:
        let newRatio = clamp(mx.float / self.bounds.w.float, 0.1, 0.9)
        if newRatio != self.ratio:
          self.ratio = newRatio
          self.resize(self.bounds.w, self.bounds.h)
      else:
        let newRatio = clamp(my.float / self.bounds.h.float, 0.1, 0.9)
        if newRatio != self.ratio:
          self.ratio = newRatio
          self.resize(self.bounds.w, self.bounds.h)
      return true

    # 2. Hover & Start Resizing
    if self.showSeparator and not self.hideChildB:
      let splitPoint = if self.orientation == Horizontal:
                         (self.bounds.w.float * self.ratio).int
                       else:
                         (self.bounds.h.float * self.ratio).int

      let onSeparator = if self.orientation == Horizontal:
                          mx == self.bounds.x + splitPoint
                        else:
                          my == self.bounds.y + splitPoint

      let wasHovering = self.isHoveringSeparator
      self.isHoveringSeparator = onSeparator

      if ev.down and onSeparator:
        self.isResizing = true
        return true

      if wasHovering != self.isHoveringSeparator:
          return true

    # 3. Check if ANY child is already capturing
    if self.childA != nil and self.childA.isCapturingMouse():
       return self.childA.handleEvent(ev)
    if not self.hideChildB and self.childB != nil and self.childB.isCapturingMouse():
       return self.childB.handleEvent(ev)

    # 4. Focus logic on INITIAL press
    if ev.down:
      if self.childA != nil and self.childA.bounds.contains(mx, my):
        if self.childA.isFocusable:
          if self.childB != nil: self.childB.clearFocus()
          self.childA.isFocused = true
        return self.childA.handleEvent(ev)
      elif not self.hideChildB and self.childB != nil and self.childB.bounds.contains(mx, my):
        if self.childB.isFocusable:
          if self.childA != nil: self.childA.clearFocus()
          self.childB.isFocused = true
        return self.childB.handleEvent(ev)

  # Priority to focused child
  if self.childA != nil and self.childA.isFocused:
    if self.childA.handleEvent(ev): return true
  if self.childB != nil and self.childB.isFocused:
    if self.childB.handleEvent(ev): return true

  # Fallback: try both
  if self.childA != nil and not self.childA.isFocused and self.childA.handleEvent(ev): return true
  if self.childB != nil and not self.childB.isFocused and self.childB.handleEvent(ev): return true

  return false

method getCursor*(self: SplitLayout): (int, int) =
  if self.childA != nil:
    let res = self.childA.getCursor()
    if res != (-1, -1): return res
  if self.childB != nil:
    let res = self.childB.getCursor()
    if res != (-1, -1): return res
  return (-1, -1)

method resize*(self: SplitLayout, w, h: int) =
  procCall component.Component(self).resize(w, h)

  if self.orientation == Horizontal:
    let splitPoint = if self.hideChildB: w else: (w.float * self.ratio).int
    if self.childA != nil:
      self.childA.bounds.x = self.bounds.x
      self.childA.bounds.y = self.bounds.y
      let childW = if self.hideChildB: w else: splitPoint + 1
      self.childA.resize(childW, h)
      if self.childA of Pane:
        Pane(self.childA).showRight = self.hideChildB

    if not self.hideChildB and self.childB != nil:
      let startX = self.bounds.x + splitPoint
      let wB = w - splitPoint
      self.childB.bounds.x = startX
      self.childB.bounds.y = self.bounds.y
      self.childB.resize(wB, h)
      if self.childB of Pane:
         Pane(self.childB).showLeft = false
  else:
    let splitPoint = if self.hideChildB: h else: (h.float * self.ratio).int
    if self.childA != nil:
      self.childA.bounds.x = self.bounds.x
      self.childA.bounds.y = self.bounds.y
      let childH = if self.hideChildB: h else: splitPoint + 1
      self.childA.resize(w, childH)
      if self.childA of Pane:
        Pane(self.childA).showBottom = self.hideChildB

    if not self.hideChildB and self.childB != nil:
      let startY = self.bounds.y + splitPoint
      let hB = h - splitPoint
      self.childB.bounds.x = self.bounds.x
      self.childB.bounds.y = startY
      self.childB.resize(w, hB)
      if self.childB of Pane:
        Pane(self.childB).showTop = false
