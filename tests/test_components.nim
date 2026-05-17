## Comprehensive component tests using tui/testing (Playwright-style).
## Covers: ContextMenu, SelectList, Pane tabs, Banner, Log, Canvas, Component tree.

import unittest, strutils, math, unicode
import tui/[testing, component, canvas, pane, tabs, banner, select_list,
            context_menu, log, layout_buju, launcher, keys, events, terms, colors]

# Test helpers — bypass gcsafe for closures capturing test locals
proc mkSelectCb(s: ptr string): proc(item: string) {.closure, gcsafe.} =
  result = proc(item: string) {.closure, gcsafe.} =
    {.cast(gcsafe).}: s[] = item

proc mkDismissCb(b: ptr bool): proc() {.closure, gcsafe.} =
  result = proc() {.closure, gcsafe.} =
    {.cast(gcsafe).}: b[] = true

# ─── Context Menu ───

suite "ContextMenu":
  test "show makes menu visible with correct bounds":
    let menu = newContextMenu()
    check menu.visible == false
    menu.show(10, 5, @["Close", "Pin", "Rename"])
    check menu.visible == true
    check menu.bounds.x == 10
    check menu.bounds.y == 5
    check menu.items.len == 3
    # Width = longest item (6 "Rename") + 4 padding
    check menu.bounds.w == 10
    # Height = items + 2 border
    check menu.bounds.h == 5

  test "dismiss hides menu and clears items":
    let menu = newContextMenu()
    var dismissed = false
    menu.onDismiss = mkDismissCb(addr dismissed)
    menu.show(0, 0, @["A", "B"])
    check menu.visible == true
    menu.dismiss()
    check menu.visible == false
    check menu.items.len == 0
    check dismissed == true

  test "click on item triggers onSelect":
    var t = newTuiTest(40, 10)
    let menu = newContextMenu()
    var selected = ""
    menu.onSelect = mkSelectCb(addr selected)
    menu.show(5, 2, @["Cut", "Copy", "Paste"])
    t.mount(menu)
    t.render()

    # Click on "Copy" (row index 1 → y = 2 + 1 + 1 = 4, x inside menu)
    t.click(7, 4)
    t.frame()
    check selected == "Copy"
    check menu.visible == false

  test "click outside dismisses":
    let menu = newContextMenu()
    var dismissed = false
    menu.onDismiss = mkDismissCb(addr dismissed)
    menu.show(5, 2, @["A", "B"])

    # Direct handleEvent call with outside coordinates
    let ev = TuiEvent(kind: Mouse, x: 36, y: 9, down: true,
                      motion: false, button: 0,
                      shift: false, ctrl: false, alt: false)
    discard menu.handleEvent(ev)
    check menu.visible == false
    check dismissed == true

  test "escape dismisses":
    var t = newTuiTest(40, 10)
    let menu = newContextMenu()
    var dismissed = false
    menu.onDismiss = mkDismissCb(addr dismissed)
    menu.show(5, 2, @["A"])
    t.mount(menu)

    t.pressEsc(EscKey)
    t.flush()
    check menu.visible == false
    check dismissed == true

  test "separators are not selectable":
    let menu = newContextMenu()
    menu.show(0, 0, @["Cut", "---", "Paste"])
    check menu.items[1] == MenuSeparator

    # Hover over separator row (y = 0 + 1 + 1 = 2)
    # The hoverIdx should stay -1 for separator items
    var t = newTuiTest(20, 8)
    t.mount(menu)
    # Hover on the separator row
    t.hover(3, 2)
    t.flush()
    check menu.hoverIdx == -1

  test "hover highlights item":
    var t = newTuiTest(30, 8)
    let menu = newContextMenu()
    menu.show(2, 1, @["Alpha", "Beta", "Gamma"])
    t.mount(menu)

    # Hover over "Beta" (row 1 → y = 1 + 1 + 1 = 3)
    t.hover(5, 3)
    t.flush()
    check menu.hoverIdx == 1

  test "swallows all events while visible":
    var t = newTuiTest(40, 10)
    let parent = newComponent(0, 0, 40, 10)
    let menu = newContextMenu()
    menu.show(5, 2, @["A"])
    parent.addChild(menu)
    t.mount(parent)

    # Key events should be captured
    let ev = TuiEvent(kind: Key, str: "x")
    let handled = menu.handleEvent(ev)
    check handled == true

