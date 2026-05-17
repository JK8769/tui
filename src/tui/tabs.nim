## tui/tabs — Tab types and grouped tab component.
##
## Tab: shared type used by both Pane (border tabs) and TabContainer (grouped tabs).
## TabContainer: standalone component for grouped/inline tabs (e.g. sub-sections).

import ./[component, canvas, events, colors, theme]
import unicode, terminal

type
  TabStyle* = enum
    TabTop,      # Full tabs on pane border (handled by Pane, not TabContainer)
    TabGrouped   # Smaller underline tabs inside content area

  Tab* = object
    title*: string
    icon*: string          # Optional icon (e.g. "⚡") shown instead of title when short
    component*: Component
    closeable*: bool       # Can this tab be closed? (Launcher = false)

  TabContainer* = ref object of Component
    tabs*: seq[Tab]
    activeIdx*: int
    tabStyle*: TabStyle
    onTabClose*: proc(idx: int) {.closure, gcsafe.}
    onTabSwitch*: proc(idx: int) {.closure, gcsafe.}

proc newTab*(title: string, component: Component, closeable: bool = true, icon: string = ""): Tab =
  Tab(title: title, icon: icon, component: component, closeable: closeable)

proc newTabContainer*(style: TabStyle = TabGrouped): TabContainer =
  result = TabContainer(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: true,
    isFocusable: true,
    children: @[],
    tabs: @[],
    activeIdx: 0,
    tabStyle: style,
    onTabClose: nil,
    onTabSwitch: nil
  )

proc activeTab*(self: TabContainer): Tab =
  if self.activeIdx >= 0 and self.activeIdx < self.tabs.len:
    return self.tabs[self.activeIdx]

proc activeComponent*(self: TabContainer): Component =
  if self.activeIdx >= 0 and self.activeIdx < self.tabs.len:
    return self.tabs[self.activeIdx].component

proc addTab*(self: TabContainer, tab: Tab, switchTo: bool = true) =
  self.tabs.add(tab)
  if switchTo:
    self.activeIdx = self.tabs.len - 1
  self.markDirty()

proc closeTab*(self: TabContainer, idx: int) =
  if idx < 0 or idx >= self.tabs.len: return
  if not self.tabs[idx].closeable: return
  self.tabs.delete(idx)
  if self.activeIdx >= self.tabs.len:
    self.activeIdx = max(0, self.tabs.len - 1)
  if self.onTabClose != nil:
    self.onTabClose(idx)
  self.markDirty()

proc switchTab*(self: TabContainer, idx: int) =
  if idx >= 0 and idx < self.tabs.len and idx != self.activeIdx:
    self.activeIdx = idx
    if self.onTabSwitch != nil:
      self.onTabSwitch(idx)
    self.markDirty()

proc tabBarWidth*(self: TabContainer): int =
  ## Total visual width of the tab bar labels.
  for i, tab in self.tabs:
    let label = if tab.icon.len > 0: tab.icon else: tab.title
    result += label.runeLen + 2  # padding around label
    if tab.closeable: result += 2  # " ×"
    if i < self.tabs.len - 1: result += 1  # separator

# --- Grouped Tab Rendering (standalone component) ---

proc renderGroupedTabBar(self: TabContainer, canvas: var Canvas) =
  let b = self.bounds
  var cx = b.x

  for i, tab in self.tabs:
    let label = if tab.icon.len > 0: tab.icon else: tab.title
    let isActive = i == self.activeIdx
    let color = if isActive: activeTheme.primary else: activeTheme.baseContent
    let style = if isActive: {styleBright, styleUnderscore} else: {styleDim}

    cx += canvas.drawString(cx, b.y, " ", colorDefault())
    cx += canvas.drawString(cx, b.y, label, color, colorDefault(), style)
    if tab.closeable:
      let closeColor = if isActive: activeTheme.error else: activeTheme.neutral
      cx += canvas.drawString(cx, b.y, " ×", closeColor, colorDefault(), {styleDim})
    cx += canvas.drawString(cx, b.y, " ", colorDefault())

    if i < self.tabs.len - 1:
      cx += canvas.drawString(cx, b.y, "│", activeTheme.borderDefault, colorDefault(), {styleDim})

  # Fill remaining space with dim line
  while cx < b.x + b.w:
    cx += canvas.drawString(cx, b.y, "─", activeTheme.borderDefault, colorDefault(), {styleDim})

method render*(self: TabContainer, canvas: var Canvas) =
  if not self.visible: return
  let b = self.bounds

  if self.tabStyle == TabGrouped:
    self.renderGroupedTabBar(canvas)

    # Render active tab content below the tab bar
    let comp = self.activeComponent()
    if comp != nil:
      comp.render(canvas)

method resize*(self: TabContainer, w, h: int) =
  procCall component.Component(self).resize(w, h)
  let contentH = if self.tabStyle == TabGrouped: max(0, h - 1) else: h
  let contentY = if self.tabStyle == TabGrouped: self.bounds.y + 1 else: self.bounds.y
  for tab in self.tabs:
    if tab.component != nil:
      tab.component.bounds.x = self.bounds.x
      tab.component.bounds.y = contentY
      tab.component.resize(w, contentH)

method tick*(self: TabContainer, dt: float) =
  let comp = self.activeComponent()
  if comp != nil:
    comp.tick(dt)

method handleEvent*(self: TabContainer, ev: TuiEvent): bool =
  if not self.visible: return false

  # Tab bar click (grouped style only — top style is handled by Pane)
  if self.tabStyle == TabGrouped and ev.kind == Mouse:
    let mx = ev.x - 1
    let my = ev.y - 1
    if my == self.bounds.y:
      # Hit-test tab labels
      var cx = self.bounds.x
      for i, tab in self.tabs:
        let label = if tab.icon.len > 0: tab.icon else: tab.title
        let labelW = label.runeLen + 2  # " label "
        let closeW = if tab.closeable: 2 else: 0  # " ×"
        let totalW = labelW + closeW

        if mx >= cx and mx < cx + totalW:
          if ev.down:
            # Check if click is on close button
            if tab.closeable and mx >= cx + labelW:
              self.closeTab(i)
            else:
              self.switchTab(i)
          return true
        cx += totalW
        if i < self.tabs.len - 1: cx += 1  # separator

  # Delegate to active tab component
  let comp = self.activeComponent()
  if comp != nil:
    return comp.handleEvent(ev)

  return false

method getCursor*(self: TabContainer): (int, int) =
  let comp = self.activeComponent()
  if comp != nil:
    return comp.getCursor()
  return (-1, -1)

method clearFocus*(self: TabContainer) =
  procCall component.Component(self).clearFocus()
  for tab in self.tabs:
    if tab.component != nil:
      tab.component.clearFocus()

method isCapturingMouse*(self: TabContainer): bool =
  let comp = self.activeComponent()
  if comp != nil:
    return comp.isCapturingMouse()
  return false
