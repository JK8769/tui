## <InputBox> — bordered input with prompt tag, right-anchored icons,
## and optional named-slot child elements painted in the chrome.
##
## Composite primitive: draws its own border/prompt/icons chrome and hosts
## an auto-constructed <Input> for the editing surface. Editing state
## (runes, cursor, focus, placeholder, mask, maxLen) lives on the inner
## Input; chrome attrs live on the InputBox. Both share the same TtmlNode
## attrs so standard editing attrs on <InputBox/> forward through.
##
##   <InputBox border="" prompt="# 0" icons=" ↩ " placeholder="Search…"/>
##
## Attrs (chrome):
##   border=""            draw a box around the input
##   rounded=""           rounded corners ╭╮╰╯ (sharp ┌┐└┘ otherwise)
##   prompt="..."         label embedded left in the top border
##   icons="..."          label embedded right in the top border
##   fg/bg/bold/...       style applied to border + prompt + icons
##
## Attrs (forwarded to inner <Input>):
##   value="..."          initial text
##   placeholder="..."    ghost text while empty + un-focused
##   mask="X"             password masking (first rune wins)
##   maxlen="N"           hard rune-count cap
##   focused=""           start focused
##
## Named slots (G7):
##   Children with a `slot="..."` attribute are painted in the chrome
##   instead of inside the input area. Supported slot names:
##
##     slot="top-left"      paint in the top border, left-anchored,
##                          after the corner. Multiple children paint
##                          left-to-right with a 1-cell gap between.
##     slot="top-right"     top border, right-anchored, before the
##                          corner. Multiple children right-to-left.
##     slot="bottom-left"   bottom border, left-anchored
##     slot="bottom-right"  bottom border, right-anchored
##
##   Children without a slot attribute (or `slot="content"`) are
##   ignored — the inner Input is always auto-constructed from the
##   InputBox's value/placeholder/mask/maxlen attrs. (To inject custom
##   content into the inner area, swap into the InputBox's child
##   subtree via the standard update protocol once mounted.)
##
##   When `slot="top-left"` children exist they REPLACE the `prompt`
##   attribute's painted label; same for `slot="top-right"` vs `icons`.
##   This keeps existing TTML emitting `prompt="..."` / `icons="..."`
##   working unchanged, but lets producers move to richer chrome
##   (multiple icons, clickable buttons, mixed Text+Icon+Spinner) when
##   they need it.
##
##   Example — Zen's hub-bar pattern:
##
##     <InputBox border="" prompt="# 0">
##       <Text slot="top-right" clickable="" content="↩"/>
##       <Icon slot="top-right" name="gear"/>
##       <Text slot="bottom-left" content=" deepseek-chat ⏷"/>
##     </InputBox>
##
## Layout:
##   Row 0:        top border with prompt left (offset 2) + icons right
##                 (offset 2 from right edge), OR slot children if any
##   Rows 1..h-2:  left/right verticals; inner Input fills the interior
##                 with 2-cell horizontal padding. When outer h == 3 the
##                 inner Input is a single row (classic input bar). When
##                 outer h > 3 the inner Input is multi-line and
##                 soft-wraps / scrolls vertically.
##   Row h-1:      bottom border (with bottom slot children if any)

import std/[tables, unicode]
import ttml/types, ../runtime
import ./input

type
  InputBox* = ref object of Component
    border*: bool
    rounded*: bool
    prompt*: string
    icons*: string
    style*: Style
    input*: Input

proc slotOf*(c: Component): string =
  ## Returns the `slot="..."` attribute of a child, or "" if absent.
  if c == nil or c.node == nil: return ""
  c.node.attrs.getOrDefault("slot", "")

proc hasBottomInnerSlot(b: InputBox): bool =
  ## True iff any child uses the `bottom-inner-*` slot, in which case
  ## the inner Input must shrink by 1 row to make room for the inner
  ## chrome bar (drawn just above the bottom border).
  for ch in b.children:
    case slotOf(ch)
    of "bottom-inner-left", "bottom-inner-right": return true
    else: discard
  false

