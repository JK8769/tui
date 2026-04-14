import tui/[component, canvas, events, colors, theme]
import terminal
import unicode

type
  Pane* = ref object of Component
    title*: string
    child*: Component
    isFocusedPane*: bool
    showLeft*, showRight*, showTop*, showBottom*: bool
    actions*: seq[tuple[icon: string, action: proc() {.closure, gcsafe.}]] # Header buttons

proc newPane*(x, y, w, h: int, title: string, child: Component): Pane =
  result = Pane(
    bounds: Rect(x: x, y: y, w: w, h: h),
    visible: true,
    isFocusable: true,
    title: title,
    child: child,
    isFocusedPane: false,
    showLeft: true,
    showRight: true,
    showTop: true,
    showBottom: true,
    actions: @[]
  )
  if child != nil:
    result.addChild(child)

method render*(self: Pane, canvas: var Canvas) =
  if not self.visible: return
  
  # Draw Border
  let b = self.bounds
  let isFocal = self.isFocused or self.isFocusedPane or (self.child != nil and self.child.isFocused)
  let color = if isFocal: activeTheme.borderFocused else: activeTheme.borderDefault
  let styleLine = if isFocal: {styleBright} else: {styleDim}
  
  # Corners (Smarter logic for shared junctions)
  if self.showTop and self.showLeft:
     discard canvas.drawString(b.x, b.y, "╭", color, colorDefault(), styleLine)
  if self.showTop and self.showRight:
     discard canvas.drawString(b.x + b.w - 1, b.y, "╮", color, colorDefault(), styleLine)
  if self.showBottom and self.showLeft:
     discard canvas.drawString(b.x, b.y + b.h - 1, "╰", color, colorDefault(), styleLine)
  if self.showBottom and self.showRight:
     discard canvas.drawString(b.x + b.w - 1, b.y + b.h - 1, "╯", color, colorDefault(), styleLine)
  
  # Horizontal lines
  if self.showTop:
    let startX = if self.showLeft: b.x + 1 else: b.x
    let endX = if self.showRight: b.x + b.w - 1 else: b.x + b.w
    for x in startX ..< endX:
      discard canvas.drawString(x, b.y, "─", color, colorDefault(), styleLine)
  if self.showBottom:
    let startX = if self.showLeft: b.x + 1 else: b.x
    let endX = if self.showRight: b.x + b.w - 1 else: b.x + b.w
    for x in startX ..< endX:
      discard canvas.drawString(x, b.y + b.h - 1, "─", color, colorDefault(), styleLine)
    
  # Vertical lines
  if self.showLeft:
    let startY = if self.showTop: b.y + 1 else: b.y
    let endY = if self.showBottom: b.y + b.h - 1 else: b.y + b.h
    for y in startY ..< endY:
      discard canvas.drawString(b.x, y, "│", color, colorDefault(), styleLine)
  if self.showRight:
    let startY = if self.showTop: b.y + 1 else: b.y
    let endY = if self.showBottom: b.y + b.h - 1 else: b.y + b.h
    for y in startY ..< endY:
      discard canvas.drawString(b.x + b.w - 1, y, "│", color, colorDefault(), styleLine)
    
  if self.actions.len > 0 and self.showTop:
    var bx = b.x + b.w - 2
    for i in countdown(self.actions.len - 1, 0):
      let act = self.actions[i]
      let w = act.icon.runeLen # Use visual length (approx)
      bx -= w
      # Draw action button
      # Use a slightly different color/style for actions to make them clickable
      let actColor = if isFocal: colorGreen() else: colorWhite()
      discard canvas.drawString(bx, b.y, act.icon, actColor, colorDefault(), {styleBright})
      bx -= 1 # Padding

  if self.title.len > 0:
    let titleStr = " " & self.title & " "
    discard canvas.drawString(b.x + 2, b.y, titleStr, color, colorDefault(), {styleBright})
    
  if self.child != nil:
    self.child.render(canvas)

method clearFocus*(self: Pane) {.gcsafe.} =
  procCall component.Component(self).clearFocus()
  if self.child != nil: self.child.clearFocus()

method handleEvent*(self: Pane, ev: TuiEvent): bool =
  if not self.visible: return false
  
  # Check actions
  if ev.kind == Mouse and ev.down and self.actions.len > 0 and self.showTop:
     let mx = ev.x - 1
     let my = ev.y - 1
     if my == self.bounds.y:
       var bx = self.bounds.x + self.bounds.w - 2
       for i in countdown(self.actions.len - 1, 0):
         let act = self.actions[i]
         let w = act.icon.runeLen
         bx -= w
         
         if mx >= bx and mx < bx + w:
           if act.action != nil:
             act.action()
             return true
         bx -= 1

  # Delegate to child
  if self.child != nil:
    # If it's a mouse click within our bounds, ensure child is focused
    if ev.kind == Mouse and ev.down:
      let mx = ev.x - 1
      let my = ev.y - 1
      if self.bounds.contains(mx, my):
         if self.child.isFocusable:
            self.child.isFocused = true
    
    return self.child.handleEvent(ev)
  return false

method getCursor*(self: Pane): (int, int) =
  if self.child != nil:
    return self.child.getCursor()
  return (-1, -1)

method isCapturingMouse*(self: Pane): bool =
  if self.child != nil: return self.child.isCapturingMouse()
  return false

method resize*(self: Pane, w, h: int) =
  procCall component.Component(self).resize(w, h)
  if self.child != nil:
    let padL = if self.showLeft: 1 else: 0
    let padR = if self.showRight: 1 else: 0
    let padT = if self.showTop: 1 else: 0
    let padB = if self.showBottom: 1 else: 0

    self.child.bounds.x = self.bounds.x + padL
    self.child.bounds.y = self.bounds.y + padT
    self.child.resize(max(0, w - (padL + padR)), max(0, h - (padT + padB)))
