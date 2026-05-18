## <Box> — the generic container.
##
## Optional border chrome + flex-row/flex-col layout of children. Covers what
## HTML sprawls across div/section/header/row/col/pane/group.
##
## Attrs:
##   border=""           draw a border around the box
##   rounded=""          use rounded corners (╭╮╰╯) instead of sharp (┌┐└┘)
##   title="..."         title embedded in the top border
##   class="flex-row"    lay children out horizontally (default: vertical)
##   class="flex-col"    explicit vertical (same as default)
##   fg/bg/bold/...      standard style attrs (apply to border + title)
##
## Child sizing (main-axis only: `h=` in flex-col, `w=` in flex-row):
##   <Child h="3"/>        fixed size — gets exactly 3 rows
##   <Child h="content"/>  content-sized — queries child.naturalHeight(w) and
##                          treats the result as a fixed reservation. Allows
##                          mixing content-sized children with flex remainder
##                          ones in the same box.
##   <Child/>              flexible — shares the remainder evenly with other
##                         unsized children
##   (over-budget)         explicit hints are honored as given; flex children
##                         get 0 if the remainder goes to zero. Overflow may
##                         push the last child past the box's bottom edge.
## The last flex child absorbs any div-remainder so the inner rect is fully
## filled. Cross-axis size always matches the inner rect.

import std/[tables, unicode, strutils]
import ttml/types, ../runtime

type
  BoxLayout* = enum
    blColumn, blRow

  ScrollAxis* = enum
    saNone        ## No scrolling — overflow possible, the old behavior
    saY           ## Vertical scroll (most common; pairs with flex-col)
    saX           ## Horizontal scroll (pairs with flex-row)
    saAuto        ## Resolve at layout time to match layout direction

  Box* = ref object of Component
    layout*: BoxLayout
    border*: bool
    rounded*: bool
    title*: string
    style*: Style
    scrollAxis*: ScrollAxis  ## Declared by `scroll=` attribute
    scrollY*: int            ## Current vertical scroll position (cells)
    scrollX*: int            ## Current horizontal scroll position (cells)
    tailAuto*: bool          ## `tail="auto"` — pin viewport to bottom when
                             ## content grows, UNLESS the user has scrolled
                             ## away from the bottom. Cleared by wheel-up,
                             ## restored by reaching the bottom again.

proc parseScrollAxis(s: string): ScrollAxis =
  case s.toLowerAscii
  of "y", "auto-y", "vertical": saY
  of "x", "auto-x", "horizontal": saX
  of "auto": saAuto
  of "none", "": saNone
  else: saNone

proc effectiveScrollAxis*(b: Box): ScrollAxis =
  ## `saAuto` resolves to saY (flex-col) or saX (flex-row).
  if b.scrollAxis == saAuto:
    if b.layout == blColumn: saY else: saX
  else:
    b.scrollAxis

proc newBox*(node: TtmlNode): Component =
  var layout = blColumn
  if node.hasClass("flex-row"): layout = blRow
  elif node.hasClass("flex-col"): layout = blColumn
  let scrollAttr = node.attrs.getOrDefault("scroll", "")
  var scrollY = 0
  if node.attrs.hasKey("scrollTop"):
    try: scrollY = max(0, parseInt(node.attrs["scrollTop"].strip))
    except CatchableError: discard
  var scrollX = 0
  if node.attrs.hasKey("scrollLeft"):
    try: scrollX = max(0, parseInt(node.attrs["scrollLeft"].strip))
    except CatchableError: discard
  let tailAttr = node.attrs.getOrDefault("tail", "").toLowerAscii
  result = Box(
    layout: layout,
    border: node.attrs.hasKey("border"),
    rounded: node.attrs.hasKey("rounded"),
    title: node.attrs.getOrDefault("title", ""),
    style: styleFromAttrs(node),
    scrollAxis: parseScrollAxis(scrollAttr),
    scrollY: scrollY,
    scrollX: scrollX,
    tailAuto: tailAttr == "auto"
  )

proc innerRect*(b: Box): Rect =
  if b.border:
    rect(b.rect.x + 1, b.rect.y + 1,
         max(0, b.rect.w - 2), max(0, b.rect.h - 2))
  else:
    b.rect

