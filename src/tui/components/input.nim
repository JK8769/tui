## <Input> — single- or multi-line text field with cursor + basic editing.
##
## The mode is inferred from rect.h:
##   rect.h == 1  → single-line: horizontal scroll keeps the cursor visible;
##                  Enter and Tab are NOT consumed (host handles submit /
##                  focus traversal).
##   rect.h > 1   → multi-line: content soft-wraps at rect.w (in display
##                  cells), Enter inserts '\n' (consumed), Up/Down navigate
##                  visual rows preserving the visual column (in cells),
##                  vertical scroll keeps the cursor-row visible, Home/End
##                  jump to the current visual row's start/end.
##
##   <Input/>                                     empty, un-focused
##   <Input value="hello"/>                       initial text
##   <Input placeholder="search…"/>               ghost text while empty
##   <Input mask="•"/>                            password
##   <Input maxlen="40"/>                         hard length cap
##   <Input focused=""/>                          host starts it focused
##
## Attrs:
##   value="..."        initial text (defaults to empty)
##   placeholder="..."  shown when buffer is empty and field isn't focused
##   mask="X"           replace every rune with X at render time (first rune wins)
##   maxlen="N"         reject inserts beyond N runes (0 = unlimited)
##   focused=""         starts focused
##   fg/bg/...          style applied to every drawn cell
##
## Host contract:
##   - Host owns focus routing. Toggle `Input.focused` (or send focusEvent())
##     when the user clicks in / tabs to the field.
##   - Feed keyboard via handleEvent(ev). Returns true iff consumed.
##   - Left-button mouse press inside rect repositions the cursor (consumed).
##     Focus is NOT auto-granted — the host decides focus order.
##
## Rune storage: `runes` is the single source of truth (including any '\n').
## Cursor is a rune index so arrow keys step by whole runes (never landing
## mid-glyph). Layout — wrapping, cursor column, click→rune, Up/Down column
## preservation — works in display cells via `widths.cellWidth`, so wide
## runes (CJK) and zero-width combining marks render and navigate correctly.

import std/[strutils, tables, unicode]
import ttml/types, ../runtime, ../widths
import ./box  # for ScrollWheelStep — Input's wheel handler shares Box's wheel granularity

type
  RowEnd = enum
    reNewline, reWrap, reEnd

  VisRow = object
    start, stop: int            # rune indices; stop excludes any trailing '\n'
    cells: int                  # display-cell width of the row
    endsWith: RowEnd

  Input* = ref object of Component
    runes*: seq[Rune]
    cursor*: int                # rune index in [0..runes.len]
    placeholder*: string
    mask*: Rune                 # Rune(0) == no mask
    maxLen*: int                # 0 == unlimited
    style*: Style
    scrollY*: int               # multi-line: first visible visual row
    # Row-layout cache. Reflow is O(n) over runes and runs on every render
    # when recomputed per call; caching amortises the scan so a burst of
    # renders between edits is effectively free. Invalidated by any
    # mutation (edit → `rowsDirty = true`) and by a change in rect.w
    # (detected via `rowsCacheWidth` mismatch).
    rowsCache*: seq[VisRow]
    rowsCacheWidth*: int
    rowsDirty*: bool

proc parseIntAttr(s: string, default = 0): int =
  try: result = parseInt(s.strip)
  except CatchableError: result = default
  if result < 0: result = 0

proc firstRuneOr(s: string, default = Rune(0)): Rune =
  for r in s.runes: return r
  default

proc toRunes(s: string): seq[Rune] =
  for r in s.runes: result.add r

proc newInput*(node: TtmlNode): Component =
  let initial = node.attrs.getOrDefault("value", "")
  var runes = toRunes(initial)
  result = Input(
    runes: runes,
    cursor: runes.len,
    placeholder: node.attrs.getOrDefault("placeholder", ""),
    mask: if node.attrs.hasKey("mask"): firstRuneOr(node.attrs["mask"]) else: Rune(0),
    maxLen: if node.attrs.hasKey("maxlen"): parseIntAttr(node.attrs["maxlen"]) else: 0,
    style: styleFromAttrs(node),
    focused: node.attrs.hasKey("focused"),
    rowsDirty: true,          # force first-time reflow on next ensureRows
  )

proc invalidateRows*(c: Input) =
  ## Mark the row cache stale. Call this if you mutate `runes` directly —
  ## the built-in editing keys and paste invalidate automatically.
  c.rowsDirty = true

proc text*(i: Input): string =
  for r in i.runes: result.add $r

proc textLen*(i: Input): int = i.runes.len

proc displayRune(i: Input, idx: int): Rune =
  if i.mask != Rune(0): i.mask
  else: i.runes[idx]

