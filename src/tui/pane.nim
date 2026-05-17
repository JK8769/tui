import ./[component, canvas, events, colors, theme, tabs, keys, terms, input, launcher]
import terminal
import unicode

type
  Pane* = ref object of Component
    title*: string
    child*: Component
    isFocusedPane*: bool
    showLeft*, showRight*, showTop*, showBottom*: bool
    actions*: seq[tuple[icon: string, action: proc() {.closure, gcsafe.}]] # Header buttons
    # Tab support — when tabs are present, they render on the top border
    tabs*: seq[Tab]
    activeTabIdx*: int
    onTabClose*: proc(idx: int) {.closure, gcsafe.}
    onTabKill*: proc(idx: int) {.closure, gcsafe.}   ## Ctrl+click — hard kill (no background)
    onTabSwitch*: proc(idx: int) {.closure, gcsafe.}
    onPaneClose*: proc() {.closure, gcsafe.}          ## Ctrl+click 🔮 — close entire pane
    inputWidget*: InputWidget  ## Shared input widget, rendered at pane bottom when visible
    hoverTabIdx*: int  # Mouse-hovered tab index (-1 = none)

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
    actions: @[],
    tabs: @[],
    activeTabIdx: 0,
    onTabClose: nil,
    onTabSwitch: nil,
    hoverTabIdx: -1
  )
  if child != nil:
    result.addChild(child)

proc hasTabs*(self: Pane): bool = self.tabs.len > 0

proc activeTab*(self: Pane): Tab =
  if self.activeTabIdx >= 0 and self.activeTabIdx < self.tabs.len:
    return self.tabs[self.activeTabIdx]

proc inputAreaHeight(self: Pane, availH: int): int =
  ## Rows reserved for the bottom input widget, derived from its
  ## `desiredHeight` (default `InputMinHeight` for single-line, larger
  ## for multi-line composers like ZenInputBox). Returns 0 when the
  ## widget is absent/hidden, or when the active child renders its
  ## own input (Launcher does this centered). Capped to half the pane
  ## so a long composer can't push the child off-screen.
  ##
  ## Called from `switchTab`, `resize`, and `render` so all three
  ## paths agree on the input strip's size — otherwise a multi-line
  ## composer would clip its child for one frame after a tab switch.
  let childIsLauncher = self.child != nil and self.child of Launcher
  if self.inputWidget == nil or not self.inputWidget.visible or childIsLauncher:
    return 0
  let want = self.inputWidget.desiredHeight
  let maxH = max(InputMinHeight, availH div 2)
  min(want, maxH)

proc syncChildren*(self: Pane) =
  ## Keep self.children in sync with self.child so tree walks,
  ## clearFocus, and tick all operate on the active component.
  self.children.setLen(0)
  if self.child != nil:
    self.children.add(self.child)
    self.child.parent = self

proc addTab*(self: Pane, tab: Tab, switchTo: bool = true) =
  self.tabs.add(tab)
  if tab.component != nil:
    tab.component.parent = self
  if switchTo:
    self.activeTabIdx = self.tabs.len - 1
    self.child = tab.component
    self.syncChildren()
  self.markDirty()

proc switchTab*(self: Pane, idx: int) =
  if idx >= 0 and idx < self.tabs.len and idx != self.activeTabIdx:
    self.activeTabIdx = idx
    self.child = self.tabs[idx].component
    self.syncChildren()
    # Resize the new active child to fit the pane content area
    if self.child != nil:
      let padL = if self.showLeft: 1 else: 0
      let padR = if self.showRight: 1 else: 0
      let padT = if self.showTop: 1 else: 0
      let padB = if self.showBottom: 1 else: 0
      let inputH = self.inputAreaHeight(self.bounds.h - (padT + padB))
      self.child.bounds.x = self.bounds.x + padL
      self.child.bounds.y = self.bounds.y + padT
      self.child.resize(max(0, self.bounds.w - (padL + padR)), max(0, self.bounds.h - (padT + padB) - inputH))
    if self.onTabSwitch != nil:
      self.onTabSwitch(idx)
    self.markDirty()

proc nextTab*(self: Pane) =
  if self.tabs.len <= 1: return
  let idx = (self.activeTabIdx + 1) mod self.tabs.len
  self.switchTab(idx)

proc prevTab*(self: Pane) =
  if self.tabs.len <= 1: return
  let idx = (self.activeTabIdx - 1 + self.tabs.len) mod self.tabs.len
  self.switchTab(idx)