const SizeFlex* = -1
  ## Sentinel for "no explicit hint; share the remainder evenly."
const SizeContent* = -2
  ## Sentinel for `h="content"` / `w="content"` — measure the child via
  ## naturalHeight/naturalWidth at the cross-axis size and reserve that.

proc sizeHint(child: Component, key: string): int =
  ## Read an explicit size hint (`h=` or `w=`) off a child's TTML node.
  ## Returns:
  ##   SizeFlex (-1)     unset/malformed — flexible
  ##   SizeContent (-2)  `content` literal — natural-size during layout
  ##   >= 0              explicit fixed cells
  if child.node == nil: return SizeFlex
  if not child.node.attrs.hasKey(key): return SizeFlex
  let raw = child.node.attrs[key].strip
  if raw.cmpIgnoreCase("content") == 0: return SizeContent
  try:
    max(0, parseInt(raw))
  except CatchableError:
    SizeFlex

proc distributeChildren(total: int, children: seq[Component],
                         axisAttr: string, crossSize: int): seq[int] =
  ## Compute main-axis size for each child.
  ##   1. Explicit hints (>=0) are reserved as-is.
  ##   2. Content-sized children are measured (naturalHeight/naturalWidth at
  ##      crossSize) and treated as fixed reservations.
  ##   3. Whatever remains is divided evenly across flex children.
  ## Last flex child absorbs the div-remainder so allocations sum exactly.
  result = newSeq[int](children.len)
  var reserved = 0
  var flexIdx: seq[int]
  for i, child in children:
    let hint = sizeHint(child, axisAttr)
    if hint >= 0:
      result[i] = hint
      reserved += hint
    elif hint == SizeContent:
      # Measure the child intrinsically. Cross-axis is the box's cross size
      # (the dim the child *won't* control); the child computes how much of
      # the main axis it needs at that cross size.
      let natural =
        if axisAttr == "h": child.naturalHeight(crossSize)
        else: child.naturalWidth(crossSize)
      result[i] = max(0, natural)
      reserved += result[i]
    else:
      flexIdx.add i
  let flexPool = max(0, total - reserved)
  if flexIdx.len == 0: return
  let each = flexPool div flexIdx.len
  var given = 0
  for j, i in flexIdx:
    let h = if j == flexIdx.len - 1: flexPool - given
            else: each
    result[i] = h
    given += h

proc scrollableSizes(children: seq[Component], axisAttr: string,
                      crossSize: int): seq[int] =
  ## Layout for scrollable boxes: there's no flex pool, since scroll allows
  ## content to exceed the viewport. Explicit hints honored, flex children
  ## fall back to their natural size, content-sized children measured.
  result = newSeq[int](children.len)
  for i, child in children:
    let hint = sizeHint(child, axisAttr)
    if hint >= 0:
      result[i] = hint
    elif hint == SizeContent:
      let natural =
        if axisAttr == "h": child.naturalHeight(crossSize)
        else: child.naturalWidth(crossSize)
      result[i] = max(0, natural)
    else:
      # Flex child in a scrollable box → treat as natural-sized
      let natural =
        if axisAttr == "h": child.naturalHeight(crossSize)
        else: child.naturalWidth(crossSize)
      result[i] = max(0, natural)

proc contentHeight*(b: Box): int =
  ## Total stacked height of children — the dimension we can scroll over.
  ## Only meaningful when scroll is on the Y axis.
  let inner = b.innerRect()
  if b.children.len == 0: return 0
  case b.layout
  of blColumn:
    let sizes = scrollableSizes(b.children, "h", inner.w)
    var total = 0
    for s in sizes: total += s
    total
  of blRow:
    # In flex-row with scroll=y, content height is the max child height.
    var maxH = 0
    for child in b.children:
      let h = child.naturalHeight(inner.w)
      if h > maxH: maxH = h
    maxH

proc contentWidth*(b: Box): int =
  let inner = b.innerRect()
  if b.children.len == 0: return 0
  case b.layout
  of blRow:
    let sizes = scrollableSizes(b.children, "w", inner.h)
    var total = 0
    for s in sizes: total += s
    total
  of blColumn:
    var maxW = 0
    for child in b.children:
      let w = child.naturalWidth(inner.h)
      if w > maxW: maxW = w
    maxW

