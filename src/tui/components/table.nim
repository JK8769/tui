## <Table> — tabular data with named columns.
##
##   <Table cols="method,path,count"/>
##
## Attrs:
##   cols="a,b,c"   column headers, comma-separated
##   focused=""     starts focused (enables row selection with arrow keys)
##   selected="N"   initial selected row
##   fg/bg/...      default style for every cell
##
## Runtime:
##   t.setColumns(@["a","b","c"])
##   t.setRows(@[@["GET","/api","12"]])
##   t.appendRow(@["POST","/x","3"])
##   t.clear()
##
## Host contract: Table consumes Up/Down/Home/End/PageUp/PageDown when focused.
## Enter / Space / click are NOT consumed — host reads `table.selected` and
## routes activation itself.

import std/[strutils, unicode, tables]
import ttml/types, ../runtime

type
  Table* = ref object of Component
    columns*: seq[string]
    rows*: seq[seq[string]]
    selected*: int
    style*: Style
    headerStyle*: Style    ## overrides applied on top of `style` for header row

proc parseCols(s: string): seq[string] =
  for part in s.split(","):
    let t = part.strip()
    if t.len > 0: result.add t

proc newTable*(node: TtmlNode): Component =
  var cols: seq[string]
  if node.attrs.hasKey("cols"):
    cols = parseCols(node.attrs["cols"])
  var sel = 0
  if node.attrs.hasKey("selected"):
    try: sel = max(0, parseInt(node.attrs["selected"].strip))
    except CatchableError: sel = 0
  result = Table(
    columns: cols,
    rows: @[],
    selected: sel,
    style: styleFromAttrs(node),
    focused: node.attrs.hasKey("focused")
  )

proc setColumns*(t: Table, cols: seq[string]) = t.columns = cols
proc setRows*(t: Table, rows: seq[seq[string]]) = t.rows = rows
proc appendRow*(t: Table, row: seq[string]) = t.rows.add row
proc clear*(t: Table) = t.rows = @[]
proc rowCount*(t: Table): int = t.rows.len
proc colCount*(t: Table): int = t.columns.len

proc clampSelected(t: Table) =
  if t.rows.len == 0:
    t.selected = 0
  else:
    t.selected = clamp(t.selected, 0, t.rows.len - 1)

proc runeLen(s: string): int =
  for _ in s.runes: inc result

proc drawTruncated(ctx: RuntimeCtx, x, y, width: int, text: string, style: Style) =
  if width <= 0 or ctx.drawString == nil: return
  var shown = text
  if shown.runeLen > width:
    var acc = ""
    var n = 0
    for r in shown.runes:
      if n >= width: break
      acc.add $r
      inc n
    shown = acc
  ctx.drawString(x, y, shown, style)

method render*(c: Table, ctx: RuntimeCtx) {.gcsafe.} =
  if ctx.drawRune == nil: return
  c.clampSelected()
  let dataCols = if c.rows.len > 0: c.rows[0].len else: 0
  let ncols = max(c.columns.len, dataCols)
  if ncols == 0: return

  # Compute content-driven widths.
  var widths = newSeq[int](ncols)
  for i, col in c.columns:
    if i < ncols: widths[i] = max(widths[i], col.runeLen)
  for row in c.rows:
    for i in 0 ..< min(row.len, ncols):
      widths[i] = max(widths[i], row[i].runeLen)

  # Distribute into rect.w with 1-cell gap between columns.
  const gap = 1
  var total = 0
  for w in widths: total += w
  total += gap * max(0, ncols - 1)
  if total > c.rect.w:
    var overflow = total - c.rect.w
    var i = ncols - 1
    while overflow > 0 and i >= 0:
      let reduce = min(widths[i], overflow)
      widths[i] -= reduce
      overflow -= reduce
      dec i

  # Header style: start from `headerStyle`, fall back to `style`, force bold.
  var hstyle = c.headerStyle
  if hstyle.fg == DefaultColor: hstyle.fg = c.style.fg
  if hstyle.bg == DefaultColor: hstyle.bg = c.style.bg
  hstyle.bold = true

  var y = c.rect.y
  let bottom = c.rect.y + c.rect.h

  # Header row + rule.
  if c.columns.len > 0:
    if y >= bottom: return
    var cx = c.rect.x
    for i in 0 ..< ncols:
      let title = if i < c.columns.len: c.columns[i] else: ""
      drawTruncated(ctx, cx, y, widths[i], title, hstyle)
      cx += widths[i] + gap
    inc y
    if y < bottom:
      for sx in 0 ..< c.rect.w:
        ctx.drawRune(c.rect.x + sx, y, Rune(0x2500), c.style)
      inc y

  # Data rows.
  for idx in 0 ..< c.rows.len:
    if y >= bottom: break
    let row = c.rows[idx]
    let isSelected = idx == c.selected and c.focused
    var rowStyle = c.style
    if isSelected: rowStyle.reverse = not rowStyle.reverse
    for col in 0 ..< c.rect.w:
      ctx.drawRune(c.rect.x + col, y, Rune(' '), rowStyle)
    var cx = c.rect.x
    for i in 0 ..< ncols:
      let cell = if i < row.len: row[i] else: ""
      drawTruncated(ctx, cx, y, widths[i], cell, rowStyle)
      cx += widths[i] + gap
    inc y

method handleEvent*(c: Table, ev: Event): bool {.gcsafe.} =
  if ev.kind == evFocus:
    c.focused = ev.focused
    return false
  if not c.focused or c.rows.len == 0: return false
  if ev.kind != evKey: return false
  case ev.key.code
  of kcUp:
    if c.selected > 0: dec c.selected
    return true
  of kcDown:
    if c.selected < c.rows.len - 1: inc c.selected
    return true
  of kcHome:
    c.selected = 0
    return true
  of kcEnd:
    c.selected = c.rows.len - 1
    return true
  of kcPageUp:
    let step = max(1, c.rect.h - 2)
    c.selected = max(0, c.selected - step)
    return true
  of kcPageDown:
    let step = max(1, c.rect.h - 2)
    c.selected = min(c.rows.len - 1, c.selected + step)
    return true
  else:
    return false

proc registerTableComponents*(r: Registry) =
  r.registerTag("Table", newTable)
