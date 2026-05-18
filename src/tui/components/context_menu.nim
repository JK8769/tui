## <ContextMenu> — popup-style picker rendered as a bordered list.
##
##   <ContextMenu items="solar,corp,demo"
##                id="picker"
##                idPrefix="template-"/>
##
## Renders as:
##
##     ╭───────────────────╮
##     │  solar             │   ← clickable, id="template-solar"
##     │  corp              │   ← clickable, id="template-corp"
##     │  demo              │   ← clickable, id="template-demo"
##     ╰───────────────────╯
##
## Attrs:
##   items="a,b,c"     comma-separated menu items
##   idPrefix="…"      prefix prepended to each item to form its
##                      clickable id (default: empty)
##   id="…"            id for the menu container (used as the swap
##                      target if the producer wants to dismiss it
##                      with a `swap` event)
##   title="…"         optional title embedded in the top border
##   fg/bg/...         style applied to the border + item text
##
## Implementation: ContextMenu is *syntactic sugar* over Box + Text.
## The factory expands a single `<ContextMenu items="a,b,c"/>` tag
## into a bordered, rounded `<Box class="flex-col">` containing one
## clickable `<Text id="<prefix><item>" content=" <item>"/>` per
## item. No new render method, no new layout logic — the existing
## Box border-drawing and Text painting do all the work.
##
## On click, the existing `hitTestClickable` walks the component
## tree, finds the row's Text component, and returns its id. Producers
## receive the click as `{"method":"click","target":"#<prefix><item>"}`
## — the menu acts like N independent clickable elements collected
## into one bordered region.
##
## This composability is the model for "tui extension tags": prefer
## expanding into existing components over writing a new renderer
## class. New render code is only justified when the visual or
## interactive behavior genuinely can't be expressed as a tree of
## standard tags.

import std/[tables, strutils]
import ttml/types
import ../runtime
import ./box
import ./text

proc newContextMenu*(node: TtmlNode): Component =
  ## Factory for `<ContextMenu>`. Builds a Box + Text tree at
  ## registration time. Returns the Box (which the build()-walker
  ## then attaches to its parent with `.node = the ContextMenu
  ## TtmlNode`).
  ##
  ## We synthesize a fresh Box TtmlNode so that `newBox` reads the
  ## right structural attrs (`border`, `rounded`, `class="flex-col"`)
  ## — those are snapshot at construction, not re-read per render, so
  ## the later overwrite of `result.node` by `Registry.build` (to the
  ## original ContextMenu node) doesn't lose them.
  let itemsRaw = node.attrs.getOrDefault("items", "")
  let prefix = node.attrs.getOrDefault("idPrefix", "")
  let title = node.attrs.getOrDefault("title", "")

  # Build synthetic Box node carrying the structural attrs we want.
  let boxNode = newNode("Box")
  boxNode.attrs["border"] = ""
  boxNode.attrs["rounded"] = ""
  boxNode.attrs["class"] = "flex-col"
  if title.len > 0:
    boxNode.attrs["title"] = title
  # Forward style attrs so the host can color the menu.
  for k in ["fg", "bg", "bold"]:
    if node.attrs.hasKey(k):
      boxNode.attrs[k] = node.attrs[k]

  let theBox = newBox(boxNode)
  # Synthetic Box's TtmlNode for the parent walker's benefit. The
  # `Registry.build` caller will overwrite this with the original
  # ContextMenu node, but the Box's cached fields (`border`, etc.)
  # are already populated correctly from boxNode above.
  theBox.node = boxNode

  # One clickable Text child per item.
  let items =
    if itemsRaw.len > 0: itemsRaw.split(',')
    else: @[]
  for raw in items:
    let item = raw.strip
    if item.len == 0: continue
    let textNode = newNode("Text")
    # Leading space so the item label doesn't kiss the border. Box
    # draws border at innerRect-1; child Text starts at innerRect.x.
    textNode.attrs["content"] = " " & item & " "
    textNode.attrs["clickable"] = ""
    textNode.attrs["id"] = prefix & item
    textNode.attrs["h"] = "1"
    # Forward style overrides per-item if specified.
    for k in ["fg", "bg", "bold"]:
      if node.attrs.hasKey(k):
        textNode.attrs[k] = node.attrs[k]
    let textComp = newText(textNode)
    textComp.node = textNode
    theBox.children.add(textComp)

  result = theBox

proc registerContextMenuComponents*(r: Registry) =
  r.registerTag("ContextMenu", newContextMenu)
