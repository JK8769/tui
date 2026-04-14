################################
# Imports
################################

import strutils, sequtils, logging
import unicode, terminal
import ./conf, ./text, ./keys, ./terms, ./runes, ./events, ./component, ./canvas, ./colors, ./theme, times, ./signals

################################
# Types and Defines
################################

type InputMode* = enum
  ModeA, ModeB # Mapping from AI/Cmd to generic modes

type ResponseType* = enum
  None, Normal, Cmds, Ctrl, Error

type Response* = object
  case kind*: ResponseType
  of Ctrl, Error:
    str*: string
  of Normal, Cmds:
    texts*: Texts
  of None:
    discard

type InputWidget* = ref object of Component
    mode*: EchoMode
    inputMode*: InputMode
    ps*: tuple[tag: string, pmpt: string, icons: seq[string]]
    buffer*: Texts
    header_raw*: seq[TString] # Renamed from header
    footer*: tuple[sl: seq[TString], ml: seq[TString], ac: seq[TString]]
    mx*, px*: tuple[l: uint, r: uint] # margin and padding (left, right)
    lastEscTime*: float # For double ESC detection
    readProc*: ReadProc
    lastResponse*: Response
    noBorders*: bool
    modeTagA*, modeTagB*: string
    scrollY*: int
    rightHint*: TString
    
    # Signals
    onContentChange*: Signal[int]

################################
# Templates and Functions
################################

template inputWidth*(mx, px: tuple[l: uint, r: uint], promptWidth: uint ): uint =
    let padding = mx.l + mx.r + px.l + px.r + BWIDTH * 2
    if promptWidth > padding: promptWidth - padding else: 1.uint

proc newInputWidget*(
                header: seq[TString], 
                footer: tuple[sl: seq[TString], ml: seq[TString], ac: seq[TString]], 
                ps: tuple[tag: string, pmpt: string, icons: seq[string]],
                mode: EchoMode = Cooked,
                width: uint = 0, # 0 means dynamic
                dynWidth: bool = true, 
                mx: tuple[l: uint, r: uint] = (5, 5),  # Symmetric margins for centered appearance
                px: tuple[l: uint, r: uint] = (0, 0),
                inputMode: InputMode = ModeA,
                readProc: ReadProc = nil,
                noBorders: bool = false,
                modeTagA: string = "A",
                modeTagB: string = "B"
                ): InputWidget =
    let actualWidth = if dynWidth or width == 0: getTermSize().cols else: width
    # Adaptive margins
    var actualMx = mx
    if actualWidth < 40:
      actualMx = (2.uint, 1.uint)
    
    let bWidth = inputWidth(actualMx, px, actualWidth)
    let buffer = newTexts(bWidth)
    
    result = InputWidget(
      header_raw: header, 
      footer: footer, 
      ps: ps, 
      mode: mode, 
      inputMode: inputMode, 
      mx: actualMx, 
      px: px, 
      buffer: buffer, 
      lastEscTime: 0.0, 
      readProc: readProc,
      noBorders: noBorders,
      modeTagA: modeTagA,
      modeTagB: modeTagB,
      onContentChange: newSignal(0)
    )
    
    # Auto-dirty on change
    var self = result
    result.onContentChange.listen(proc() = 
      self.markDirty()
    )
    
    # Initialize base component
    result.visible = true
    result.bounds = Rect(x: 0, y: 0, w: actualWidth.int, h: (buffer.height + 2))

template curText*(p: InputWidget): Text = p.buffer.curText
template curLine*(p: InputWidget): seq[Rune] = p.curText.curLine
template prvTexts*(p: InputWidget): seq[Text] = p.buffer.prvTexts
template prvTexts*(p: InputWidget, idx: int): seq[Text] = p.buffer.prvTexts(idx)
template line(p: InputWidget, l: tuple[idx: int, ln: int]): seq[Rune] = p.buffer.line(l.idx, l.ln)
template lineNum(p: InputWidget, l: tuple[idx: int, ln: int]): int = p.prvTexts(l.idx).foldl(a + b.len, 0) + l.ln
template curLineNum*(p: InputWidget): int = p.prvTexts.foldl(a + b.len, 0) + p.curText.ln  

template borderColor(p: InputWidget): TuiColor =
  if p.isFocused: activeTheme.borderFocused else: activeTheme.borderDefault

template isEmpty*(p: InputWidget): bool = (p.buffer.txs.len == 1) and (p.curText.len == 1) and (p.curLine.len == 0)     
template isMultiLine*(p: InputWidget): bool = (p.buffer.txs.len > 1) or (p.curText.len > 1)
template barWidth*(p: InputWidget): uint = (p.buffer.width + p.px.l + p.px.r) 
template text(p: InputWidget, idx: int): Text = p.buffer.txs[idx]

