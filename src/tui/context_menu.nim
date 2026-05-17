## tui/context_menu — Floating context menu component.
##
## Renders a bordered popup at an absolute screen position.
## Captures all events when visible; dismisses on click-outside or Escape.
##
## Usage:
##   var menu = newContextMenu()
##   menu.show(x, y, @["Close", "---", "Pin to dock"])
##   menu.onSelect = proc(item: string) = echo item

import ./[component, canvas, events, colors, theme, terms]
import unicode, terminal

const MenuSeparator* = "---"

type
  ContextMenu* = ref object of Component
    items*: seq[string]
    hoverIdx*: int
    fixedFirstRow*: bool  ## First row is display-only (not selectable/hoverable)
    nonSelectable*: seq[int]  ## Additional non-selectable indices (e.g. headers)
    onSelect*: proc(item: string) {.closure, gcsafe.}
    onDismiss*: proc() {.closure, gcsafe.}

proc newContextMenu*(): ContextMenu =
  result = ContextMenu(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: false,
    isFocusable: true,
    children: @[],
    items: @[],
    hoverIdx: -1,
    onSelect: nil,
    onDismiss: nil
  )

proc isSkipped(self: ContextMenu, idx: int): bool =
  ## Index is not hoverable: separator, fixed first row, or explicit nonSelectable.
  if idx < 0 or idx >= self.items.len: return true
  if self.items[idx] == MenuSeparator: return true
  if self.fixedFirstRow and idx == 0: return true
  if idx in self.nonSelectable: return true
  return false

proc show*(self: ContextMenu, x, y: int, items: seq[string], initialIdx: int = -1) =
  self.items = items
  if initialIdx >= 0 and not self.isSkipped(initialIdx):
    self.hoverIdx = initialIdx
  else:
    self.hoverIdx = 0
    while self.hoverIdx < items.len and self.isSkipped(self.hoverIdx):
      inc self.hoverIdx
  if self.hoverIdx >= items.len: self.hoverIdx = -1
  # Compute width from longest item + padding
  var maxW = 0
  for item in items:
    if item != MenuSeparator:
      let w = item.runeLen
      if w > maxW: maxW = w
  let menuW = maxW + 5  # 2 border + 2 left (● indicator + pad) + 1 right pad
  let menuH = items.len + 2  # 2 border
  self.bounds = Rect(x: x, y: y, w: menuW, h: menuH)
  self.visible = true
  self.markDirty()

proc dismiss*(self: ContextMenu) =
  self.visible = false
  self.items = @[]
  self.hoverIdx = -1
  if self.onDismiss != nil:
    self.onDismiss()
  self.markDirty()

method render*(self: ContextMenu, canvas: var Canvas) =
  if not self.visible or self.items.len == 0: return
  let b = self.bounds
  let borderColor = activeTheme.borderFocused
  let noBg = colorDefault()

  # Draw rounded border (no bg color — transparent behind rounded corners)
  let h_sym = "─".toRunes[0]
  let v_sym = "│".toRunes[0]
  canvas.drawChar(b.x, b.y, "╭".toRunes[0], borderColor, noBg, {styleBright})
  canvas.drawChar(b.x + b.w - 1, b.y, "╮".toRunes[0], borderColor, noBg, {styleBright})
  canvas.drawChar(b.x, b.y + b.h - 1, "╰".toRunes[0], borderColor, noBg, {styleBright})
  canvas.drawChar(b.x + b.w - 1, b.y + b.h - 1, "╯".toRunes[0], borderColor, noBg, {styleBright})
  for i in 1 ..< b.w - 1:
    canvas.drawChar(b.x + i, b.y, h_sym, borderColor, noBg, {styleBright})
    canvas.drawChar(b.x + i, b.y + b.h - 1, h_sym, borderColor, noBg, {styleBright})
  for i in 1 ..< b.h - 1:
    canvas.drawChar(b.x, b.y + i, v_sym, borderColor, noBg, {styleBright})
    canvas.drawChar(b.x + b.w - 1, b.y + i, v_sym, borderColor, noBg, {styleBright})

  # Draw items
  for i, item in self.items:
    let iy = b.y + 1 + i
    if item == MenuSeparator:
      # Horizontal line
      for dx in 1 ..< b.w - 1:
        discard canvas.drawString(b.x + dx, iy, "─", activeTheme.borderDefault, noBg, {styleDim})
    else:
      let isHover = i == self.hoverIdx
      let fg = if isHover: activeTheme.primaryContent else: activeTheme.baseContent
      # Clear row
      for dx in 1 ..< b.w - 1:
        discard canvas.drawString(b.x + dx, iy, " ", noBg, noBg)
      # Hover indicator
      if isHover:
        discard canvas.drawString(b.x + 1, iy, "●", fg, noBg, {styleBright})
        discard canvas.drawString(b.x + 3, iy, item, fg, noBg, {styleBright})
      else:
        discard canvas.drawString(b.x + 3, iy, item, fg, noBg)

method handleEvent*(self: ContextMenu, ev: TuiEvent): bool =
  if not self.visible: return false

  # Escape = dismiss
  if ev.kind == Esc and ev.esq == EscKey:
    self.dismiss()
    return true

  if ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1
    let b = self.bounds

    # Inside menu?
    if mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h:
      let row = my - b.y - 1  # -1 for top border
      if row >= 0 and not self.isSkipped(row):
        self.hoverIdx = row
        if ev.down and ev.button == 0:  # left click
          let item = self.items[row]
          self.dismiss()
          if self.onSelect != nil:
            self.onSelect(item)
          return true
      else:
        # Click on non-selectable row (header, first row) = dismiss
        if ev.down and ev.button == 0:
          self.dismiss()
          return true
      self.markDirty()
      return true  # Capture all mouse inside menu
    else:
      # Click outside = dismiss
      if ev.down:
        self.dismiss()
        return true
      return true  # Capture mouse motion outside too while open

  # Keyboard navigation
  if ev.kind == Esc:
    case ev.esq
    of Up:
      var idx = self.hoverIdx - 1
      while idx >= 0 and self.isSkipped(idx): dec idx
      if idx >= 0: self.hoverIdx = idx
      self.markDirty()
      return true
    of Down:
      var idx = self.hoverIdx + 1
      while idx < self.items.len and self.isSkipped(idx): inc idx
      if idx < self.items.len: self.hoverIdx = idx
      self.markDirty()
      return true
    else: discard

  if ev.kind == Key:
    if ev.str == $'\r' and self.hoverIdx >= 0 and self.hoverIdx < self.items.len:
      let item = self.items[self.hoverIdx]
      self.dismiss()
      if self.onSelect != nil:
        self.onSelect(item)
      return true
    return true  # Swallow other keys while open

  return true  # Swallow everything while menu is open