proc maxScrollY*(b: Box): int =
  ## How far down the user can scroll before the bottom touches the viewport.
  let inner = b.innerRect()
  max(0, contentHeight(b) - inner.h)

proc maxScrollX*(b: Box): int =
  let inner = b.innerRect()
  max(0, contentWidth(b) - inner.w)

proc clampScroll(b: Box) =
  b.scrollY = clamp(b.scrollY, 0, maxScrollY(b))
  b.scrollX = clamp(b.scrollX, 0, maxScrollX(b))

proc applyTailAuto(b: Box) =
  ## G3: when `tail="auto"`, pin the viewport to the bottom on every layout
  ## pass UNLESS the user has explicitly scrolled away. We track "user has
  ## scrolled away" by clearing tailAuto on any wheel-up event, and we
  ## reinstate it on wheel-down to the bottom. This proc just snaps to
  ## bottom when tailAuto is on.
  if not b.tailAuto: return
  case b.effectiveScrollAxis
  of saY: b.scrollY = maxScrollY(b)
  of saX: b.scrollX = maxScrollX(b)
  else: discard

proc layoutChildren(b: Box) =
  if b.children.len == 0: return
  let inner = b.innerRect()
  let axis = b.effectiveScrollAxis
  case b.layout
  of blColumn:
    if inner.h <= 0: return
    if axis == saY:
      # Scrollable column: lay out by natural sizes, shift by scrollY.
      # Box's clip semantics still apply — overflow past the viewport
      # renders to cells outside the parent rect, which the host's grid
      # rejects (no in-tree clip primitive).
      let sizes = scrollableSizes(b.children, "h", inner.w)
      applyTailAuto(b)
      clampScroll(b)
      var y = inner.y - b.scrollY
      for i, child in b.children:
        child.rect = rect(inner.x, y, inner.w, sizes[i])
        y += sizes[i]
    else:
      let sizes = distributeChildren(inner.h, b.children, "h", inner.w)
      var y = inner.y
      for i, child in b.children:
        child.rect = rect(inner.x, y, inner.w, sizes[i])
        y += sizes[i]
  of blRow:
    if inner.w <= 0: return
    if axis == saX:
      let sizes = scrollableSizes(b.children, "w", inner.h)
      applyTailAuto(b)
      clampScroll(b)
      var x = inner.x - b.scrollX
      for i, child in b.children:
        child.rect = rect(x, inner.y, sizes[i], inner.h)
        x += sizes[i]
    else:
      let sizes = distributeChildren(inner.w, b.children, "w", inner.h)
      var x = inner.x
      for i, child in b.children:
        child.rect = rect(x, inner.y, sizes[i], inner.h)
        x += sizes[i]

method naturalHeight*(c: Box, w: int): int {.gcsafe.} =
  ## Box's intrinsic height at width `w`:
  ##   flex-col: sum of children's contributions (explicit `h="N"` honored;
  ##             flex/`h="content"` measured) plus 2 if bordered
  ##   flex-row: max child natural height plus 2 if bordered
  ## A leaf box (no children) returns 1 (or 3 with border) so it still
  ## claims a row when content-sized.
  let borderPad = if c.border: 2 else: 0
  let innerW = max(0, w - borderPad)
  if c.children.len == 0:
    return max(1, 1 + borderPad)
  case c.layout
  of blColumn:
    var total = 0
    for child in c.children:
      let hint = sizeHint(child, "h")
      let h =
        if hint >= 0: hint
        elif hint == SizeContent: child.naturalHeight(innerW)
        else: child.naturalHeight(innerW)   ## flex child → fall back to its own natural
      total += max(0, h)
    return max(1, total + borderPad)
  of blRow:
    var maxH = 1
    for child in c.children:
      # In flex-row, a child's natural HEIGHT doesn't depend on its main-axis
      # share — give it the full cross-axis height the box would have.
      let h = child.naturalHeight(innerW)
      if h > maxH: maxH = h
    return maxH + borderPad