template alignLineNum*(p: InputWidget, ln: int): string = 
  let tag = if ln == 0: (if p.inputMode == ModeA: p.modeTagA else: p.modeTagB) else: ($ln)
  let tagWidth = tag.toRunes.width
  if tagWidth < p.mx.l:
    (" " * (p.mx.l - tagWidth)) & tag
  else:
    tag

#-----------------------------------------
# drawing procs 
#-----------------------------------------


proc echo(s: string, m: EchoMode) =
  if m == Silent: return
  stdout.write(s)
  stdout.write("\r\n")

proc echo(s: seq[TString], m: EchoMode) =
  if m == Silent: return
  terms.write(s)
  stdout.write("\r\n")

proc write(s: string, m: EchoMode) =
    if m == Silent: return
    stdout.write(s)

proc write(s: seq[TString], m: EchoMode) =
    if m == Silent: return
    terms.write(s)

proc drawHeadCanvas*(p: InputWidget, canvas: var Canvas, offset: uint = 5) =
    if p.noBorders and not p.isFocused:
      var x = p.bounds.x
      let y = p.bounds.y
      # Fill with spaces to clear background
      for i in 0 ..< p.bounds.w:
        canvas.setCell(x + i, y, newCell(Rune(' ')))
      return

    let (ml, mr) = (" " * p.mx.l, " " * p.mx.r)
    let (cl, cr) = ($BORDER[1], $BORDER[2])
    let header_width = p.header_raw.width.int
    let hbarWidth = max(0, p.barWidth.int - header_width)
    let off = min(hbarWidth, offset.int)
    let (bar_l, bar_r) = ($BORDER[^1] * off.uint, $BORDER[^1] * (hbarWidth - off).uint)
    
    var x = p.bounds.x
    var y = p.bounds.y
    x += canvas.drawString(x, y, ml, p.borderColor)
    x += canvas.drawString(x, y, cl, p.borderColor)
    x += canvas.drawString(x, y, bar_l, p.borderColor)
    # Draw TStrings
    for ts in p.header_raw:
      x += canvas.drawString(x, y, ts.str, ts.fg, ts.bg, ts.styles)
    x += canvas.drawString(x, y, bar_r, p.borderColor)
    x += canvas.drawString(x, y, cr, p.borderColor)
    discard canvas.drawString(x, y, mr, p.borderColor)

proc drawFooterCanvas*(p: InputWidget, canvas: var Canvas, offset: uint = 5) =
    if p.noBorders and not p.isFocused:
      var x = p.bounds.x
      # Footer is at the bottom of the widget bounds
      let y = p.bounds.y + p.bounds.h - 1
      # Fill with spaces to clear background
      for i in 0 ..< p.bounds.w:
        canvas.setCell(x + i, y, newCell(Rune(' ')))
      return

    let (ml, mr) = (" " * p.mx.l, " " * p.mx.r)
    let (cl, cr) = ($BORDER[3], $BORDER[4])
    let footer = if p.isMultiLine: p.footer.ml else: p.footer.sl
    let footer_width = footer.width.int
    let fbarWidth = max(0, p.barWidth.int - footer_width)
    let off = min(fbarWidth, offset.int)
    let (bar_l, bar_r) = ($BORDER[^1] * (fbarWidth - off).uint, $BORDER[^1] * off.uint)
    
    let y = p.bounds.y + p.bounds.h - 1
    var x = p.bounds.x
    x += canvas.drawString(x, y, ml, p.borderColor)
    x += canvas.drawString(x, y, cl, p.borderColor)
    x += canvas.drawString(x, y, bar_l, p.borderColor)
    for ts in footer:
      x += canvas.drawString(x, y, ts.str, ts.fg, ts.bg, ts.styles)
    x += canvas.drawString(x, y, bar_r, p.borderColor)
    x += canvas.drawString(x, y, cr, p.borderColor)
    discard canvas.drawString(x, y, mr, p.borderColor)

