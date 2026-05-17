## tui/select_list — Selectable list component (horizontal or vertical).
##
## Supports arrow key navigation, mouse hover/click, Enter to confirm.
##
## Usage:
##   var sl = newSelectList(items = @["shell", "settings", "code"])
##   sl.onSelect = proc(item: string) = echo "Selected: ", item
##   # Horizontal (default): items laid out side-by-side
##   # Vertical: items stacked, one per row

import ./[component, canvas, events, colors, theme, terms]
import unicode, terminal

const Separator* = "---"  ## Magic item that renders as a visual divider

type
  ListOrientation* = enum
    ListHorizontal, ListVertical

  SelectList* = ref object of Component
    items*: seq[string]
    icons*: seq[string]       ## Icons before item text (e.g. "⚙" for settings), empty = no icon
    indicators*: seq[string]  ## Status dots below items (● ○ ⋮), empty = no dot
    selectedIdx*: int       # Keyboard-selected index (-1 = none)
    hoverIdx*: int          # Mouse-hover index (-1 = none)
    orientation*: ListOrientation
    spacing*: int           # Gap between items (horizontal mode)
    centered*: bool         # Center the list within bounds
    label*: string          # Optional label above items
    onSelect*: proc(item: string) {.closure, gcsafe.}
    onCtrlSelect*: proc(item: string) {.closure, gcsafe.}  ## Ctrl+click — open in background
    onRightClick*: proc(item: string, idx: int, x, y: int) {.closure, gcsafe.}  ## Right-click context menu callback

proc isSeparator*(item: string): bool = item == Separator

proc newSelectList*(items: seq[string] = @[], orientation: ListOrientation = ListHorizontal): SelectList =
  result = SelectList(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: true,
    isFocusable: true,
    children: @[],
    items: items,
    icons: @[],
    indicators: @[],
    selectedIdx: -1,
    hoverIdx: -1,
    orientation: orientation,
    spacing: 4,
    centered: true,
    label: "",
    onSelect: nil,
    onRightClick: nil
  )

proc activeIdx*(self: SelectList): int =
  ## The visually active index: hover takes priority over keyboard selection.
  if self.hoverIdx >= 0: self.hoverIdx else: self.selectedIdx

proc totalWidth(self: SelectList): int =
  ## Total visual width of all items + spacing (horizontal mode).
  ## Always reserves indicator space (2 chars) so items don't shift.
  for i, item in self.items:
    if item.isSeparator:
      result += 3  # " │ "
    else:
      if self.icons.len > 0:
        if i < self.icons.len and self.icons[i].len > 0:
          result += self.icons[i].toRunes.len + 1  # icon + space
        else:
          result += 2  # blank reservation
      result += item.runeLen
      if self.indicators.len > 0:
        result += 2  # " ●" or " " (space + indicator after text)
      if i < self.items.len - 1 and not self.items[i + 1].isSeparator:
        result += self.spacing

method render*(self: SelectList, canvas: var Canvas) =
  if not self.visible or self.items.len == 0: return
  let b = self.bounds
  canvas.pushClip(b.x, b.y, b.w, b.h)

  let active = self.activeIdx

  var startY = b.y
  # Draw label
  if self.label.len > 0:
    if self.centered:
      let lx = b.x + (b.w - self.label.runeLen) div 2
      discard canvas.drawString(lx, startY, self.label, colorWhite(), colorDefault(), {styleDim})
    else:
      discard canvas.drawString(b.x, startY, self.label, colorWhite(), colorDefault(), {styleDim})
    startY += 2

  if self.orientation == ListHorizontal:
    let tw = self.totalWidth()
    var cx = if self.centered: b.x + (b.w - tw) div 2 else: b.x

    for idx, item in self.items:
      if item.isSeparator:
        cx += canvas.drawString(cx, startY, " │ ", activeTheme.borderDefault, colorDefault(), {styleDim})
        continue
      # Icon before item text
      if self.icons.len > 0:
        if idx < self.icons.len and self.icons[idx].len > 0:
          cx += canvas.drawString(cx, startY, self.icons[idx], activeTheme.baseContent)
          cx += canvas.drawString(cx, startY, " ", colorDefault())
        else:
          cx += 2  # blank reservation
      let isActive = idx == active
      let style = if isActive: {styleBright, styleUnderscore} else: {styleUnderscore}
      let color = if isActive: activeTheme.success else: activeTheme.borderDefault
      cx += canvas.drawString(cx, startY, item, color, colorDefault(), style)
      # Indicator after item text
      if self.indicators.len > 0:
        cx += canvas.drawString(cx, startY, " ", colorDefault())
        if idx < self.indicators.len and self.indicators[idx].len > 0:
          cx += canvas.drawString(cx, startY, self.indicators[idx], activeTheme.baseContent, colorDefault(), {styleDim})
        else:
          cx += 1  # blank reservation
      if idx < self.items.len - 1 and not self.items[idx + 1].isSeparator:
        cx += self.spacing
  else:
    # Vertical
    var row = 0
    for idx, item in self.items:
      if startY + row >= b.y + b.h: break
      if item.isSeparator:
        let sepW = min(b.w, 20)
        let sx = if self.centered: b.x + (b.w - sepW) div 2 else: b.x
        for dx in 0 ..< sepW:
          discard canvas.drawString(sx + dx, startY + row, "─", activeTheme.borderDefault, colorDefault(), {styleDim})
        row += 1
        continue
      let isActive = idx == active
      let style = if isActive: {styleBright} else: {}
      let color = if isActive: activeTheme.success else: activeTheme.baseContent
      let prefix = if isActive: "> " else: "  "
      let icon = if idx < self.icons.len and self.icons[idx].len > 0: self.icons[idx] & " " else: ""
      let display = prefix & icon & item
      let displayLen = display.toRunes.len
      let ix = if self.centered: b.x + (b.w - displayLen) div 2 else: b.x
      discard canvas.drawString(ix, startY + row, display, color, colorDefault(), style)
      row += 1

  canvas.popClip()