proc closeTab*(self: Pane, idx: int) =
  if idx < 0 or idx >= self.tabs.len: return
  if not self.tabs[idx].closeable: return
  # Callback fires BEFORE removal so callers can access tabs[idx].component
  if self.onTabClose != nil:
    self.onTabClose(idx)
  self.tabs.delete(idx)
  if self.activeTabIdx >= self.tabs.len:
    self.activeTabIdx = max(0, self.tabs.len - 1)
  if self.tabs.len > 0:
    self.child = self.tabs[self.activeTabIdx].component
    self.syncChildren()
    if self.onTabSwitch != nil:
      self.onTabSwitch(self.activeTabIdx)
  self.markDirty()

proc killTab*(self: Pane, idx: int) =
  ## Hard close — kill the process and remove the tab (no backgrounding).
  if idx < 0 or idx >= self.tabs.len: return
  if not self.tabs[idx].closeable: return
  if self.onTabKill != nil:
    self.onTabKill(idx)
  self.tabs.delete(idx)
  if self.activeTabIdx >= self.tabs.len:
    self.activeTabIdx = max(0, self.tabs.len - 1)
  if self.tabs.len > 0:
    self.child = self.tabs[self.activeTabIdx].component
    self.syncChildren()
    if self.onTabSwitch != nil:
      self.onTabSwitch(self.activeTabIdx)
  self.markDirty()

proc renderTabBar(self: Pane, canvas: var Canvas) =
  ## Draw tab labels on the top border line.
  ## Format: ╭─•🔮•── ⎋_shell₁ ⎋_claude₂ ──────────🅵 ₂─╮
  let b = self.bounds
  let isFocal = self.isFocused or self.isFocusedPane or (self.child != nil and self.child.isFocused)
  let borderColor = if isFocal: activeTheme.borderFocused else: activeTheme.borderDefault
  let borderStyle = if isFocal: {styleBright} else: {styleDim}
  let dotColor = borderColor

  let startX = if self.showLeft: b.x + 1 else: b.x
  let endX = if self.showRight: b.x + b.w - 1 else: b.x + b.w
  var cx = startX

  # Compute Fn suffix to reserve space: 🅵 ₂─
  var fnAppIdx = 0
  if self.activeTabIdx > 0:
    for i in 1 ..< self.tabs.len:
      fnAppIdx += 1
      if i == self.activeTabIdx: break
  let fnSub = if fnAppIdx > 0 and fnAppIdx <= 12: Subscripts[fnAppIdx] elif fnAppIdx > 0: $fnAppIdx else: ""
  let fnText = if fnSub.len > 0: FnKey & " " & fnSub else: ""
  let fnReserve = if fnText.len > 0: fnText.runeLen + 1 else: 0  # text─
  let tabEndX = endX - fnReserve

  # ─•🔮•──
  cx += canvas.drawString(cx, b.y, "─", borderColor, colorDefault(), borderStyle)
  cx += canvas.drawString(cx, b.y, "•", dotColor, colorDefault(), borderStyle)

  var appIdx = 0
  for i, tab in self.tabs:
    if cx >= tabEndX - 2: break
    let isActive = i == self.activeTabIdx

    if i == 0:
      # Launcher: 🔮•──
      let icon = if tab.icon.len > 0: tab.icon else: "🔮"
      let iconColor = if isActive and isFocal: activeTheme.primary
                      elif isActive: activeTheme.baseContent
                      else: activeTheme.neutralContent
      let iconStyle = if isActive: {styleBright} else: {styleDim}
      cx += canvas.drawString(cx, b.y, icon, iconColor, colorDefault(), iconStyle)
      cx += canvas.drawString(cx, b.y, "•", dotColor, colorDefault(), borderStyle)
      cx += canvas.drawString(cx, b.y, "──", borderColor, colorDefault(), borderStyle)
    else:
      # App tab: " ⎋─title₁" (hovered) or "  title₁" (normal)
      appIdx += 1
      let title = if tab.icon.len > 0: tab.icon & " " & tab.title else: tab.title
      let sub = if appIdx <= 12: Subscripts[appIdx] else: $appIdx

      let isHovered = i == self.hoverTabIdx

      if isActive:
        let fg = if isFocal: activeTheme.primary else: activeTheme.baseContent
        if isHovered:
          cx += canvas.drawString(cx, b.y, " ", colorDefault())
          cx += canvas.drawString(cx, b.y, EscapeKey, fg, colorDefault(), {styleDim})
          cx += canvas.drawString(cx, b.y, " ", colorDefault())
        else:
          cx += canvas.drawString(cx, b.y, "   ", colorDefault())
        cx += canvas.drawString(cx, b.y, title, fg, colorDefault(), {styleBright})
        cx += canvas.drawString(cx, b.y, sub, fg, colorDefault(), {styleDim})
      else:
        if isHovered:
          cx += canvas.drawString(cx, b.y, " ", colorDefault())
          cx += canvas.drawString(cx, b.y, EscapeKey, activeTheme.neutralContent, colorDefault(), {styleDim})
          cx += canvas.drawString(cx, b.y, " ", colorDefault())
        else:
          cx += canvas.drawString(cx, b.y, "   ", colorDefault())
        cx += canvas.drawString(cx, b.y, title, activeTheme.neutralContent, colorDefault(), {styleDim})
        cx += canvas.drawString(cx, b.y, sub, activeTheme.neutralContent, colorDefault(), {styleDim})

  # Fill remaining border
  while cx < tabEndX:
    cx += canvas.drawString(cx, b.y, "─", borderColor, colorDefault(), borderStyle)

  # Draw Fn suffix: 🅵 ₂─
  if fnText.len > 0:
    let fnColor = if isFocal: activeTheme.primary else: activeTheme.neutralContent
    cx += canvas.drawString(cx, b.y, fnText, fnColor, colorDefault(), {styleBright})
    cx += canvas.drawString(cx, b.y, "─", borderColor, colorDefault(), borderStyle)
  else:
    while cx < endX:
      cx += canvas.drawString(cx, b.y, "─", borderColor, colorDefault(), borderStyle)