proc drawLineCanvas*(p: InputWidget, canvas: var Canvas, y: int, l: tuple[idx: int, ln: int] = (0, 0), curLine: bool = false) =
  let isEmptyLine = l.idx == -1
  let line = if isEmptyLine: newSeq[Rune]() elif curLine: p.curLine else: p.line(l)
  
  var x = p.bounds.x
  x += canvas.drawString(x, y, " " * p.mx.l, p.borderColor)
  if not p.noBorders or p.isFocused:
    x += canvas.drawString(x, y, $BORDER[0], p.borderColor)
  else:
    x += canvas.drawString(x, y, " ") # Add small spacer (actual space)
  x += canvas.drawString(x, y, " " * p.px.l)
  
  if p.isEmpty and not isEmptyLine:
    x += canvas.drawString(x, y, p.ps.pmpt.toRunes.alignLeft(p.buffer.width), colorWhite(), colorDefault(), {styleItalic, styleDim})
  else:
    x += canvas.drawString(x, y, line.alignLeft(p.buffer.width), colorWhite())
  
  # Draw rightHint if this is the active line
  if p.rightHint.str.len > 0 and curLine:
    let hintRunes = p.rightHint.str.toRunes
    let hW = hintRunes.width.int
    let hintX = p.bounds.x + p.mx.l.int + (if not p.noBorders or p.isFocused: 1 else: 0) + p.px.l.int + p.buffer.width.int - hW
    discard canvas.drawString(hintX, y, p.rightHint.str, p.rightHint.fg, p.rightHint.bg, p.rightHint.styles)
  
  let icon = if p.isMultiLine:  p.ps.icons[1] else: p.ps.icons[0]
  let pr = if not isEmptyLine and l.idx == 0 and l.ln == 0: icon.toRunes.alignLeft(p.px.r) else: " " * p.px.r
  x += canvas.drawString(x, y, pr, colorDefault(), colorDefault(), {styleDim})
  
  if not p.noBorders or p.isFocused:
    x += canvas.drawString(x, y, $BORDER[0], p.borderColor)
  else:
    x += canvas.drawString(x, y, " ")
  
  # Draw right margin
  let mr = " " * p.mx.r
  discard canvas.drawString(x, y, mr, p.borderColor)

proc scrollToCursor*(p: var InputWidget) =
  # Calculate absolute Y of cursor line
  var cursorLineY = 0
  for tidx, t in p.buffer.txs:
    if tidx < p.buffer.idx:
      cursorLineY += t.len
    elif tidx == p.buffer.idx:
      cursorLineY += t.ln
      break
  
  let visibleHeight = p.bounds.h - 2 # Height minus header and footer
  if visibleHeight <= 0: return

  # Ensure cursorLineY is within [scrollY, scrollY + visibleHeight - 1]
  if cursorLineY < p.scrollY:
    p.scrollY = cursorLineY
  elif cursorLineY >= p.scrollY + visibleHeight:
    p.scrollY = cursorLineY - visibleHeight + 1

method render*(self: InputWidget, canvas: var Canvas) =
    if not self.visible: return
    
    var p = self
    p.scrollToCursor()

    self.drawHeadCanvas(canvas)
    
    let visibleHeight = self.bounds.h - 2
    var currentY = self.bounds.y + 1
    var linesToSkip = self.scrollY
    var linesDrawn = 0

    for tidx, t in self.buffer.txs:
      for ln in 0 ..< t.len:
        if linesToSkip > 0:
          dec linesToSkip
          continue
          
        if linesDrawn < visibleHeight:
          let isCur = (tidx == self.buffer.idx and ln == t.ln)
          self.drawLineCanvas(canvas, currentY, l = (tidx, ln), curLine = isCur)
          inc currentY
          inc linesDrawn
        else:
          break
      if linesDrawn >= visibleHeight: break
        
    # Fill remaining vertical space with empty lines that have borders
    while linesDrawn < visibleHeight:
        self.drawLineCanvas(canvas, currentY, l = (-1, -1), curLine = false)
        inc currentY
        inc linesDrawn

    self.drawFooterCanvas(canvas)

method getCursor*(self: InputWidget): (int, int) =
  if not self.isFocused: return (-1, -1)
  
  var p = self
  p.scrollToCursor()
  
  var currentY = self.bounds.y + 1
  var absoluteLineY = 0
  for tidx, t in self.buffer.txs:
    for ln in 0 ..< t.len:
      # Found the active line
      if tidx == self.buffer.idx and ln == t.ln:
         let relativeY = absoluteLineY - self.scrollY
         if relativeY < 0 or relativeY >= (self.bounds.h - 2):
           return (-1, -1) # Out of scroll view

         let startX = self.bounds.x + self.mx.l.int + (if self.noBorders: 1 else: 1) + self.px.l.int
         let cursorX = startX + t.curLineLwidthCached.int
         return (cursorX, currentY + relativeY)
      absoluteLineY += 1
  return (-1, -1)

# Removed cursorShift

#-----------------------------------------
# render procs 
#-----------------------------------------

proc renderLeft*(p: var InputWidget) =
  discard p.buffer.moveCursor(Direction(kind: Dx, dx: Left))

proc renderRight*(p: var InputWidget) =
  discard p.buffer.moveCursor(Direction(kind: Dx, dx: Right))