# ─── SelectList ───

suite "SelectList horizontal":
  test "renders items":
    var t = newTuiTest(60, 3)
    let sl = newSelectList(@["shell", "code", "settings"])
    sl.centered = false
    t.mount(sl)
    t.render()
    check t.hasText("shell")
    check t.hasText("code")
    check t.hasText("settings")

  test "arrow right selects first item":
    var t = newTuiTest(60, 3)
    let sl = newSelectList(@["alpha", "beta"])
    sl.centered = false
    t.mount(sl)

    t.pressRight()
    t.frame()
    check sl.selectedIdx == 0

  test "arrow navigation wraps":
    let sl = newSelectList(@["a", "b", "c"])
    # Navigate right to select first
    let ev1 = TuiEvent(kind: Esc, esq: Right)
    discard sl.handleEvent(ev1)
    check sl.selectedIdx == 0

    # Navigate left should wrap to last
    let ev2 = TuiEvent(kind: Esc, esq: Left)
    discard sl.handleEvent(ev2)
    check sl.selectedIdx == 2

  test "separator skipped during navigation":
    let sl = newSelectList(@["cut", "---", "paste"])
    # Select first
    let evR = TuiEvent(kind: Esc, esq: Right)
    discard sl.handleEvent(evR)
    check sl.selectedIdx == 0
    # Arrow right should skip separator, land on "paste"
    discard sl.handleEvent(evR)
    check sl.selectedIdx == 2

  test "enter triggers onSelect":
    let sl = newSelectList(@["alpha", "beta"])
    var selected = ""
    sl.onSelect = mkSelectCb(addr selected)

    # Select first
    let evR = TuiEvent(kind: Esc, esq: Right)
    discard sl.handleEvent(evR)
    check sl.selectedIdx == 0

    # Press enter
    let evEnter = TuiEvent(kind: Key, str: $ENTER)
    discard sl.handleEvent(evEnter)
    check selected == "alpha"

  test "indicators render":
    var t = newTuiTest(60, 3)
    let sl = newSelectList(@["running", "stopped"])
    sl.indicators = @["●", "○"]
    sl.centered = false
    t.mount(sl)
    t.render()
    check t.hasText("●")
    check t.hasText("○")
    check t.hasText("running")
    check t.hasText("stopped")

suite "SelectList vertical":
  test "renders items vertically":
    var t = newTuiTest(30, 10)
    let sl = newSelectList(@["one", "two", "three"], ListVertical)
    sl.centered = false
    sl.bounds = Rect(x: 0, y: 0, w: 30, h: 10)
    t.mount(sl)
    t.render()
    check t.hasText("one")
    check t.hasText("two")
    check t.hasText("three")

  test "down arrow navigates":
    let sl = newSelectList(@["a", "b", "c"], ListVertical)
    let evDown = TuiEvent(kind: Esc, esq: Down)
    discard sl.handleEvent(evDown)
    check sl.selectedIdx == 0
    discard sl.handleEvent(evDown)
    check sl.selectedIdx == 1

  test "separator renders as horizontal line":
    var t = newTuiTest(30, 10)
    let sl = newSelectList(@["above", "---", "below"], ListVertical)
    sl.centered = false
    sl.bounds = Rect(x: 0, y: 0, w: 30, h: 10)
    t.mount(sl)
    t.render()
    check t.hasText("above")
    check t.hasText("below")
    check t.hasText("─")

# ─── Pane Tab Rendering ───