proc innerRect*(b: InputBox): Rect =
  ## Rect assigned to the inner <Input>. Full interior between the borders
  ## with 2-cell horizontal padding. The inner Input infers single- vs
  ## multi-line from its own rect.h, so taller InputBoxes automatically
  ## host multi-line editing.
  ##
  ## When any `slot="bottom-inner-left|right"` child is present, the
  ## bottom inner row is reserved for that chrome bar — the Input
  ## shrinks by one row.
  if not b.border:
    let trim = if b.hasBottomInnerSlot: 1 else: 0
    return rect(b.rect.x, b.rect.y, b.rect.w, max(0, b.rect.h - trim))
  let trim = if b.hasBottomInnerSlot: 1 else: 0
  rect(b.rect.x + 2, b.rect.y + 1,
       max(0, b.rect.w - 4), max(0, b.rect.h - 2 - trim))

proc newInputBox*(node: TtmlNode): Component =
  let inputComp = Input(input.newInput(node))
  inputComp.node = node
  result = InputBox(
    border: node.attrs.hasKey("border"),
    rounded: node.attrs.hasKey("rounded"),
    prompt: node.attrs.getOrDefault("prompt", ""),
    icons:  node.attrs.getOrDefault("icons", ""),
    style:  styleFromAttrs(node),
    input:  inputComp,
    focused: node.attrs.hasKey("focused")
  )

proc text*(b: InputBox): string =
  if b.input == nil: "" else: b.input.text

proc runes*(b: InputBox): seq[Rune] =
  if b.input == nil: @[] else: b.input.runes

proc cursor*(b: InputBox): int =
  if b.input == nil: 0 else: b.input.cursor

proc textLen*(b: InputBox): int =
  if b.input == nil: 0 else: b.input.textLen

proc runeWidth(s: string): int =
  for _ in s.runes: inc result

proc drawBorder(b: InputBox, ctx: RuntimeCtx) =
  if ctx.drawRune == nil: return
  if b.rect.w < 2 or b.rect.h < 2: return
  let (tl, tr, bl, br) =
    if b.rounded: (Rune(0x256D), Rune(0x256E), Rune(0x2570), Rune(0x256F))
    else:         (Rune(0x250C), Rune(0x2510), Rune(0x2514), Rune(0x2518))
  let hRune = Rune(0x2500)
  let vRune = Rune(0x2502)
  let x0 = b.rect.x
  let y0 = b.rect.y
  let x1 = b.rect.x + b.rect.w - 1
  let y1 = b.rect.y + b.rect.h - 1
  ctx.drawRune(x0, y0, tl, b.style)
  ctx.drawRune(x1, y0, tr, b.style)
  ctx.drawRune(x0, y1, bl, b.style)
  ctx.drawRune(x1, y1, br, b.style)
  for i in 1 ..< b.rect.w - 1:
    ctx.drawRune(x0 + i, y0, hRune, b.style)
    ctx.drawRune(x0 + i, y1, hRune, b.style)
  for i in 1 ..< b.rect.h - 1:
    ctx.drawRune(x0, y0 + i, vRune, b.style)
    ctx.drawRune(x1, y0 + i, vRune, b.style)
  if ctx.drawString == nil: return
  # Prompt — left, offset 2 from left edge, spaces around for breathing room.
  if b.prompt.len > 0:
    let label = " " & b.prompt & " "
    if runeWidth(label) <= b.rect.w - 4:
      ctx.drawString(x0 + 2, y0, label, b.style)
  # Icons — right, offset 2 from right edge.
  if b.icons.len > 0:
    let label = " " & b.icons & " "
    let w = runeWidth(label)
    if w <= b.rect.w - 4:
      ctx.drawString(x1 - 1 - w, y0, label, b.style)

proc layoutSlots(c: InputBox): tuple[topL, topR, botL, botR,
                                       botInL, botInR: seq[Component]] =
  ## Partition c.children into slot buckets. Non-slotted children (and
  ## `slot="content"`) are ignored — the inner Input is auto-constructed.
  ##
  ## Slot positions:
  ##   top-left / top-right          → row 0 (top border)
  ##   bottom-left / bottom-right    → row h-1 (bottom border, overpaints `─`)
  ##   bottom-inner-left / bottom-inner-right → row h-2 (last inner row,
  ##                                  clean border; Input shrinks by 1)
  for ch in c.children:
    case slotOf(ch)
    of "top-left":          result.topL.add ch
    of "top-right":         result.topR.add ch
    of "bottom-left":       result.botL.add ch
    of "bottom-right":      result.botR.add ch
    of "bottom-inner-left": result.botInL.add ch
    of "bottom-inner-right":result.botInR.add ch
    else: discard