method naturalWidth*(c: Box, h: int): int {.gcsafe.} =
  let borderPad = if c.border: 2 else: 0
  let innerH = max(0, h - borderPad)
  if c.children.len == 0:
    return max(1, 1 + borderPad)
  case c.layout
  of blRow:
    var total = 0
    for child in c.children:
      let hint = sizeHint(child, "w")
      let w =
        if hint >= 0: hint
        elif hint == SizeContent: child.naturalWidth(innerH)
        else: child.naturalWidth(innerH)
      total += max(0, w)
    return max(1, total + borderPad)
  of blColumn:
    var maxW = 1
    for child in c.children:
      let w = child.naturalWidth(innerH)
      if w > maxW: maxW = w
    return maxW + borderPad

proc drawBorder(b: Box, ctx: RuntimeCtx) =
  if ctx.drawRune == nil: return
  if b.rect.w < 2 or b.rect.h < 2: return
  let (tl, tr, bl, br) =
    if b.rounded: (Rune(0x256D), Rune(0x256E), Rune(0x2570), Rune(0x256F))
    else:         (Rune(0x250C), Rune(0x2510), Rune(0x2514), Rune(0x2518))
  let h = Rune(0x2500)
  let v = Rune(0x2502)
  let x0 = b.rect.x
  let y0 = b.rect.y
  let x1 = b.rect.x + b.rect.w - 1
  let y1 = b.rect.y + b.rect.h - 1
  ctx.drawRune(x0, y0, tl, b.style)
  ctx.drawRune(x1, y0, tr, b.style)
  ctx.drawRune(x0, y1, bl, b.style)
  ctx.drawRune(x1, y1, br, b.style)
  for i in 1 ..< b.rect.w - 1:
    ctx.drawRune(x0 + i, y0, h, b.style)
    ctx.drawRune(x0 + i, y1, h, b.style)
  for i in 1 ..< b.rect.h - 1:
    ctx.drawRune(x0, y0 + i, v, b.style)
    ctx.drawRune(x1, y0 + i, v, b.style)
  if b.title.len > 0 and ctx.drawString != nil:
    let label = " " & b.title & " "
    if label.len <= b.rect.w - 4:
      ctx.drawString(x0 + 2, y0, label, b.style)

method render*(c: Box, ctx: RuntimeCtx) {.gcsafe.} =
  if c.border: drawBorder(c, ctx)
  layoutChildren(c)
  for child in c.children:
    render(child, ctx)

const ScrollWheelStep* = 3
  ## Rows scrolled per wheel-up/down event. Matches what zen/ui/chat_view
  ## was using before this gap was closed.

method handleEvent*(c: Box, ev: Event): bool {.gcsafe.} =
  ## Scrollable Box consumes mouse wheel events to adjust its scroll
  ## position. Non-scrollable Box (current default) returns false so
  ## the host keeps routing the event.
  ##
  ## Coordinate check: only consume the event if the mouse pointer is
  ## actually inside this Box's rect. Without that, every scrollable
  ## Box on the screen would steal every wheel event.
  if ev.kind != evMouse: return false
  let axis = c.effectiveScrollAxis
  if axis == saNone: return false
  let mx = ev.mouse.x
  let my = ev.mouse.y
  if not c.rect.contains(mx, my): return false
  case ev.mouse.button
  of mbWheelUp:
    # Scrolling up always breaks tail-auto: the user explicitly wants to
    # see older content. Re-engages when they scroll back to the bottom.
    c.tailAuto = false
    if axis == saY:
      let prev = c.scrollY
      c.scrollY = max(0, c.scrollY - ScrollWheelStep)
      return c.scrollY != prev
    elif axis == saX:
      let prev = c.scrollX
      c.scrollX = max(0, c.scrollX - ScrollWheelStep)
      return c.scrollX != prev
  of mbWheelDown:
    if axis == saY:
      let prev = c.scrollY
      let newY = min(maxScrollY(c), c.scrollY + ScrollWheelStep)
      c.scrollY = newY
      # Re-engage tail-auto when the user scrolls back to the bottom.
      if newY >= maxScrollY(c): c.tailAuto = true
      return c.scrollY != prev
    elif axis == saX:
      let prev = c.scrollX
      let newX = min(maxScrollX(c), c.scrollX + ScrollWheelStep)
      c.scrollX = newX
      if newX >= maxScrollX(c): c.tailAuto = true
      return c.scrollX != prev
  else: discard
  false

proc registerBoxComponents*(r: Registry) =
  r.registerTag("Box", newBox)
