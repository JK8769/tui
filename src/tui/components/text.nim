## <Text> — render inline text.
##
## Content source:
##   <Text>hello</Text>              -> content from the child #text nodes
##   <Text content="hello"/>         -> content from the attr (takes precedence)
##
## Styling attrs: fg, bg, bold, italic, underline, reverse. See runtime.parseColor.
## The component draws a single run at (rect.x, rect.y). Multi-line layout is the
## parent's problem — wrap with <Box> + line breaking for anything beyond a span.

import std/[tables, unicode]
import ttml/types, ../runtime, ../widths

type
  Text* = ref object of Component
    content*: string
    style*: Style

proc collectText(node: TtmlNode): string =
  if node.attrs.hasKey("content"):
    return node.attrs["content"]
  for child in node.children:
    if child.tag == "#text":
      result.add child.attrs.getOrDefault("content", "")

proc newText*(node: TtmlNode): Component =
  ## Factory. Registered by `registerTextComponents`.
  result = Text(
    content: collectText(node),
    style: styleFromAttrs(node)
  )

method naturalWidth*(c: Text, h: int): int {.gcsafe.} =
  ## Display-cell width of the content. Without this override, slot
  ## hosts like <InputBox> (which reads `child.naturalWidth(1)` to
  ## reserve space) would fall back to the base default of 1 and the
  ## Text would render past the slot — visually overflowing the
  ## chrome it's anchored to.
  result = c.content.toRunes.cellWidth

method naturalHeight*(c: Text, w: int): int {.gcsafe.} = 1

method render*(c: Text, ctx: RuntimeCtx) {.gcsafe.} =
  if c.content.len == 0 or ctx.drawString == nil: return
  ctx.drawString(c.rect.x, c.rect.y, c.content, c.style)

proc registerTextComponents*(r: Registry) =
  r.registerTag("Text", newText)