proc renderSlotRow(c: InputBox, ctx: RuntimeCtx,
                    left, right: seq[Component], y: int) =
  if c.rect.w < 4: return
  let x0 = c.rect.x
  let x1 = c.rect.x + c.rect.w - 1
  # Left-anchored: paint left-to-right starting just past the corner.
  var lx = x0 + 2
  for ch in left:
    let nw = max(1, ch.naturalWidth(1))
    ch.rect = rect(lx, y, nw, 1)
    render(ch, ctx)
    lx += nw + 1                    # 1-cell gap between siblings
    if lx >= x1 - 1: break          # ran out of room before the right corner
  # Right-anchored: lay out from the right edge leftward.
  var rx = x1 - 1
  for ch in right:
    let nw = max(1, ch.naturalWidth(1))
    let xStart = rx - nw + 1
    if xStart <= lx: break          # would collide with left slot
    ch.rect = rect(xStart, y, nw, 1)
    render(ch, ctx)
    rx = xStart - 2                 # 1-cell gap before next sibling
    if rx <= lx: break

method render*(c: InputBox, ctx: RuntimeCtx) {.gcsafe.} =
  if c.border: drawBorder(c, ctx)
  let slots = c.layoutSlots()
  # Slot rendering ALSO repaints over the legacy prompt/icons label cells
  # in row 0 (so producers can mix both — slot children win because they
  # render after drawBorder). For bottom slots we add a row.
  if c.border:
    let y0 = c.rect.y
    let y1 = c.rect.y + c.rect.h - 1
    # Top row: if there are slot children, they replace the legacy
    # prompt/icons label (which was already drawn by drawBorder — slot
    # render overpaints those cells).
    if slots.topL.len > 0 or slots.topR.len > 0:
      renderSlotRow(c, ctx, slots.topL, slots.topR, y0)
    if slots.botL.len > 0 or slots.botR.len > 0:
      renderSlotRow(c, ctx, slots.botL, slots.botR, y1)
    # Inner chrome row (just above the bottom border). The Input
    # already shrank by 1 row via innerRect to make space.
    if slots.botInL.len > 0 or slots.botInR.len > 0:
      renderSlotRow(c, ctx, slots.botInL, slots.botInR, y1 - 1)
  else:
    # No border — slots paint at the box's top/bottom row if available.
    let y0 = c.rect.y
    let y1 = c.rect.y + max(0, c.rect.h - 1)
    if slots.topL.len > 0 or slots.topR.len > 0:
      renderSlotRow(c, ctx, slots.topL, slots.topR, y0)
    if (slots.botL.len > 0 or slots.botR.len > 0) and y1 != y0:
      renderSlotRow(c, ctx, slots.botL, slots.botR, y1)
    if (slots.botInL.len > 0 or slots.botInR.len > 0) and y1 != y0:
      renderSlotRow(c, ctx, slots.botInL, slots.botInR, y1 - 1)
  if c.input == nil: return
  c.input.rect = c.innerRect()
  c.input.focused = c.focused
  render(Component(c.input), ctx)

method handleEvent*(c: InputBox, ev: Event): bool {.gcsafe.} =
  if c.input == nil: return false
  # Keep the inner Input's rect in sync even before the first render —
  # handleEvent may fire first (e.g. a click handler right after the
  # parent sets our rect), and the inner Input reads rect.h to decide
  # single- vs multi-line behavior.
  c.input.rect = c.innerRect()
  c.input.focused = c.focused
  if ev.kind == evFocus:
    c.focused = ev.focused
  return c.input.handleEvent(ev)

proc registerInputBoxComponents*(r: Registry) =
  r.registerTag("InputBox", newInputBox)