proc cellsBetween(runes: seq[Rune], start, stop: int): int =
  ## Display cells for runes[start ..< stop]. Stops at '\n' (row-scoped).
  var i = start
  while i < stop:
    if runes[i] == Rune('\n'): break
    result += cellWidth(runes[i])
    inc i

proc runeAtCell(runes: seq[Rune], start, stop, targetCell: int): int =
  ## First rune in [start..stop) whose visual start is at or past `targetCell`.
  ## Zero-width runes "live" on the cell of the preceding base, so they don't
  ## count as a distinct click target — clicks skip past them.
  var cells = 0
  var i = start
  while i < stop:
    if runes[i] == Rune('\n'): break
    let w = cellWidth(runes[i])
    if w > 0 and cells + w > targetCell: return i
    cells += w
    inc i
  i

proc computeRows(runes: seq[Rune], width: int, wrap: bool): seq[VisRow] =
  ## Walk runes into visual rows. Breaks on '\n' (hard) or when adding a
  ## rune would exceed `width` cells (soft). Zero-cell runes (combining
  ## marks) stay with the preceding base — they never trigger a wrap on
  ## their own.
  if runes.len == 0:
    return @[VisRow(start: 0, stop: 0, cells: 0, endsWith: reEnd)]
  var i = 0
  var rowStart = 0
  var rowCells = 0
  while i < runes.len:
    if runes[i] == Rune('\n'):
      result.add VisRow(start: rowStart, stop: i, cells: rowCells, endsWith: reNewline)
      inc i
      rowStart = i
      rowCells = 0
      continue
    let uw = cellWidth(runes[i])
    if wrap and width > 0 and rowCells > 0 and rowCells + uw > width:
      result.add VisRow(start: rowStart, stop: i, cells: rowCells, endsWith: reWrap)
      rowStart = i
      rowCells = 0
    rowCells += uw
    inc i
  result.add VisRow(start: rowStart, stop: runes.len, cells: rowCells, endsWith: reEnd)
  # Exact-fill: if the last row ends at width exactly with no newline, promote
  # to reWrap and append an empty trailing row so the cursor at runes.len has
  # a visible home (col 0 of the new row) instead of falling off the edge.
  if wrap and width > 0:
    let last = result[^1]
    if last.endsWith == reEnd and last.cells == width:
      result[^1] = VisRow(start: last.start, stop: last.stop,
                          cells: last.cells, endsWith: reWrap)
      result.add VisRow(start: last.stop, stop: last.stop,
                        cells: 0, endsWith: reEnd)

proc ensureRows*(c: Input): seq[VisRow] =
  ## Returns the cached visual row layout for the current `runes` at the
  ## current `rect.w`. Rebuilds iff the cache is dirty (`rowsDirty`, set
  ## by every edit) or `rect.w` changed since the last compute. Between
  ## edits and at a stable width, repeated calls are O(1).
  if c.rowsDirty or c.rowsCacheWidth != c.rect.w:
    c.rowsCache = computeRows(c.runes, c.rect.w, wrap = true)
    c.rowsCacheWidth = c.rect.w
    c.rowsDirty = false
  c.rowsCache

proc cursorRowCol(rows: seq[VisRow], runes: seq[Rune], cursor: int): (int, int) =
  ## (row index, cell column within row) for the cursor. Tie-break: cursor
  ## at row.stop on a reWrap row lives at col 0 of the next row — the screen
  ## cell the cursor actually occupies after wrapping.
  for i, row in rows:
    if cursor >= row.start and cursor <= row.stop:
      if cursor == row.stop and i + 1 < rows.len and row.endsWith == reWrap:
        continue
      return (i, cellsBetween(runes, row.start, cursor))
  let last = rows.high
  return (last, cellsBetween(runes, rows[last].start, cursor))

proc rowColToCursor(rows: seq[VisRow], runes: seq[Rune],
                    row, targetCol: int): int =
  ## Inverse — returns the rune index whose visual column is closest to
  ## `targetCol` on row `row`, clamped to the row's cell width.
  let r = rows[clamp(row, 0, rows.high)]
  runeAtCell(runes, r.start, r.stop, min(targetCol, r.cells))

proc clampScrollY(c: Input, rowCount: int) =
  let maxScroll = max(0, rowCount - c.rect.h)
  if c.scrollY < 0: c.scrollY = 0
  elif c.scrollY > maxScroll: c.scrollY = maxScroll