proc hitTestTabs(self: Pane, mx, my: int): (int, bool) =
  ## Returns (tab index, isEjectButton). (-1, false) if no hit.
  if not self.hasTabs or not self.showTop: return (-1, false)
  let b = self.bounds
  if my != b.y: return (-1, false)

  let startX = if self.showLeft: b.x + 1 else: b.x
  var cx = startX + 1  # Skip initial "─"

  # cx is now at "•" before 🔮
  for i, tab in self.tabs:
    if i == 0:
      # Launcher: •🔮•──  (click area = •🔮•)
      let icon = if tab.icon.len > 0: tab.icon else: "🔮"
      let iconW = icon.runeLen
      let hitW = 1 + iconW + 1  # •icon•
      if mx >= cx and mx < cx + hitW:
        return (0, false)
      cx += hitW + 2  # •icon•──
    else:
      # App tab: " ⎋─title₁" (hovered) or "  title₁" (normal)
      let title = if tab.icon.len > 0: tab.icon & " " & tab.title else: tab.title
      var appIdx = 0
      for j in 1 .. i: appIdx += 1
      let sub = if appIdx <= 12: Subscripts[appIdx] else: $appIdx
      let ejectW = EscapeKey.runeLen + 1  # ⎋─
      let titleW = title.runeLen
      let subW = sub.runeLen
      let totalW = 1 + ejectW + titleW + subW  # space + ⎋─ + title + sub

      if mx >= cx and mx < cx + totalW:
        # Eject zone = space + ⎋─ area (only when hovered)
        if self.hoverTabIdx == i and mx < cx + 1 + ejectW:
          return (i, true)
        return (i, false)
      cx += totalW

  return (-1, false)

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

  # Top border — tabs or plain
  if self.showTop:
    if self.hasTabs:
      self.renderTabBar(canvas)
    else:
      let startX = if self.showLeft: b.x + 1 else: b.x
      let endX = if self.showRight: b.x + b.w - 1 else: b.x + b.w
      for x in startX ..< endX:
        discard canvas.drawString(x, b.y, "─", color, colorDefault(), styleLine)

  # Bottom border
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

  # Actions (right side of top border)
  if self.actions.len > 0 and self.showTop and not self.hasTabs:
    var bx = b.x + b.w - 2
    for i in countdown(self.actions.len - 1, 0):
      let act = self.actions[i]
      let w = act.icon.runeLen
      bx -= w
      let actColor = if isFocal: colorGreen() else: colorWhite()
      discard canvas.drawString(bx, b.y, act.icon, actColor, colorDefault(), {styleBright})
      bx -= 1

  # Title (only when no tabs)
  if self.title.len > 0 and not self.hasTabs:
    let titleStr = " " & self.title & " "
    discard canvas.drawString(b.x + 2, b.y, titleStr, color, colorDefault(), {styleBright})

  let padL = if self.showLeft: 1 else: 0
  let padR = if self.showRight: 1 else: 0
  let padT = if self.showTop: 1 else: 0
  let padB = if self.showBottom: 1 else: 0
  let cw = max(0, b.w - (padL + padR))

  # Launcher renders its own input widget (centered); pane renders it at bottom for other tabs
  let childIsLauncher = self.child != nil and self.child of Launcher
  let inputH = self.inputAreaHeight(b.h - (padT + padB))

  if self.child != nil:
    let ch = max(0, b.h - (padT + padB) - inputH)
    if self.child.bounds.w != cw or self.child.bounds.h != ch or
       self.child.bounds.x != b.x + padL or self.child.bounds.y != b.y + padT:
      self.child.bounds.x = b.x + padL
      self.child.bounds.y = b.y + padT
      self.child.resize(cw, ch)
    self.child.render(canvas)

  # Render input widget at bottom of content area (skip when Launcher handles it)
  if self.inputWidget != nil and self.inputWidget.visible and not childIsLauncher:
    let iy = b.y + b.h - padB - inputH
    self.inputWidget.bounds.x = b.x + padL
    self.inputWidget.bounds.y = iy
    self.inputWidget.resize(cw, inputH)
    self.inputWidget.render(canvas)