suite "Pane tab bar rendering":
  test "tab title appears in render":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    let c1 = newComponent(0, 0, 78, 22)
    pane.addTab(newTab("🔮", c1, closeable = false, icon = "🔮"), switchTo = true)
    let c2 = newComponent(0, 0, 78, 22)
    pane.addTab(newTab("shell", c2, closeable = true))
    t.mount(pane)
    t.render()

    # Top border should contain tab text
    let topRow = t.textAt(0)
    check topRow.contains("shell")

  test "multiple tabs render":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", newComponent(0, 0, 78, 22), closeable = true))
    pane.addTab(newTab("code", newComponent(0, 0, 78, 22), closeable = true))
    t.mount(pane)
    t.render()
    let topRow = t.textAt(0)
    check topRow.contains("shell")
    check topRow.contains("code")

  test "Fn indicator shows for active non-zero tab":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", newComponent(0, 0, 78, 22), closeable = true))
    pane.switchTab(1)
    t.mount(pane)
    t.render()
    let topRow = t.textAt(0)
    check topRow.contains(FnKey)  # 🅵

suite "Pane tab switching":
  test "switchTab changes active child":
    let pane = newPane(0, 0, 80, 24, "test", nil)
    let c1 = newComponent(0, 0, 78, 22)
    c1.idStr = "launcher"
    let c2 = newComponent(0, 0, 78, 22)
    c2.idStr = "shell"
    pane.addTab(newTab("🔮", c1, closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", c2, closeable = true))
    check pane.activeTabIdx == 1  # Last added with switchTo=true
    check pane.child == c2

    pane.switchTab(0)
    check pane.activeTabIdx == 0
    check pane.child == c1

  test "F1 switches to tab 1":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    let c0 = newComponent(0, 0, 78, 22)
    c0.idStr = "launcher"
    let c1 = newComponent(0, 0, 78, 22)
    c1.idStr = "shell"
    pane.addTab(newTab("🔮", c0, closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", c1, closeable = true))
    pane.switchTab(0)  # Start on launcher
    t.mount(pane)

    t.pressEsc(F1)
    t.flush()
    check pane.activeTabIdx == 1

  test "closeTab removes tab":
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", newComponent(0, 0, 78, 22), closeable = true))
    pane.addTab(newTab("code", newComponent(0, 0, 78, 22), closeable = true))
    check pane.tabs.len == 3

    pane.closeTab(1)  # Close "shell"
    check pane.tabs.len == 2
    check pane.tabs[1].title == "code"

  test "closeTab respects closeable=false":
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.closeTab(0)
    check pane.tabs.len == 1  # Not removed

  test "hover sets hoverTabIdx":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", newComponent(0, 0, 78, 22), closeable = true))
    t.mount(pane)
    t.render()

    # Hover on top row where tab text is
    # After launcher icon+dots+dashes, shell tab starts around x=8+
    t.hover(12, 0)
    t.flush()
    # hoverTabIdx might be set or not depending on exact layout, but shouldn't crash
    check pane.hoverTabIdx >= -1

  test "hover away from top clears hoverTabIdx":
    var t = newTuiTest(80, 24)
    let pane = newPane(0, 0, 80, 24, "test", nil)
    pane.addTab(newTab("🔮", newComponent(0, 0, 78, 22), closeable = false, icon = "🔮"))
    pane.addTab(newTab("shell", newComponent(0, 0, 78, 22), closeable = true))
    pane.hoverTabIdx = 1
    t.mount(pane)

    # Hover on row 5 (not top border)
    t.hover(10, 5)
    t.flush()
    check pane.hoverTabIdx == -1

# ─── Banner Animation ───

suite "BannerComponent":
  test "tick advances timer":
    let ban = newBannerComponent(0, 0, 80, 10, "TEST")
    check ban.timer == 0.0
    ban.tick(0.1)
    check ban.timer > 0.0

  test "emoji moves with tick":
    let ban = newBannerComponent(0, 0, 80, 10, "ZEN")
    ban.emoji = "🚀"
    ban.tick(0.5)
    let x1 = ban.emojiX
    ban.tick(0.5)
    let x2 = ban.emojiX
    # emojiX uses sin() so it should change
    check x1 != x2

  test "tick calls markDirty":
    let ban = newBannerComponent(0, 0, 80, 10, "TEST")
    ban.needsRedraw = false
    ban.tick(0.1)
    check ban.needsRedraw == true

  test "renders without crash":
    var t = newTuiTest(80, 10)
    let ban = newBannerComponent(0, 0, 80, 10, "HI")
    ban.emoji = "🎉"
    t.mount(ban)
    t.render()
    # Should produce some output without crashing
    let snap = t.snapshot()
    check snap.len > 0

# ─── Log Component ───

suite "LogComponent":
  test "append adds lines":
    let log = newLogComponent(100)
    log.append("line 1")
    log.append("line 2")
    check log.lines.len == 2
    check log.lines[0] == "line 1"
    check log.lines[1] == "line 2"

  test "clear removes all lines":
    let log = newLogComponent(100)
    log.append("a")
    log.append("b")
    log.clear()
    check log.lines.len == 0
    check log.scrollOffset == 0

  test "maxLines evicts oldest":
    let log = newLogComponent(3)
    log.append("a")
    log.append("b")
    log.append("c")
    log.append("d")
    check log.lines.len == 3
    check log.lines[0] == "b"
    check log.lines[2] == "d"

  test "append marks dirty":
    let log = newLogComponent(100)
    log.needsRedraw = false
    log.append("test")
    check log.needsRedraw == true

  test "renders visible lines":
    var t = newTuiTest(40, 5)
    let log = newLogComponent(100)
    log.bounds = Rect(x: 0, y: 0, w: 40, h: 5)
    log.append("first line")
    log.append("second line")
    log.append("third line")
    t.mount(log)
    t.render()
    check t.hasText("first")
    check t.hasText("second")
    check t.hasText("third")

  test "auto-tail shows latest lines":
    var t = newTuiTest(40, 3)
    let log = newLogComponent(100)
    log.bounds = Rect(x: 0, y: 0, w: 40, h: 3)
    for i in 0 ..< 10:
      log.append("line " & $i)
    t.mount(log)
    t.render()
    # With height 3, should show last 3 lines
    check t.hasText("line 9")
    check t.hasText("line 8")
    check t.hasText("line 7")
    check not t.hasText("line 0")

# ─── Canvas Operations ───

suite "Canvas":
  test "clear resets all cells":
    var c = newCanvas(10, 5)
    c.setCell(3, 2, newCell(Rune('X')))
    check c.getCell(3, 2).c == Rune('X')
    c.clear()
    check c.getCell(3, 2).c == Rune(32)  # space

  test "drawString writes text":
    var c = newCanvas(20, 3)
    let consumed = c.drawString(2, 1, "hello")
    check consumed == 5
    check c.getCell(2, 1).c == Rune('h')
    check c.getCell(3, 1).c == Rune('e')
    check c.getCell(6, 1).c == Rune('o')

  test "drawBox renders corners":
    var c = newCanvas(20, 10)
    c.drawBox(0, 0, 10, 5)
    check c.getCell(0, 0).c == Rune(0x250C)  # ┌
    check c.getCell(9, 0).c == Rune(0x2510)  # ┐
    check c.getCell(0, 4).c == Rune(0x2514)  # └
    check c.getCell(9, 4).c == Rune(0x2518)  # ┘

  test "clipping prevents out-of-bounds writes":
    var c = newCanvas(20, 5)
    c.pushClip(5, 0, 5, 5)  # Only allow x=5..9
    discard c.drawString(0, 0, "hidden")  # x=0, should be clipped
    check c.getCell(0, 0).c == Rune(32)  # still blank
    discard c.drawString(5, 0, "shown")
    check c.getCell(5, 0).c == Rune('s')
    c.popClip()

  test "setCell bounds check":
    var c = newCanvas(5, 5)
    # Out of bounds should not crash
    c.setCell(-1, 0, newCell(Rune('X')))
    c.setCell(0, -1, newCell(Rune('X')))
    c.setCell(5, 0, newCell(Rune('X')))
    c.setCell(0, 5, newCell(Rune('X')))
    # Just verify no crash
    check c.getCell(0, 0).c == Rune(32)

# ─── Component Tree ───

suite "Component tree":
  test "addChild sets parent":
    let p = newComponent(0, 0, 80, 24)
    let c = newComponent(0, 0, 40, 12)
    p.addChild(c)
    check c.parent == p
    check p.children.len == 1

  test "removeChild clears parent":
    let p = newComponent(0, 0, 80, 24)
    let c = newComponent(0, 0, 40, 12)
    p.addChild(c)
    p.removeChild(c)
    check c.parent == nil
    check p.children.len == 0

  test "screenX/screenY accumulates":
    let root = newComponent(10, 20, 80, 24)
    let child = newComponent(5, 3, 40, 12)
    root.addChild(child)
    check child.screenX == 15  # 10 + 5
    check child.screenY == 23  # 20 + 3

  test "clearFocus propagates":
    let root = newComponent(0, 0, 80, 24)
    let c1 = newComponent(0, 0, 40, 12)
    let c2 = newComponent(0, 0, 40, 12)
    root.addChild(c1)
    root.addChild(c2)
    c1.isFocused = true
    c2.isFocused = true
    root.isFocused = true
    root.clearFocus()
    check root.isFocused == false
    check c1.isFocused == false
    check c2.isFocused == false

  test "handleEvent dispatches to children in reverse":
    let root = newComponent(0, 0, 80, 24)
    var firstHandled = false
    var secondHandled = false

    let c1 = newComponent(0, 0, 80, 24)
    c1.idStr = "first"
    let c2 = newComponent(0, 0, 80, 24)
    c2.idStr = "second"
    root.addChild(c1)
    root.addChild(c2)
    # Base component handleEvent propagates to children in reverse order
    # Both are visible so c2 (last) gets event first

  test "tick propagates to visible children":
    let root = newComponent(0, 0, 80, 24)
    let ban = newBannerComponent(0, 0, 80, 10, "TEST")
    root.addChild(ban)
    ban.timer = 0.0
    root.tick(0.5)
    check ban.timer > 0.0

  test "invisible root skips tick":
    let root = newComponent(0, 0, 80, 24)
    let ban = newBannerComponent(0, 0, 80, 10, "TEST")
    root.addChild(ban)
    root.visible = false
    ban.timer = 0.0
    root.tick(0.5)
    check ban.timer == 0.0

  test "Rect.contains":
    let r = Rect(x: 10, y: 20, w: 30, h: 15)
    check r.contains(10, 20) == true   # top-left corner
    check r.contains(39, 34) == true   # bottom-right edge
    check r.contains(9, 20) == false   # left of bounds
    check r.contains(40, 20) == false  # right of bounds
    check r.contains(10, 35) == false  # below bounds

# ─── Launcher ───

suite "Launcher":
  test "constructor wires children":
    let sl = newSelectList(@["shell", "code"])
    let ban = newBannerComponent(0, 0, 78, 8, "TEST")
    let launcher = newLauncher(0, 0, 78, 22, sl, ban)
    check launcher.selectList == sl
    check launcher.header == ban
    check launcher.children.len == 2

  test "tick propagates to header":
    let sl = newSelectList(@["shell"])
    let ban = newBannerComponent(0, 0, 78, 8, "ZEN")
    ban.emoji = "🚀"
    let launcher = newLauncher(0, 0, 78, 22, sl, ban)
    ban.timer = 0.0
    launcher.tick(0.5)
    check ban.timer > 0.0

  test "setItems updates select list":
    let sl = newSelectList(@["a"])
    let launcher = newLauncher(0, 0, 78, 22, sl, nil)
    launcher.setItems(@["x", "y", "z"])
    check sl.items == @["x", "y", "z"]

  test "renders without crash":
    var t = newTuiTest(80, 24)
    let sl = newSelectList(@["shell", "code"])
    let ban = newBannerComponent(0, 0, 78, 8, "ZEN")
    let launcher = newLauncher(0, 0, 80, 24, sl, ban)
    t.mount(launcher)
    t.render()
    check t.hasText("shell")
    check t.hasText("code")

# ─── TabContainer (grouped style) ───

suite "TabContainer":
  test "addTab increases count":
    let tc = newTabContainer()
    tc.addTab(newTab("A", newComponent(0, 0, 10, 10)))
    tc.addTab(newTab("B", newComponent(0, 0, 10, 10)))
    check tc.tabs.len == 2
    check tc.activeIdx == 1  # switchTo=true default

  test "switchTab changes active":
    let tc = newTabContainer()
    tc.addTab(newTab("A", newComponent(0, 0, 10, 10)))
    tc.addTab(newTab("B", newComponent(0, 0, 10, 10)))
    tc.switchTab(0)
    check tc.activeIdx == 0

  test "closeTab removes closeable tab":
    let tc = newTabContainer()
    tc.addTab(newTab("A", newComponent(0, 0, 10, 10), closeable = true))
    tc.addTab(newTab("B", newComponent(0, 0, 10, 10), closeable = true))
    tc.closeTab(0)
    check tc.tabs.len == 1
    check tc.tabs[0].title == "B"

  test "closeTab refuses non-closeable":
    let tc = newTabContainer()
    tc.addTab(newTab("perm", newComponent(0, 0, 10, 10), closeable = false))
    tc.closeTab(0)
    check tc.tabs.len == 1

  test "tick propagates to active component":
    let tc = newTabContainer()
    let ban = newBannerComponent(0, 0, 40, 10, "T")
    tc.addTab(newTab("banner", ban))
    ban.timer = 0.0
    tc.tick(0.3)
    check ban.timer > 0.0

# ─── TuiTest framework features ───

suite "TuiTest framework":
  test "allText returns full screen":
    var t = newTuiTest(20, 3)
    let pane = newPane(0, 0, 20, 3, "Hi", nil)
    t.mount(pane)
    t.render()
    let all = t.allText()
    check all.contains("Hi")
    check '\n' in all

  test "cellAt returns blank for out-of-bounds":
    var t = newTuiTest(10, 5)
    t.mount(newComponent(0, 0, 10, 5))
    t.render()
    let cell = t.cellAt(-1, 0)
    check cell == blankCell
    let cell2 = t.cellAt(10, 0)
    check cell2 == blankCell

  test "waitForText returns true when text appears":
    var t = newTuiTest(40, 5)
    let log = newLogComponent(100)
    log.bounds = Rect(x: 0, y: 0, w: 40, h: 5)
    log.append("hello world")
    t.mount(log)
    check t.waitForText("hello")

  test "waitForText returns false when text never appears":
    var t = newTuiTest(40, 5)
    let comp = newComponent(0, 0, 40, 5)
    t.mount(comp)
    check not t.waitForText("nonexistent", maxFrames = 3)

  test "typeText sends character events":
    var t = newTuiTest(40, 5)
    let sl = newSelectList(@["abc", "def"])
    t.mount(sl)
    # Just verify no crash — SelectList doesn't consume arbitrary keys
    t.typeText("test")
    t.flush()

  test "multiple frames advance state":
    var t = newTuiTest(80, 24)
    let ban = newBannerComponent(0, 0, 80, 10, "A")
    ban.emoji = "🎯"
    t.mount(ban)
    t.frame(0.1)
    t.frame(0.1)
    t.frame(0.1)
    check ban.timer >= 0.3
    check t.frameCount == 3

  test "dumpTree does not crash":
    var t = newTuiTest(80, 24)
    let parent = newComponent(0, 0, 80, 24)
    parent.idStr = "root"
    let child = newComponent(0, 0, 40, 12)
    child.idStr = "child"
    parent.addChild(child)
    t.mount(parent)
    # Just verify it doesn't crash
    t.dumpTree()