proc singleLineScroll(c: Input): (int, int) =
  ## Returns (scrollCells, scrollRune) — the cell-offset left of the visible
  ## region and the rune index where rendering starts. Snapped to a rune
  ## boundary so a wide glyph at the scroll edge isn't split in half.
  let cursorCells = cellsBetween(c.runes, 0, c.cursor)
  var desired = 0
  if cursorCells >= c.rect.w:
    desired = cursorCells - c.rect.w + 1
  var scrollCells = 0
  var scrollRune = 0
  while scrollRune < c.runes.len and c.runes[scrollRune] != Rune('\n'):
    if scrollCells >= desired: break
    let w = cellWidth(c.runes[scrollRune])
    if w > 0 and scrollCells + w > desired: break
    scrollCells += w
    inc scrollRune
  (scrollCells, scrollRune)

proc renderSingleLine(c: Input, ctx: RuntimeCtx) =
  let (scrollCells, startRune) = c.singleLineScroll()
  let cursorCells = cellsBetween(c.runes, 0, c.cursor)
  let cursorCol = cursorCells - scrollCells
  var col = 0
  var rIdx = startRune
  while col < c.rect.w:
    if rIdx < c.runes.len and c.runes[rIdx] != Rune('\n'):
      let w = cellWidth(c.runes[rIdx])
      let r = c.displayRune(rIdx)
      var st = c.style
      if c.focused and col == cursorCol:
        st.reverse = not st.reverse
      if w == 0:
        # Combining mark: overlay on the previous base (same cell).
        if col > 0:
          ctx.drawRune(c.rect.x + col - 1, c.rect.y, r, st)
        inc rIdx
        continue
      if col + w > c.rect.w:
        # Wide rune won't fit in the remaining space — pad with blank so
        # nothing spills off the right edge.
        ctx.drawRune(c.rect.x + col, c.rect.y, Rune(' '), c.style)
        inc col
        continue
      ctx.drawRune(c.rect.x + col, c.rect.y, r, st)
      col += w
      inc rIdx
    else:
      var st = c.style
      if c.focused and col == cursorCol:
        st.reverse = not st.reverse
      ctx.drawRune(c.rect.x + col, c.rect.y, Rune(' '), st)
      inc col

proc renderMultiLine(c: Input, ctx: RuntimeCtx) =
  let rows = c.ensureRows()
  let (curRow, curCol) = cursorRowCol(rows, c.runes, c.cursor)
  c.clampScrollY(rows.len)
  if curRow < c.scrollY: c.scrollY = curRow
  elif curRow >= c.scrollY + c.rect.h: c.scrollY = curRow - c.rect.h + 1
  for visY in 0 ..< c.rect.h:
    let rowIdx = c.scrollY + visY
    if rowIdx >= rows.len:
      for col in 0 ..< c.rect.w:
        ctx.drawRune(c.rect.x + col, c.rect.y + visY, Rune(' '), c.style)
      continue
    let row = rows[rowIdx]
    let showCursor = c.focused and rowIdx == curRow
    var col = 0
    var rIdx = row.start
    while col < c.rect.w:
      if rIdx < row.stop:
        let w = cellWidth(c.runes[rIdx])
        let r = c.displayRune(rIdx)
        var st = c.style
        if showCursor and col == curCol:
          st.reverse = not st.reverse
        if w == 0:
          if col > 0:
            ctx.drawRune(c.rect.x + col - 1, c.rect.y + visY, r, st)
          inc rIdx
          continue
        if col + w > c.rect.w:
          ctx.drawRune(c.rect.x + col, c.rect.y + visY, Rune(' '), c.style)
          inc col
          continue
        ctx.drawRune(c.rect.x + col, c.rect.y + visY, r, st)
        col += w
        inc rIdx
      else:
        var st = c.style
        if showCursor and col == curCol:
          st.reverse = not st.reverse
        ctx.drawRune(c.rect.x + col, c.rect.y + visY, Rune(' '), st)
        inc col

