import ./canvas, ./events
import ./style

type
  Rect* = object
    x*, y*, w*, h*: int

  Spacing* = style.Spacing # Re-export or alias if we move it

  PositionType* = enum
    PosRelative, PosAbsolute

  Component* = ref object of RootObj
    bounds*: Rect
    parent*: Component
    children*: seq[Component]
    visible*: bool
    isFocused*: bool
    isFocusable*: bool
    id*: int32
    idStr*: string
    typeName*: string  ## Runtime type name for DevTools inspector
    
    # Layout Props (Legacy/Mix)
    padding*: Spacing
    margin*: Spacing
    hasBorder*: bool
    position*: PositionType
    
    # New Style System
    style*: Style
    needsRedraw*: bool
    
proc newComponent*(x, y, w, h: int): Component =
  result = Component(
    bounds: Rect(x: x, y: y, w: w, h: h),
    visible: true,
    children: @[],
    isFocused: false,
    isFocusable: true,
    padding: Spacing(),
    margin: Spacing(),
    hasBorder: false,
    position: PosRelative,
    style: newStyle(),
    needsRedraw: true
  )

method markDirty*(self: Component) {.base, gcsafe.} =
  self.needsRedraw = true
  if self.parent != nil:
      self.parent.markDirty()

method render*(self: Component, canvas: var Canvas) {.base, gcsafe.} =
  if not self.visible: return
  # echo "Render Component: ", self.children.len, " children"
  for child in self.children:
    child.render(canvas)

method handleEvent*(self: Component, ev: TuiEvent): bool {.base, gcsafe.} =
  if not self.visible: return false
  # Propagate to children in reverse order (top-most first)
  for i in countdown(self.children.len - 1, 0):
      if self.children[i].handleEvent(ev):
          return true
  return false

method tick*(self: Component, dt: float) {.base, gcsafe.} =
  if not self.visible: return
  for child in self.children:
    child.tick(dt)

method resize*(self: Component, w, h: int) {.base, gcsafe.} =
  self.bounds.w = w
  self.bounds.h = h

method getCursor*(self: Component): (int, int) {.base, gcsafe.} = (-1, -1)
method isCapturingMouse*(self: Component): bool {.base, gcsafe.} = false

method clearFocus*(self: Component) {.base, gcsafe.} =
  if self == nil: return
  self.isFocused = false
  for child in self.children:
    child.clearFocus()

proc addChild*(self: Component, child: Component) =
  child.parent = self
  self.children.add(child)

proc removeChild*(self: Component, child: Component) =
  var idx = -1
  for i, c in self.children:
    if c == child:
      idx = i
      break
  if idx >= 0:
    self.children.delete(idx)
    child.parent = nil

proc screenX*(self: Component): int =
  if self.parent != nil:
    return self.parent.screenX + self.bounds.x
  else:
    return self.bounds.x

proc screenY*(self: Component): int =
  if self.parent != nil:
    return self.parent.screenY + self.bounds.y
  else:
    return self.bounds.y

proc contains*(rect: Rect, x, y: int): bool =
  x >= rect.x and x < rect.x + rect.w and
  y >= rect.y and y < rect.y + rect.h
