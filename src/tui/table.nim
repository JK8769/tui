## tui/table — Reusable table component with auto-sizing columns.
##
## Usage:
##   var t = newTableComponent(columns = @["Name", "Status", "Ops"])
##   t.setRows(@[@["btc_trader", "active", "12"], @["lexi", "idle", "0"]])
##   t.render(canvas)

import ./[component, canvas, colors, theme, events]
import std/[strutils, terminal]

type
  TableComponent* = ref object of Component
    columns*: seq[string]
    rows*: seq[seq[string]]
    headerStyle*: set[Style]

proc newTableComponent*(columns: seq[string]): TableComponent =
  result = TableComponent(
    bounds: Rect(x: 0, y: 0, w: 0, h: 0),
    visible: true,
    isFocusable: false,
    children: @[],
    columns: columns,
    rows: @[],
    headerStyle: {styleDim}
  )

proc setRows*(self: TableComponent, rows: seq[seq[string]]) =
  self.rows = rows
  self.markDirty()

proc addRow*(self: TableComponent, row: seq[string]) =
  self.rows.add(row)
  self.markDirty()

proc clearRows*(self: TableComponent) =
  self.rows.setLen(0)
  self.markDirty()

method render*(self: TableComponent, canvas: var Canvas) =
  if not self.visible: return
  let b = self.bounds
  if b.w <= 0 or b.h <= 0: return

  let colCount = self.columns.len
  if colCount == 0: return

  canvas.pushClip(b.x, b.y, b.w, b.h)

  # Calculate column widths from headers and data
  var colWidths = newSeq[int](colCount)
  for c in 0 ..< colCount:
    colWidths[c] = self.columns[c].len
  for row in self.rows:
    for c in 0 ..< min(colCount, row.len):
      if row[c].len > colWidths[c]:
        colWidths[c] = row[c].len

  # Minimum width
  for c in 0 ..< colCount:
    colWidths[c] = max(colWidths[c], 3)

  let headerColor = activeTheme.accent
  let dimColor = activeTheme.base300
  let textColor = activeTheme.baseContent

  # Header row
  var cx = b.x
  for c in 0 ..< colCount:
    let name = self.columns[c]
    let padded = name & spaces(max(0, colWidths[c] - name.len))
    discard canvas.drawString(cx, b.y, padded, headerColor, colorDefault(), self.headerStyle)
    cx += colWidths[c] + 2

  # Separator
  let sepLen = min(cx - b.x - 2, b.w)
  for sx in b.x ..< b.x + sepLen:
    discard canvas.drawString(sx, b.y + 1, "─", dimColor, colorDefault(), {styleDim})

  # Data rows (clipped to available height)
  let maxRows = b.h - 2 # header + separator
  for r in 0 ..< min(self.rows.len, maxRows):
    let row = self.rows[r]
    cx = b.x
    for c in 0 ..< min(colCount, row.len):
      let val = row[c]
      let padded = val & spaces(max(0, colWidths[c] - val.len))
      discard canvas.drawString(cx, b.y + 2 + r, padded, textColor)
      cx += colWidths[c] + 2

  canvas.popClip()

method handleEvent*(self: TableComponent, ev: TuiEvent): bool = false

method resize*(self: TableComponent, w, h: int) =
  self.bounds.w = w
  self.bounds.h = h