method render*(c: Input, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  if c.rect.w <= 0 or c.rect.h <= 0: return
  if c.runes.len == 0 and not c.focused and c.placeholder.len > 0:
    if ctx.drawString != nil:
      var phStyle = c.style
      phStyle.italic = true
      ctx.drawString(c.rect.x, c.rect.y, c.placeholder, phStyle)
    return
  if c.rect.h == 1: c.renderSingleLine(ctx)
  else:             c.renderMultiLine(ctx)

method handleEvent*(c: Input, ev: Event): bool {.gcsafe.} =
  # Focus events apply even when unfocused — that's how you become focused.
  if ev.kind == evFocus:
    c.focused = ev.focused
    return false
  # Mouse events work regardless of focus — clicking doesn't auto-focus (host
  # owns focus routing), but it does reposition the cursor; wheel scrolls the
  # viewport in multi-line mode so the user can pan through long composer
  # buffers without having to focus first.
  if ev.kind == evMouse:
    if ev.mouse.action != maPress: return false
    if not c.rect.contains(ev.mouse.x, ev.mouse.y): return false
    case ev.mouse.button
    of mbWheelUp:
      if c.rect.h <= 1: return false
      let rows = c.ensureRows()
      if rows.len <= c.rect.h: return false
      let prev = c.scrollY
      c.scrollY = max(0, c.scrollY - ScrollWheelStep)
      # Drag the cursor into the new viewport — renderMultiLine snaps
      # scrollY back to keep curRow visible, so the wheel scroll would
      # be undone if we left the cursor below the new bottom row.
      let (curRow, curCol) = cursorRowCol(rows, c.runes, c.cursor)
      if curRow >= c.scrollY + c.rect.h:
        let targetRow = c.scrollY + c.rect.h - 1
        c.cursor = rowColToCursor(rows, c.runes, targetRow, curCol)
      return c.scrollY != prev
    of mbWheelDown:
      if c.rect.h <= 1: return false
      let rows = c.ensureRows()
      let maxScroll = max(0, rows.len - c.rect.h)
      if maxScroll == 0: return false
      let prev = c.scrollY
      c.scrollY = min(maxScroll, c.scrollY + ScrollWheelStep)
      let (curRow, curCol) = cursorRowCol(rows, c.runes, c.cursor)
      if curRow < c.scrollY:
        let targetRow = c.scrollY
        c.cursor = rowColToCursor(rows, c.runes, targetRow, curCol)
      return c.scrollY != prev
    of mbLeft:
      let visCol = ev.mouse.x - c.rect.x         # cells from left edge
      let visRow = ev.mouse.y - c.rect.y
      if c.rect.h <= 1:
        let (_, startRune) = c.singleLineScroll()
        var stop = startRune
        while stop < c.runes.len and c.runes[stop] != Rune('\n'): inc stop
        c.cursor = runeAtCell(c.runes, startRune, stop, visCol)
      else:
        let rows = c.ensureRows()
        let rowIdx = min(max(0, c.scrollY + visRow), rows.high)
        let row = rows[rowIdx]
        c.cursor = runeAtCell(c.runes, row.start, row.stop,
                              min(visCol, row.cells))
      return true
    else: return false
  if not c.focused: return false
  let multiline = c.rect.h > 1
  case ev.kind
  of evKey:
    case ev.key.code
    of kcChar:
      if c.maxLen > 0 and c.runes.len >= c.maxLen: return true
      c.runes.insert(ev.key.rune, c.cursor)
      inc c.cursor
      c.rowsDirty = true
      return true
    of kcBackspace:
      if c.cursor > 0:
        c.runes.delete(c.cursor - 1)
        dec c.cursor
        c.rowsDirty = true
      return true
    of kcDelete:
      if c.cursor < c.runes.len:
        c.runes.delete(c.cursor)
        c.rowsDirty = true
      return true
    of kcLeft:
      if c.cursor > 0: dec c.cursor
      return true
    of kcRight:
      if c.cursor < c.runes.len: inc c.cursor
      return true
    of kcUp:
      if not multiline: return false
      let rows = c.ensureRows()
      let (row, col) = cursorRowCol(rows, c.runes, c.cursor)
      if row > 0: c.cursor = rowColToCursor(rows, c.runes, row - 1, col)
      return true
    of kcDown:
      if not multiline: return false
      let rows = c.ensureRows()
      let (row, col) = cursorRowCol(rows, c.runes, c.cursor)
      if row < rows.high: c.cursor = rowColToCursor(rows, c.runes, row + 1, col)
      return true
    of kcHome:
      if not multiline:
        c.cursor = 0
      else:
        let rows = c.ensureRows()
        let (row, _) = cursorRowCol(rows, c.runes, c.cursor)
        c.cursor = rows[row].start
      return true
    of kcEnd:
      if not multiline:
        c.cursor = c.runes.len
      else:
        let rows = c.ensureRows()
        let (row, _) = cursorRowCol(rows, c.runes, c.cursor)
        c.cursor = rows[row].stop
      return true
    of kcEnter:
      if not multiline: return false
      if c.maxLen > 0 and c.runes.len >= c.maxLen: return true
      c.runes.insert(Rune('\n'), c.cursor)
      inc c.cursor
      c.rowsDirty = true
      return true
    of kcTab, kcBackTab, kcEscape:
      return false
    else:
      return false
  of evPaste:
    let additions = toRunes(ev.paste.text)
    for r in additions:
      if c.maxLen > 0 and c.runes.len >= c.maxLen: break
      c.runes.insert(r, c.cursor)
      inc c.cursor
    if additions.len > 0: c.rowsDirty = true
    return true
  else:
    return false

proc registerInputComponents*(r: Registry) =
  r.registerTag("Input", newInput)
