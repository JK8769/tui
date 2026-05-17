## tui/testing — Playwright-style test framework for TUI components.
##
## Renders to an in-memory canvas, injects synthetic events,
## and provides assertions on rendered content.
##
## Usage:
##   import tui/testing
##
##   test "launcher shows apps":
##     var t = newTuiTest(80, 24)
##     let pane = newPane(0, 0, 80, 24, "test", myComponent)
##     t.mount(pane)
##     t.render()
##     check t.textAt(5).contains("shell")
##     t.click(20, 5)
##     t.render()
##     check t.textAt(0).contains("shell")

import ./[engine, component, canvas, events, keys, terms, colors]
import unicode, strutils, terminal

type
  TuiTest* = ref object
    engine*: TuiEngine
    root*: Component
    width*, height*: int
    frameCount*: int
    events: seq[TuiEvent]  ## Queued events to process

# ─── Setup ───

proc newTuiTest*(w, h: int): TuiTest =
  TuiTest(
    engine: newTuiEngine(w, h),
    root: nil,
    width: w,
    height: h,
    frameCount: 0,
    events: @[]
  )

proc mount*(self: TuiTest, root: Component) =
  ## Set the root component and do initial resize.
  self.root = root
  root.resize(self.width, self.height)

proc resize*(self: TuiTest, w, h: int) =
  self.width = w
  self.height = h
  self.engine.resize(w, h)
  if self.root != nil:
    self.root.resize(w, h)

# ─── Rendering ───

proc render*(self: TuiTest) =
  ## Render one frame: clear canvas, render root, reconcile (to update previous).
  if self.root == nil: return
  self.engine.current.clear()
  self.root.render(self.engine.current)
  # Don't write to stdout — just swap buffers for diffing
  swap(self.engine.current, self.engine.previous)
  inc self.frameCount

proc tick*(self: TuiTest, dt: float = 0.016) =
  ## Advance animations by dt seconds.
  if self.root != nil:
    self.root.tick(dt)

proc flush*(self: TuiTest)
  ## Forward declaration

proc frame*(self: TuiTest, dt: float = 0.016) =
  ## Process queued events, tick, and render — one full frame.
  self.flush()
  self.tick(dt)
  self.render()

# ─── Canvas Reading ───

proc grid*(self: TuiTest): seq[seq[Cell]] =
  ## Access the last rendered grid (previous after swap).
  self.engine.previous.grid

proc cellAt*(self: TuiTest, x, y: int): Cell =
  ## Get a single cell from the last rendered frame.
  if y >= 0 and y < self.height and x >= 0 and x < self.width:
    return self.grid[y][x]
  return blankCell

proc textAt*(self: TuiTest, y: int, x0: int = 0, x1: int = -1): string =
  ## Extract visible text from a row (skipping placeholders).
  ## x1 = -1 means until end of row.
  if y < 0 or y >= self.height: return ""
  let endX = if x1 < 0: self.width else: min(x1, self.width)
  let row = self.grid[y]
  for x in x0 ..< endX:
    if x < row.len and not row[x].isPlaceholder:
      result.add($row[x].c)

proc allText*(self: TuiTest): string =
  ## Dump the entire screen as text (rows joined by newlines).
  for y in 0 ..< self.height:
    if y > 0: result.add('\n')
    result.add(self.textAt(y))

proc snapshot*(self: TuiTest): string =
  ## Dump screen with row numbers for debugging.
  for y in 0 ..< self.height:
    let lineNum = align($y, 3)
    let text = self.textAt(y).strip(leading = false)
    result.add(lineNum & "│" & text & "\n")

proc findText*(self: TuiTest, needle: string): (int, int) =
  ## Find first occurrence of text on screen. Returns (x, y) or (-1, -1).
  for y in 0 ..< self.height:
    let row = self.textAt(y)
    let idx = row.find(needle)
    if idx >= 0:
      return (idx, y)
  return (-1, -1)

proc hasText*(self: TuiTest, needle: string): bool =
  ## Check if text appears anywhere on screen.
  let (x, y) = self.findText(needle)
  return x >= 0

proc textContains*(self: TuiTest, y: int, needle: string): bool =
  ## Check if a specific row contains text.
  self.textAt(y).contains(needle)

# ─── Style Reading ───

proc fgAt*(self: TuiTest, x, y: int): TuiColor =
  self.cellAt(x, y).fg

proc bgAt*(self: TuiTest, x, y: int): TuiColor =
  self.cellAt(x, y).bg

proc stylesAt*(self: TuiTest, x, y: int): set[Style] =
  self.cellAt(x, y).styles

proc isBold*(self: TuiTest, x, y: int): bool =
  styleBright in self.stylesAt(x, y)

proc isDim*(self: TuiTest, x, y: int): bool =
  styleDim in self.stylesAt(x, y)

# ─── Event Injection ───

proc sendEvent*(self: TuiTest, ev: TuiEvent) =
  ## Queue an event for processing on next flush.
  self.events.add(ev)