proc renderUp*(p: var InputWidget) =
  discard p.buffer.moveCursor(Direction(kind: Dy, dy: Up))

proc renderDown*(p: var InputWidget) =
  discard p.buffer.moveCursor(Direction(kind: Dy, dy: Down))

proc renderHome*(p: var InputWidget) =
  p.curText.moveToLineBegin()

proc renderEnd*(p: var InputWidget) =
  p.curText.moveToLineEnd()

proc renderWordLeft*(p: var InputWidget) =
  discard p.buffer.moveWordLeft()

proc renderWordRight*(p: var InputWidget) =
  discard p.buffer.moveWordRight()

proc `<`(a, b: tuple[idx: int, ln: int]): bool =
  if a.idx < b.idx: true
  elif a.idx > b.idx: false
  else: a.ln < b.ln

# renderUpdate is now implicitly handled by the next global render() call

proc renderInsert*(p: var InputWidget, r: seq[Rune]) =
  discard p.buffer.insert(r)

proc renderDelete*(p: var InputWidget, dir: DirectionX = Left) =
  if p.buffer.canDelete(dir):
    discard p.buffer.delete(dir)

proc escSeqHandler*(p: var InputWidget, escSeq: EscapeSequence) =
  case escSeq
  of Left: p.renderLeft()
  of Right: p.renderRight()
  of Up: p.renderUp()
  of Down: p.renderDown()
  of Delete: p.renderDelete(Right)
  of Home: p.renderHome()
  of End: p.renderEnd()

  of WordLeft: p.renderWordLeft()
  of WordRight: p.renderWordRight()
  of PasteBegin: p.renderInsert(getPaste(p.readProc))
  of PasteEnd: discard 
  of EscKey: discard
  else: discard
  
  # Trigger signal for any handled change
  p.onContentChange.val = p.onContentChange.val + 1

method resize*(p: InputWidget, w, h: int) =
  procCall component.Component(p).resize(w, h)
  # Adaptive margins - keep symmetric for centered appearance
  if w < 40:
    p.mx = (2.uint, 2.uint)  # Symmetric for small screens
  else:
    p.mx = (5.uint, 5.uint)  # Symmetric for normal screens

  let bWidth = inputWidth(p.mx, p.px, w.uint)
  p.buffer.width = bWidth
  # Internal Text objects also have a cols limit
  for i in 0 ..< p.buffer.txs.len:
    p.buffer.txs[i].rc.cols = bWidth

method handleEvent*(self: InputWidget, ev: TuiEvent): bool =
  if not self.isFocused: 
    # logInfo("InputWidget: IGNORING event (not focused)")
    return false
  
  var p = self
  p.lastResponse = Response(kind: None)
  # logInfo("InputWidget: handleEvent kind=" & $ev.kind)
  case ev.kind
  of Key:
    if ev.str.len == 0: return false
    let c = ev.str[0]

    case c
    of CTRL_S: 
      p.lastResponse = Response(kind: Normal, texts: p.buffer)
      return true
    of CTRL_Q: 
      p.lastResponse = Response(kind: Ctrl, str: "exit")
      return true
    of TAB: 
      p.lastResponse = Response(kind: Ctrl, str: "tab")
      return true
    of ENTER:
      if p.isEmpty: 
        p.lastResponse = Response(kind: Ctrl, str: "enter")
      else: 
        p.lastResponse = Response(kind: Normal, texts: p.buffer)
      return true
    of BACKSPACE, BACKSPACE_ALT: 
      p.renderDelete(Left)
      p.onContentChange.val = p.onContentChange.val + 1
      return true
    else:
      if ord(c) > 31: 
         p.renderInsert(ev.str.toRunes)
         p.onContentChange.val = p.onContentChange.val + 1
         return true
  of Esc:
    case ev.esq
    of AltEnter:
      p.renderInsert(($NEWLINE).toRunes)
      return true
    of Up, Down, Left, Right:
      if p.isEmpty: 
        p.lastResponse = Response(kind: Ctrl, str: ($ev.esq).toLowerAscii)
        return true
      else: 
        p.escSeqHandler(ev.esq)
        return true
    of EscKey, DoubleEsc:
      let now = cpuTime()
      if ev.esq == DoubleEsc or (now - p.lastEscTime < 0.3 and p.isEmpty == false):
        p.buffer = newTexts(p.buffer.width)
        p.lastEscTime = 0.0
        p.lastResponse = Response(kind: Error, str: "cleared")
        return true
      p.lastEscTime = now
      return true
    else: 
      p.escSeqHandler(ev.esq)
      return true
  of Paste:
    p.renderInsert(ev.str.toRunes)
    return true
  else: discard
  return false