method clearFocus*(self: Pane) {.gcsafe.} =
  procCall component.Component(self).clearFocus()
  if self.child != nil: self.child.clearFocus()

method handleEvent*(self: Pane, ev: TuiEvent): bool =
  if not self.visible: return false

  # F-key tab switching: F1→tab 1, F2→tab 2, etc. (only when pane is focused)
  if self.hasTabs and ev.kind == Esc:
    let fnIdx = case ev.esq
      of F1: 1
      of F2: 2
      of F3: 3
      of F4: 4
      of F5: 5
      of F6: 6
      of F7: 7
      of F8: 8
      of F9: 9
      of F10: 10
      of F11: 11
      of F12: 12
      else: 0
    if fnIdx > 0 and fnIdx < self.tabs.len:
      self.switchTab(fnIdx)
      return true

  # Tab hover + click on top border
  if self.hasTabs and ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1
    let (tabIdx, isEject) = self.hitTestTabs(mx, my)
    # Update hover state (only for non-launcher tabs)
    let newHover = if tabIdx > 0: tabIdx else: -1
    if newHover != self.hoverTabIdx:
      self.hoverTabIdx = newHover
      self.markDirty()
    if ev.down and tabIdx >= 0:
      if ev.ctrl and tabIdx == 0:
        if self.onPaneClose != nil:
          self.onPaneClose()   # Ctrl+click 🔮 = close pane
        return true
      elif ev.ctrl and tabIdx > 0:
        self.killTab(tabIdx)   # Ctrl+click tab = hard kill (no background)
      elif isEject:
        self.closeTab(tabIdx)  # eject = background (onTabClose handles it)
      else:
        self.switchTab(tabIdx)
      return true

  # Check actions (only when no tabs)
  if not self.hasTabs and ev.kind == Mouse and ev.down and self.actions.len > 0 and self.showTop:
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

  # Clear tab hover when mouse moves away from top border
  if self.hasTabs and ev.kind == Mouse and self.hoverTabIdx >= 0:
    let my = ev.y - 1
    if my != self.bounds.y:
      self.hoverTabIdx = -1
      self.markDirty()

  # Forward mouse events that land on the bottom input bar to the
  # inputWidget so click-to-reposition works inside chat/terminal/settings
  # panes. Launcher manages its own centered input layout and forwards
  # clicks internally (see launcher.nim), so skip the forward there.
  if ev.kind == Mouse and self.inputWidget != nil and self.inputWidget.visible and
      (self.child == nil or not (self.child of Launcher)):
    let mx = ev.x - 1
    let my = ev.y - 1
    let ib = self.inputWidget.bounds
    if mx >= ib.x and mx < ib.x + ib.w and my >= ib.y and my < ib.y + ib.h:
      if ev.down:
        self.inputWidget.isFocused = true
      if self.inputWidget.handleEvent(ev): return true

  # Delegate to child
  if self.child != nil:
    if ev.kind == Mouse and ev.down:
      let mx = ev.x - 1
      let my = ev.y - 1
      if self.bounds.contains(mx, my):
         if self.child.isFocusable:
            self.child.isFocused = true

    return self.child.handleEvent(ev)
  return false

method getCursor*(self: Pane): (int, int) =
  # Pane-level input widget cursor (for non-launcher tabs like chat)
  if self.inputWidget != nil and self.inputWidget.visible and self.inputWidget.isFocused:
    if self.child == nil or not (self.child of Launcher):
      return self.inputWidget.getCursor()
  if self.child != nil:
    return self.child.getCursor()
  return (-1, -1)

method tick*(self: Pane, dt: float) =
  if self.child != nil:
    self.child.tick(dt)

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
    let inputH = self.inputAreaHeight(h - (padT + padB))

    self.child.bounds.x = self.bounds.x + padL
    self.child.bounds.y = self.bounds.y + padT
    self.child.resize(max(0, w - (padL + padR)), max(0, h - (padT + padB) - inputH))