proc flush*(self: TuiTest) =
  ## Process all queued events through the root component.
  if self.root == nil: return
  for ev in self.events:
    discard self.root.handleEvent(ev)
  self.events.setLen(0)

proc click*(self: TuiTest, x, y: int, button: int = 0) =
  ## Simulate a mouse click (1-based coordinates like terminal).
  let ev = TuiEvent(kind: Mouse, x: x + 1, y: y + 1, down: true,
                    motion: false, button: button,
                    shift: false, ctrl: false, alt: false)
  self.sendEvent(ev)

proc mouseUp*(self: TuiTest, x, y: int, button: int = 0) =
  let ev = TuiEvent(kind: Mouse, x: x + 1, y: y + 1, down: false,
                    motion: false, button: button,
                    shift: false, ctrl: false, alt: false)
  self.sendEvent(ev)

proc hover*(self: TuiTest, x, y: int) =
  ## Simulate mouse hover (motion without button press).
  let ev = TuiEvent(kind: Mouse, x: x + 1, y: y + 1, down: false,
                    motion: true, button: 3,  # no button
                    shift: false, ctrl: false, alt: false)
  self.sendEvent(ev)

proc rightClick*(self: TuiTest, x, y: int) =
  self.click(x, y, button = 2)

proc typeText*(self: TuiTest, text: string) =
  ## Send each character as a Key event.
  for r in text.toRunes:
    let ev = TuiEvent(kind: Key, str: $r)
    self.sendEvent(ev)

proc press*(self: TuiTest, key: string) =
  ## Send a special key: "enter", "backspace", "tab", "escape", etc.
  let ev = case key.toLower()
    of "enter", "return": TuiEvent(kind: Key, str: $ENTER)
    of "backspace": TuiEvent(kind: Key, str: $BACKSPACE)
    of "tab": TuiEvent(kind: Key, str: $TAB)
    of "ctrl+s": TuiEvent(kind: Key, str: $CTRL_S)
    of "ctrl+q": TuiEvent(kind: Key, str: $CTRL_Q)
    of "ctrl+r": TuiEvent(kind: Key, str: $CTRL_R)
    of "ctrl+h": TuiEvent(kind: Key, str: $CTRL_H)
    of "ctrl+v": TuiEvent(kind: Key, str: $CTRL_V)
    else: TuiEvent(kind: Key, str: key)
  self.sendEvent(ev)

proc pressEsc*(self: TuiTest, esq: EscapeSequence) =
  ## Send an escape sequence (Up, Down, Left, Right, Delete, F1-F12, etc.)
  let ev = TuiEvent(kind: Esc, esq: esq)
  self.sendEvent(ev)

proc pressUp*(self: TuiTest) = self.pressEsc(Up)
proc pressDown*(self: TuiTest) = self.pressEsc(Down)
proc pressLeft*(self: TuiTest) = self.pressEsc(Left)
proc pressRight*(self: TuiTest) = self.pressEsc(Right)

# ─── Component Queries ───

proc find*(self: TuiTest, idStr: string): Component =
  ## Find a component by idStr in the tree.
  proc search(c: Component): Component =
    if c == nil: return nil
    if c.idStr == idStr: return c
    for child in c.children:
      let found = search(child)
      if found != nil: return found
    return nil
  return search(self.root)

proc isFocused*(self: TuiTest, idStr: string): bool =
  let c = self.find(idStr)
  return c != nil and c.isFocused

proc isVisible*(self: TuiTest, idStr: string): bool =
  let c = self.find(idStr)
  return c != nil and c.visible

proc isDirty*(self: TuiTest, idStr: string): bool =
  let c = self.find(idStr)
  return c != nil and c.needsRedraw

# ─── Waiting / Assertions ───

proc waitFor*(self: TuiTest, predicate: proc(): bool, maxFrames: int = 60): bool =
  ## Tick + render frames until predicate is true (or maxFrames reached).
  for i in 0 ..< maxFrames:
    self.frame()
    if predicate():
      return true
  return false

proc waitForText*(self: TuiTest, needle: string, maxFrames: int = 60): bool =
  ## Wait until text appears on screen.
  self.waitFor(proc(): bool = self.hasText(needle), maxFrames)

# ─── Debug ───

proc dump*(self: TuiTest) =
  ## Print snapshot to stderr (for test debugging).
  stderr.write(self.snapshot())
  stderr.write("---\n")

proc dumpTree*(self: TuiTest) =
  ## Print component tree to stderr.
  proc walk(c: Component, indent: int) =
    if c == nil: return
    let name = if c.idStr.len > 0: c.idStr else: $c.type
    let dirty = if c.needsRedraw: "●" else: "○"
    let b = c.bounds
    stderr.write("  ".repeat(indent) & dirty & " " & name &
                 " (" & $b.x & "," & $b.y & " " & $b.w & "x" & $b.h & ")\n")
    for child in c.children:
      walk(child, indent + 1)
  walk(self.root, 0)