method handleEvent*(self: SelectList, ev: TuiEvent): bool =
  if not self.visible or self.items.len == 0: return false

  # Helper: find next/prev non-separator index
  proc nextSelectable(start, dir: int): int =
    var i = start
    for _ in 0 ..< self.items.len:
      i += dir
      if i < 0: i = self.items.len - 1
      elif i >= self.items.len: i = 0
      if not self.items[i].isSeparator: return i
    return start

  # Keyboard navigation (skips separators)
  if ev.kind == Esc:
    case ev.esq
    of Left, Up:
      self.selectedIdx = nextSelectable(
        if self.selectedIdx <= 0: self.items.len else: self.selectedIdx, -1)
      self.hoverIdx = -1
      self.markDirty()
      return true
    of Right, Down:
      self.selectedIdx = nextSelectable(
        if self.selectedIdx < 0 or self.selectedIdx >= self.items.len - 1: -1 else: self.selectedIdx, 1)
      self.hoverIdx = -1
      self.markDirty()
      return true
    else: discard

  if ev.kind == Key:
    if ev.str.len > 0 and ev.str[0] == '\r': # Enter
      let idx = self.activeIdx
      if idx >= 0 and idx < self.items.len and not self.items[idx].isSeparator and self.onSelect != nil:
        self.onSelect(self.items[idx])
        return true

  # Mouse (left-click = select, right-click = context menu)
  if ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1
    let b = self.bounds
    let isRightClick = ev.button == 2

    self.hoverIdx = -1

    var startY = b.y
    if self.label.len > 0: startY += 2

    if self.orientation == ListHorizontal:
      if my == startY:
        let tw = self.totalWidth()
        var cx = if self.centered: b.x + (b.w - tw) div 2 else: b.x
        for idx, item in self.items:
          if item.isSeparator:
            cx += 3  # " │ "
            continue
          # Skip icon space
          if self.icons.len > 0:
            if idx < self.icons.len and self.icons[idx].len > 0:
              cx += self.icons[idx].toRunes.len + 1
            else:
              cx += 2
          let w = item.runeLen
          # Include indicator space in clickable area
          let hitW = if self.indicators.len > 0: w + 2 else: w
          if mx >= cx and mx < cx + hitW:
            self.hoverIdx = idx
            if ev.down:
              if isRightClick and self.onRightClick != nil:
                self.onRightClick(item, idx, mx, my)
                return true
              elif not isRightClick and ev.ctrl and self.onCtrlSelect != nil:
                self.onCtrlSelect(item)
                return true
              elif not isRightClick and self.onSelect != nil:
                self.onSelect(item)
                return true
            break
          cx += w
          if self.indicators.len > 0: cx += 2
          if idx < self.items.len - 1 and not self.items[idx + 1].isSeparator:
            cx += self.spacing
    else:
      var row = 0
      for idx, item in self.items:
        if item.isSeparator:
          row += 1
          continue
        let iy = startY + row
        if my == iy:
          self.hoverIdx = idx
          if ev.down:
            if isRightClick and self.onRightClick != nil:
              self.onRightClick(item, idx, mx, my)
              return true
            elif not isRightClick and ev.ctrl and self.onCtrlSelect != nil:
              self.onCtrlSelect(item)
              return true
            elif not isRightClick and self.onSelect != nil:
              self.onSelect(item)
              return true
          break
        row += 1

    self.markDirty()
    return self.hoverIdx >= 0

  return false
