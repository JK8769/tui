################################
# Imports
################################

import strutils, sequtils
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

type
  HubAlign* = enum
    haLeft, haRight

  HubItem* = object
    text*: string
    fg*: TuiColor
    styles*: set[Style]
    align*: HubAlign
    id*: string
    onClick*: proc() {.closure, gcsafe.}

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
    maskChar*: string # Character shown in Masked mode (default "●")

    # Hub bar (optional row inside the input box)
    hubItems*: seq[HubItem]
    hubVisible*: bool
    hubClickRanges*: seq[tuple[x1, x2: int, id: string]] # Computed during render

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
      maskChar: "●",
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

proc drawHubCanvas*(p: InputWidget, canvas: var Canvas) =
    ## Render the hub bar as the last content row inside the input box (no separator).
    ## Layout matches drawLineCanvas: margin │ px.l │ buffer.width │ px.r │ margin
    if not p.hubVisible or p.hubItems.len == 0: return

    let y = p.bounds.y + p.bounds.h - 2 # Row just above the footer
    var x = p.bounds.x

    # Left margin
    x += canvas.drawString(x, y, " " * p.mx.l, p.borderColor)
    # Left border
    if not p.noBorders or p.isFocused:
      x += canvas.drawString(x, y, $BORDER[0], p.borderColor)
    else:
      x += canvas.drawString(x, y, " ")
    # Left padding
    x += canvas.drawString(x, y, " " * p.px.l)

    # Content area = buffer.width (same as text lines)
    let contentX = x
    let contentW = p.buffer.width.int

    # Fill content area with spaces
    discard canvas.drawString(contentX, y, " ".repeat(contentW))

    # Collect left-aligned and right-aligned items
    var leftItems, rightItems: seq[HubItem]
    for item in p.hubItems:
      if item.align == haLeft: leftItems.add(item)
      else: rightItems.add(item)

    # Track click ranges
    p.hubClickRanges.setLen(0)

    # Draw left-aligned items from left edge of content area
    var lx = contentX
    for item in leftItems:
      let w = canvas.drawString(lx, y, item.text, item.fg, colorDefault(), item.styles)
      p.hubClickRanges.add((x1: lx, x2: lx + w - 1, id: item.id))
      lx += w + 1

    # Draw right-aligned items from right edge of content area
    var rx = contentX + contentW
    for i in countdown(rightItems.len - 1, 0):
      let item = rightItems[i]
      let tw = item.text.toRunes.width.int
      let drawX = rx - tw
      discard canvas.drawString(drawX, y, item.text, item.fg, colorDefault(), item.styles)
      p.hubClickRanges.add((x1: drawX, x2: drawX + tw - 1, id: item.id))
      rx = drawX - 1

    x = contentX + contentW

    # Right padding
    x += canvas.drawString(x, y, " " * p.px.r)
    # Right border
    if not p.noBorders or p.isFocused:
      x += canvas.drawString(x, y, $BORDER[0], p.borderColor)
    else:
      x += canvas.drawString(x, y, " ")
    # Right margin
    discard canvas.drawString(x, y, " " * p.mx.r, p.borderColor)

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
  elif p.mode == Masked and line.len > 0:
    let masked = p.maskChar.repeat(line.len).toRunes.alignLeft(p.buffer.width)
    x += canvas.drawString(x, y, masked, colorWhite())
  else:
    x += canvas.drawString(x, y, line.alignLeft(p.buffer.width), colorWhite())
  
  # Draw rightHint if this is the active line (suppress in masked mode)
  if p.rightHint.str.len > 0 and curLine and p.mode != Masked:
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

proc visibleContentHeight*(p: InputWidget): int =
  ## Height available for text content lines (minus header, footer, and hub bar).
  result = p.bounds.h - 2 # header + footer
  if p.hubVisible and p.hubItems.len > 0:
    dec result

proc scrollToCursor*(p: var InputWidget) =
  # Calculate absolute Y of cursor line
  var cursorLineY = 0
  for tidx, t in p.buffer.txs:
    if tidx < p.buffer.idx:
      cursorLineY += t.len
    elif tidx == p.buffer.idx:
      cursorLineY += t.ln
      break

  let visibleHeight = p.visibleContentHeight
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

    let visibleHeight = self.visibleContentHeight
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

    self.drawHubCanvas(canvas)
    self.drawFooterCanvas(canvas)

method getCursor*(self: InputWidget): (int, int) =
  if not self.isFocused: return (-1, -1)

  var p = self
  p.scrollToCursor()

  var currentY = self.bounds.y + 1
  var absoluteLineY = 0
  let vh = self.visibleContentHeight
  for tidx, t in self.buffer.txs:
    for ln in 0 ..< t.len:
      # Found the active line
      if tidx == self.buffer.idx and ln == t.ln:
         let relativeY = absoluteLineY - self.scrollY
         if relativeY < 0 or relativeY >= vh:
           return (-1, -1) # Out of scroll view

         let startX = self.bounds.x + self.mx.l.int + (if self.noBorders: 1 else: 1) + self.px.l.int
         let cursorX = if self.mode == Masked:
             let runesLeft = t.curLine.len - t.rs.int
             let maskW = self.maskChar.toRunes.width.int
             startX + runesLeft * maskW
           else:
             startX + t.curLineLwidthCached.int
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

const InputMinHeight* = 3
  ## Outer-row count for a single-line input: 1 input row + top/bottom
  ## border. Used as the floor for `desiredHeight` and as the legacy
  ## constant in Pane sizing.

method desiredHeight*(p: InputWidget): int {.base, gcsafe.} =
  ## Preferred outer-row count for this input widget, used by the host
  ## (e.g. `Pane.render`) when laying out the bottom input area.
  ## Contract: must return `>= InputMinHeight`. Subclasses that support
  ## multi-line composition (ZenInputBox) override this to grow with
  ## content; the Pane caps the total to half the pane so a pasted
  ## essay can't push the rest of the UI off-screen.
  InputMinHeight

method handleEvent*(self: InputWidget, ev: TuiEvent): bool =
  # Hub bar click detection (works even when not focused for the hub area)
  if ev.kind == Mouse and ev.down and not ev.motion and self.hubVisible and self.hubClickRanges.len > 0:
    let mx = ev.x - 1
    let my = ev.y - 1
    let hubY = self.bounds.y + self.bounds.h - 2
    if my == hubY:
      for cr in self.hubClickRanges:
        if mx >= cr.x1 and mx <= cr.x2:
          if cr.id.len > 0:
            for item in self.hubItems:
              if item.id == cr.id and item.onClick != nil:
                item.onClick()
                break
          return true

  if not self.isFocused:
    # info("InputWidget: IGNORING event (not focused)")
    return false

  var p = self
  p.lastResponse = Response(kind: None)
  # info("InputWidget: handleEvent kind=" & $ev.kind)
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
    # Detect file/dir drop from paste
    let detected = detectFileDrop(ev.str)
    if detected.kind == FileDrop:
      # Insert the path as text — parent components can intercept FileDrop before it reaches here
      p.renderInsert(detected.path.toRunes)
    else:
      p.renderInsert(ev.str.toRunes)
    return true
  of FileDrop:
    # Direct FileDrop event — insert path as text
    p.renderInsert(ev.path.toRunes)
    return true
  else: discard
  return false

