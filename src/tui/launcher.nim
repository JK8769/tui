## tui/launcher — Command palette / spotlight component.
##
## Composes: optional header (banner or any Component), centered InputWidget,
## and a SelectList of quick-action items below.
##
## Usage:
##   var input = newInputWidget(...)
##   var launcher = newLauncher(input, items = @["shell", "settings", "code"])
##   launcher.onSelect = proc(item: string) = echo "Launched: ", item
##   # Optional: set a banner header
##   launcher.header = newBannerComponent(0, 0, 80, 8, "ZEN")

import ./[component, canvas, events, input, select_list]

type
  Launcher* = ref object of Component
    inputWidget*: InputWidget
    selectList*: SelectList
    header*: Component       # Optional header (e.g. BannerComponent)
    onSelect*: proc(item: string) {.closure, gcsafe.}
    onCtrlSelect*: proc(item: string) {.closure, gcsafe.}  ## Ctrl+click — open in background

proc newLauncher*(x, y, w, h: int, selectList: SelectList, header: Component = nil): Launcher =
  ## Minimal constructor for testing — no InputWidget.
  result = Launcher(
    bounds: Rect(x: x, y: y, w: w, h: h),
    visible: true,
    isFocusable: true,
    children: @[],
    inputWidget: nil,
    selectList: selectList,
    header: header,
    onSelect: nil
  )
  result.addChild(selectList)
  if header != nil:
    result.addChild(header)

proc newLauncher*(inputWidget: InputWidget,
                  items: seq[string] = @[],
                  label: string = ""): Launcher =
  let sl = newSelectList(items)
  sl.label = label
  sl.centered = true

  result = Launcher(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: true,
    isFocusable: true,
    children: @[],
    inputWidget: inputWidget,
    selectList: sl,
    header: nil,
    onSelect: nil
  )
  result.addChild(sl)
  result.inputWidget.isFocused = true

  # Wire internal select to public callback
  let self = result
  sl.onSelect = proc(item: string) {.closure, gcsafe.} =
    if self.onSelect != nil:
      self.onSelect(item)
  sl.onCtrlSelect = proc(item: string) {.closure, gcsafe.} =
    if self.onCtrlSelect != nil:
      self.onCtrlSelect(item)

proc setItems*(self: Launcher, items: seq[string]) =
  self.selectList.items = items
  self.selectList.markDirty()

method resize*(self: Launcher, w, h: int) =
  procCall component.Component(self).resize(w, h)

  # Header takes top portion
  if self.header != nil:
    self.header.bounds.x = self.bounds.x
    self.header.bounds.y = self.bounds.y
    self.header.resize(w, h div 3)

  # Center input widget
  if self.inputWidget != nil:
    let margin = 4
    let iw = max(10, w - margin * 2)
    let centerX = self.bounds.x + (w - iw) div 2
    let ih = if self.inputWidget.hubVisible: 6 else: 5
    self.inputWidget.bounds.x = centerX
    self.inputWidget.bounds.y = self.bounds.y + (h div 2) - 2
    self.inputWidget.resize(iw, ih)

  # SelectList below the input
  if self.selectList != nil:
    let inputBottom = if self.inputWidget != nil: self.inputWidget.bounds.y + self.inputWidget.bounds.h
                      else: self.bounds.y + (h div 2) + 5
    self.selectList.bounds.x = self.bounds.x
    self.selectList.bounds.y = inputBottom + 2
    self.selectList.bounds.w = w
    self.selectList.bounds.h = max(0, self.bounds.y + h - inputBottom - 2)

method render*(self: Launcher, canvas: var Canvas) =
  if not self.visible: return

  # Header
  if self.header != nil:
    self.header.render(canvas)

  # Input
  if self.inputWidget != nil:
    self.inputWidget.render(canvas)

  # Select list
  if self.selectList != nil:
    self.selectList.render(canvas)

method tick*(self: Launcher, dt: float) =
  if self.header != nil:
    self.header.tick(dt)

method handleEvent*(self: Launcher, ev: TuiEvent): bool =
  if not self.visible: return false

  # Mouse: check input widget click
  if ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1

    # Input widget click — forward mouse event so hub bar clicks work
    if self.inputWidget != nil and self.inputWidget.visible:
      let ib = self.inputWidget.bounds
      if mx >= ib.x and mx < ib.x + ib.w and my >= ib.y and my < ib.y + ib.h:
        if ev.down:
          self.inputWidget.isFocused = true
        discard self.inputWidget.handleEvent(ev)
        return true

    # Delegate to select list
    if self.selectList != nil:
      if self.selectList.handleEvent(ev): return true

  # SelectList arrow/enter (when input is empty or not consuming)
  if self.selectList != nil:
    if self.selectList.handleEvent(ev): return true

  return false

method clearFocus*(self: Launcher) =
  procCall component.Component(self).clearFocus()
  if self.inputWidget != nil:
    self.inputWidget.clearFocus()

method getCursor*(self: Launcher): (int, int) =
  if self.inputWidget != nil and self.inputWidget.visible and self.inputWidget.isFocused:
    return self.inputWidget.getCursor()
  return (-1, -1)
