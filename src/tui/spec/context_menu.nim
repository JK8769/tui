## tui/spec/context_menu — schema + smart constructor for <ContextMenu>.
##
## This is the PRODUCER-FACING contract for the ContextMenu extension
## tag. Producers (claw daemon, in-process agents emitting dashboards,
## third-party TTML emitters) import this module to construct
## ContextMenu nodes safely. They never import tui/components/context_menu
## — that's the renderer, used only by hosts (zen, future browsers).
##
## The whole module is data construction: it produces TtmlNode trees
## and links zero rendering code into the producer's binary.
##
## ── Wire format ──────────────────────────────────────────────────
##
##     <ContextMenu items="solar,corp,demo"
##                  id="picker"
##                  idPrefix="template-"
##                  title=" Templates "/>
##
## Behavior the renderer is required to provide (per tui/components/
## context_menu.nim):
##   • Draws a bordered, rounded box one row taller than the item count
##   • Each item becomes a clickable row with id=`<idPrefix><item>`
##   • Click event fires as `{"method":"click","target":"#<idPrefix><item>"}`
##     to the producer
##
## Adding new attrs here counts as a wire-protocol change; bump
## downstream consumers accordingly.

import std/[strutils, sequtils, tables]
import ttml/[types, build]

proc tContextMenu*(items: openArray[string],
                   id = "",
                   idPrefix = "",
                   title = "",
                   fg: Color = fgDefault,
                   bg: Color = fgDefault): TtmlNode =
  ## Construct a `<ContextMenu>` TtmlNode.
  ##
  ## `items` is the list of menu entries. `idPrefix` is prepended to
  ## each item to form its clickable id — pick a prefix that uniquely
  ## identifies "what kind of menu this is" so your click handler can
  ## route by prefix match (e.g. `idPrefix="template-"` lets you
  ## handle every menu pick with `if id.startsWith("template-")`).
  ##
  ## `title` shows in the top border (default: no title).
  ## `fg`/`bg` color the border + item text uniformly.
  result = newNode("ContextMenu")
  if id.len > 0:
    result.attrs["id"] = id
  # Sanitize items: drop empties and commas (commas would break the
  # serialized list format used internally by the renderer).
  let clean = items.toSeq
                   .mapIt(it.strip)
                   .filterIt(it.len > 0 and not it.contains(','))
  result.attrs["items"] = clean.join(",")
  if idPrefix.len > 0:
    result.attrs["idPrefix"] = idPrefix
  if title.len > 0:
    result.attrs["title"] = title
  if fg != fgDefault:
    result.attrs["fg"] = $fg
  if bg != fgDefault:
    result.attrs["bg"] = $bg
