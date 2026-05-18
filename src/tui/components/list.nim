## <List> / <ListItem> — vertically-navigable selection list.
##
##   <List>
##     <ListItem>Alpha</ListItem>
##     <ListItem icon="folder">Projects</ListItem>
##     <ListItem disabled="">Beta</ListItem>
##   </List>
##
## <List> attrs:
##   selected="N"   initially-selected index (default 0)
##   focused=""     starts focused
##   fg/bg/...      default style applied to every row
##
## <ListItem> attrs:
##   icon="name"    named icon (looked up in <Icon> library)
##   disabled=""    item cannot be selected
##   fg/bg/...      per-item overrides on top of List's style
##
## Host contract: List consumes Up/Down/Home/End/PageUp/PageDown when focused.
## Enter / Space / click are NOT consumed — the host reads `list.selected`
## (and optionally `ListItem.disabled`) and routes activation itself.
##
## Disabled items still participate in up/down nav — host decides whether
## to activate them. Auto-skip on nav is a layer above this primitive.

import std/[strutils, tables, unicode]
import ttml/types, ../runtime
import icon as icon_mod

type
  ListItem* = ref object of Component
    label*: string
    iconGlyph*: Rune       # Rune(0) == no icon
    disabled*: bool
    style*: Style

  List* = ref object of Component
    selected*: int
    style*: Style

proc collectLabel(node: TtmlNode): string =
  if node.attrs.hasKey("label"):
    return node.attrs["label"]
  for child in node.children:
    if child.tag == "#text":
      result.add child.attrs.getOrDefault("content", "")

proc newListItem*(node: TtmlNode): Component =
  let iconName = node.attrs.getOrDefault("icon", "")
  let glyph = if iconName.len > 0: icon_mod.iconGlyph(iconName, Rune(0)) else: Rune(0)
  result = ListItem(
    label: collectLabel(node),
    iconGlyph: glyph,
    disabled: node.attrs.hasKey("disabled"),
    style: styleFromAttrs(node)
  )

proc newList*(node: TtmlNode): Component =
  var sel = 0
  if node.attrs.hasKey("selected"):
    try: sel = parseInt(node.attrs["selected"].strip)
    except CatchableError: sel = 0
  result = List(
    selected: max(0, sel),
    style: styleFromAttrs(node),
    focused: node.attrs.hasKey("focused")
  )

proc itemCount*(l: List): int = l.children.len

proc clampSelected(l: List) =
  if l.children.len == 0:
    l.selected = 0
  else:
    l.selected = clamp(l.selected, 0, l.children.len - 1)

proc runeLen(s: string): int =
  for _ in s.runes: inc result

method render*(c: List, ctx: RuntimeCtx) {.gcsafe.} =
  if c.children.len == 0: return
  if ctx.drawRune == nil: return
  c.clampSelected()
  for idx, child in c.children:
    if not (child of ListItem): continue
    let item = ListItem(child)
    if idx >= c.rect.h: break  # clip to viewport
    let y = c.rect.y + idx
    let isSelected = idx == c.selected and c.focused
    # Merge list style + item style; selected row inverts.
    var st = item.style
    if st.fg == DefaultColor: st.fg = c.style.fg
    if st.bg == DefaultColor: st.bg = c.style.bg
    if isSelected: st.reverse = not st.reverse
    # Paint the full row width first so reverse-video covers trailing cells.
    for col in 0 ..< c.rect.w:
      ctx.drawRune(c.rect.x + col, y, Rune(' '), st)
    # Leading icon + one space, then label truncated to fit.
    var cx = c.rect.x
    if item.iconGlyph != Rune(0) and cx < c.rect.x + c.rect.w:
      ctx.drawRune(cx, y, item.iconGlyph, st)
      inc cx
      if cx < c.rect.x + c.rect.w: inc cx  # spacer
    if item.label.len > 0 and ctx.drawString != nil:
      let avail = c.rect.x + c.rect.w - cx
      if avail > 0:
        var shown = item.label
        if shown.runeLen > avail:
          # truncate by rune
          var acc = ""
          var n = 0
          for r in shown.runes:
            if n >= avail: break
            acc.add $r
            inc n
          shown = acc
        ctx.drawString(cx, y, shown, st)

method handleEvent*(c: List, ev: Event): bool {.gcsafe.} =
  if ev.kind == evFocus:
    c.focused = ev.focused
    return false
  if not c.focused or c.children.len == 0: return false
  if ev.kind != evKey: return false
  case ev.key.code
  of kcUp:
    if c.selected > 0: dec c.selected
    return true
  of kcDown:
    if c.selected < c.children.len - 1: inc c.selected
    return true
  of kcHome:
    c.selected = 0
    return true
  of kcEnd:
    c.selected = c.children.len - 1
    return true
  of kcPageUp:
    let step = max(1, c.rect.h)
    c.selected = max(0, c.selected - step)
    return true
  of kcPageDown:
    let step = max(1, c.rect.h)
    c.selected = min(c.children.len - 1, c.selected + step)
    return true
  else:
    return false

proc registerListComponents*(r: Registry) =
  r.registerTag("List", newList)
  r.registerTag("ListItem", newListItem)
