import terminal, unicode, strutils
import ./canvas, ./runes, ./terms, ./component, ./colors

type
  TuiEngine* = ref object
    width*, height*: int
    current*, previous*: Canvas

proc newTuiEngine*(w, h: int): TuiEngine =
  TuiEngine(
    width: w,
    height: h,
    current: newCanvas(w, h),
    previous: newCanvas(w, h)
  )

proc resize*(self: TuiEngine, w, h: int) =
  self.width = w
  self.height = h
  self.current = newCanvas(w, h)
  self.previous = newCanvas(w, h)
  
  # Force full redraw: Poison 'previous' so it differs from 'current'
  for r in 0 ..< h:
    for c in 0 ..< w:
      self.previous.grid[r][c].fg = colorStandard(31) # Sentinel (Red)

proc writeStyled(styles: set[Style], bg, fg: TuiColor, text: string) =
  var seq = "\e[0" # Reset first
  
  let styleStr = stylesToAnsi(styles)
  if styleStr.len > 0: seq.add(";" & styleStr)
  
  seq.add(";" & fg.ansi(false))
  seq.add(";" & bg.ansi(true))
  
  seq.add("m")
  stdout.write(seq)
  stdout.write(text)
  stdout.write("\e[0m") # Reset after segment

proc reconcile*(self: TuiEngine) =
  ## Diff the current canvas against the previous one and update the terminal.
  for y in 0 ..< self.height:
    var x = 0
    while x < self.width:
      let curr = self.current.grid[y][x]
      let prev = self.previous.grid[y][x]
      
      if curr.isPlaceholder:
        # Skip this cell, it's occupied by a wide character at (x-1, y)
        x += 1
        continue

      if curr != prev:
        # Move cursor to start of change
        stdout.write("\e[" & $(y+1) & ";" & $(x+1) & "H")
        
        # Accumulate contiguous changed cells with same styles
        var segment = ""
        let segStyles = curr.styles
        let segFg = curr.fg
        let segBg = curr.bg
        
        while x < self.width:
          let c = self.current.grid[y][x]
          let p = self.previous.grid[y][x]
          # Stop if cell didn't change OR styles changed (need new segment)
          # OR if we hit a placeholder (which belongs to a new wide char)
          if c == p or c.styles != segStyles or c.fg != segFg or c.bg != segBg or (x > 0 and c.isPlaceholder):
            break
            
          segment.add($c.c)
          x += 1
          
        writeStyled(segStyles, segBg, segFg, segment)
      else:
        x += 1
  
  # Graphics Overlay Pass
  for op in self.current.graphics:
      # Move cursor to absolute position (1-based)
      stdout.write("\e[" & $(op.y + 1) & ";" & $(op.x + 1) & "H")
      stdout.write(op.data)

  stdout.flushFile()
  
  # Swap buffers: previous becomes the one we just rendered
  # current becomes the old previous (which we will clear and reuse next frame)
  swap(self.current, self.previous)

proc render*(self: TuiEngine, root: Component) =
  self.current.clear()
  # echo "Engine Render Root"
  root.render(self.current)
  self.reconcile()
