import terminal, unicode
import ./runes, ./colors

type
  Cell* = object
    c*: Rune
    fg*: TuiColor
    bg*: TuiColor
    styles*: set[Style]
    isPlaceholder*: bool # Used for width > 1 characters

  GraphicsOp* = object
    x*, y*: int
    data*: string
    z*: int

  ClipRect* = object
    x*, y*, w*, h*: int

  Canvas* = ref object
    width*, height*: int
    grid*: seq[seq[Cell]]
    graphics*: seq[GraphicsOp]
    clipStack*: seq[ClipRect]

proc `==`*(a, b: Cell): bool =
  return a.c == b.c and a.fg == b.fg and a.bg == b.bg and a.styles == b.styles and a.isPlaceholder == b.isPlaceholder

proc newCell*(c: Rune = Rune(32), fg: TuiColor = colorDefault(), bg: TuiColor = colorDefault(), styles: set[Style] = {}, isPlaceholder: bool = false): Cell =
  Cell(c: c, fg: fg, bg: bg, styles: styles, isPlaceholder: isPlaceholder)

proc newCanvas*(w, h: int): Canvas =
  var grid = newSeq[seq[Cell]](h)
  for r in 0 ..< h:
    grid[r] = newSeq[Cell](w)
    for c in 0 ..< w:
      grid[r][c] = newCell()
  Canvas(width: w, height: h, grid: grid, graphics: @[], clipStack: @[])

const blankCell* = Cell(c: Rune(32), fg: TuiColor(kind: Default), bg: TuiColor(kind: Default), styles: {}, isPlaceholder: false)

proc clear*(self: Canvas) =
  # Build a blank row template on first use, copyMem for subsequent rows
  if self.width > 0:
    let rowBytes = self.width * sizeof(Cell)
    # Fill first row cell by cell
    for c in 0 ..< self.width:
      self.grid[0][c] = blankCell
    # Blast remaining rows from the template
    for r in 1 ..< self.height:
      copyMem(addr self.grid[r][0], addr self.grid[0][0], rowBytes)
  self.graphics.setLen(0)
  self.clipStack.setLen(0)

proc pushClip*(self: Canvas, x, y, w, h: int) =
  ## Push a clip rect. Subsequent draws are constrained to the intersection
  ## of all active clip rects and the canvas bounds.
  self.clipStack.add(ClipRect(x: x, y: y, w: w, h: h))

proc popClip*(self: Canvas) =
  ## Pop the most recent clip rect.
  if self.clipStack.len > 0:
    self.clipStack.setLen(self.clipStack.len - 1)

proc isClipped(self: Canvas, x, y: int): bool {.inline.} =
  ## Returns true if (x, y) is outside any active clip rect.
  for i in 0 ..< self.clipStack.len:
    let c = self.clipStack[i]
    if x < c.x or x >= c.x + c.w or y < c.y or y >= c.y + c.h:
      return true
  return false

proc setCell*(self: Canvas, x, y: int, cell: Cell) =
  if x >= 0 and x < self.width and y >= 0 and y < self.height:
    if self.isClipped(x, y): return
    self.grid[y][x] = cell

proc getCell*(self: Canvas, x, y: int): Cell =
  if x >= 0 and x < self.width and y >= 0 and y < self.height:
    return self.grid[y][x]
  return newCell()

proc addGraphic*(self: var Canvas, x, y: int, data: string, z: int = 0) =
  self.graphics.add(GraphicsOp(x: x, y: y, data: data, z: z))

proc drawChar*(self: Canvas, x, y: int, c: Rune, fg: TuiColor = colorDefault(), bg: TuiColor = colorDefault(), styles: set[Style] = {}) =
  if x < 0 or x >= self.width or y < 0 or y >= self.height: return
  
  let w = c.width.int
  self.setCell(x, y, newCell(c, fg, bg, styles))
  
  # Mark subsequent cells as placeholders
  for i in 1 ..< w:
    if x + i < self.width:
      self.setCell(x + i, y, newCell(isPlaceholder = true))

proc drawString*(self: Canvas, x, y: int, s: string, fg: TuiColor = colorDefault(), bg: TuiColor = colorDefault(), styles: set[Style] = {}): int =
  var curX = x
  let runes = s.toRunes
  var i = 0
  while i < runes.len:
    let r = runes[i]
    if r.width == 0:
      i += 1
      continue
    # FE0F after base char → emoji presentation, force 2 cells wide
    var w = r.width.int
    if i + 1 < runes.len and runes[i + 1].int == 0xFE0F:
      w = max(w, 2)
      i += 1  # skip FE0F
    self.drawChar(curX, y, r, fg, bg, styles)
    # If forced wider than drawChar's placeholder range, add extra placeholders
    let rw = r.width.int
    for j in rw ..< w:
      if curX + j < self.width:
        self.setCell(curX + j, y, newCell(isPlaceholder = true))
    curX += w
    i += 1
  return curX - x

proc blit*(self: var Canvas, x, y: int, other: Canvas) =
  ## Draw another canvas onto this one at position (x, y)
  # 1. Grid Cells
  for r in 0 ..< other.height:
    for c in 0 ..< other.width:
      self.setCell(x + c, y + r, other.grid[r][c])
      
  # 2. Graphics Ops (Offset coordinates)
  for op in other.graphics:
    self.addGraphic(x + op.x, y + op.y, op.data, op.z)

proc drawBox*(self: Canvas, x, y, w, h: int, fg: TuiColor = colorDefault(), bg: TuiColor = colorDefault(), styles: set[Style] = {}) =
  if w < 2 or h < 2: return
  
  let h_sym = "─".toRunes[0]
  let v_sym = "│".toRunes[0]
  let tl_sym = "┌".toRunes[0]
  let tr_sym = "┐".toRunes[0]
  let bl_sym = "└".toRunes[0]
  let br_sym = "┘".toRunes[0]
  
  # Corners
  self.drawChar(x, y, tl_sym, fg, bg, styles)
  self.drawChar(x + w - 1, y, tr_sym, fg, bg, styles)
  self.drawChar(x, y + h - 1, bl_sym, fg, bg, styles)
  self.drawChar(x + w - 1, y + h - 1, br_sym, fg, bg, styles)
  
  # Borders
  for i in 1 ..< w - 1:
      self.drawChar(x + i, y, h_sym, fg, bg, styles)
      self.drawChar(x + i, y + h - 1, h_sym, fg, bg, styles)
      
  for i in 1 ..< h - 1:
      self.drawChar(x, y + i, v_sym, fg, bg, styles)
      self.drawChar(x + w - 1, y + i, v_sym, fg, bg, styles)
