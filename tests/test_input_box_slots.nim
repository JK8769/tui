## Tests for G7 — `<InputBox>` named slots.
##
## Slot children declared with `slot="top-left"` / `top-right` /
## `bottom-left` / `bottom-right` are painted in the chrome (border row)
## instead of inside the input area. Non-slotted children are ignored
## (the inner Input is auto-constructed). When slot children exist for a
## position, they override the legacy `prompt=` / `icons=` text label.

import std/[unittest, strutils, strtabs, unicode]
import tui/runtime
import ttml/[parser, types]
import tui/components/[input_box, input, text, icon]
import mock_runtime

proc buildIB(xml: string): InputBox =
  let reg = newRegistry()
  reg.registerInputBoxComponents()
  reg.registerInputComponents()
  reg.registerTextComponents()
  reg.registerIconComponents()
  InputBox(reg.build(parseDoc(xml)))

proc renderAt(b: InputBox, x, y, w, h: int): Recorder =
  b.rect = rect(x, y, w, h)
  result = newRecorder()
  var ctx = newMockCtx(result)
  render(b, ctx)

proc renderedTextAt(rec: Recorder, x, y: int): string =
  ## Concatenate every drawString call that landed at (>= x, exact y).
  for call in rec.calls:
    if call.op == doString and call.y == y and call.x >= x:
      result.add call.text

# ── Slot partitioning ───────────────────────────────────────────────

suite "InputBox — slot partitioning":
  test "non-slotted children are ignored":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text content=\"ignored\"/>" &  # no slot attr
      "</InputBox>")
    discard b.renderAt(0, 0, 30, 3)
    # Inner Input still auto-constructed; non-slotted child doesn't
    # appear in the chrome.
    check b.input != nil
    check b.children.len == 1   # the Text child is still in the tree

  test "slot=\"content\" is treated as non-slotted":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"content\" content=\"x\"/>" &
      "</InputBox>")
    # slot="content" doesn't get hoisted to chrome. Inner Input wins.
    check b.input != nil

# ── slot=top-right ──────────────────────────────────────────────────

suite "InputBox — top-right slot":
  test "single top-right child paints at right end of row 0":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-right\" content=\"X\"/>" &
      "</InputBox>")
    let rec = b.renderAt(0, 0, 20, 3)
    # The Text should be positioned near the right corner.
    # rect.w=20, so x1=19; slot child's x should be 18 (one left of corner).
    check b.children[0].rect.y == 0
    check b.children[0].rect.x == 18
    check b.children[0].rect.w == 1   # Text default naturalWidth=1

  test "two top-right children stack right-to-left":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-right\" content=\"A\"/>" &
      "<Text slot=\"top-right\" content=\"B\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 20, 3)
    # First child paints first (rightmost), second child paints to its left.
    let firstX = b.children[0].rect.x
    let secondX = b.children[1].rect.x
    check firstX > secondX    # first child is to the right
    check firstX - secondX >= 2   # at least 1-cell gap between

  test "top-right slot overrides legacy icons= label":
    # When a slot child exists, the slot render overpaints whatever the
    # border drew for `icons="..."`. Verify the icon label cells are
    # claimed by the slot child.
    let b = buildIB(
      "<InputBox border=\"\" icons=\"OLD\">" &
      "<Text slot=\"top-right\" content=\"NEW\"/>" &
      "</InputBox>")
    let rec = b.renderAt(0, 0, 30, 3)
    # The slot child's rect should fall within the area icons= would
    # have written to.
    let slotChild = b.children[0]
    check slotChild.rect.y == 0
    # The rendered cell at slotChild.rect.x is the slot child's content.
    # We don't try to validate styled overlay order here — that's a
    # render-pipeline detail. Just confirm the slot rendered something.
    var sawSlotRender = false
    for call in rec.calls:
      if call.op == doString and call.x == slotChild.rect.x and
         call.y == slotChild.rect.y:
        sawSlotRender = true
        break
    check sawSlotRender

# ── slot=top-left ───────────────────────────────────────────────────

suite "InputBox — top-left slot":
  test "single top-left child paints at left end of row 0":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-left\" content=\"P\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 20, 3)
    check b.children[0].rect.y == 0
    check b.children[0].rect.x == 2   # x0+2, past the corner

  test "two top-left children stack left-to-right":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-left\" content=\"A\"/>" &
      "<Text slot=\"top-left\" content=\"B\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 20, 3)
    let firstX = b.children[0].rect.x
    let secondX = b.children[1].rect.x
    check firstX < secondX
    check secondX - firstX >= 2  # gap

# ── slot=bottom-left / bottom-right ─────────────────────────────────

suite "InputBox — bottom slots":
  test "bottom-left paints on the bottom border row":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"bottom-left\" content=\"S\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 20, 5)
    # h=5, bottom row index = 4
    check b.children[0].rect.y == 4
    check b.children[0].rect.x == 2

  test "bottom-right paints on the bottom border row":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"bottom-right\" content=\"X\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 20, 5)
    check b.children[0].rect.y == 4
    check b.children[0].rect.x == 18

# ── Mixed slots ─────────────────────────────────────────────────────

suite "InputBox — mixed slot occupants":
  test "Text + Icon + Spinner can all share top-right":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Icon slot=\"top-right\" name=\"check\"/>" &
      "<Text slot=\"top-right\" content=\"OK\"/>" &
      "</InputBox>")
    discard b.renderAt(0, 0, 30, 3)
    # Both children rendered; rects are at row 0; rects don't overlap.
    check b.children[0].rect.y == 0
    check b.children[1].rect.y == 0
    let r0 = b.children[0].rect
    let r1 = b.children[1].rect
    # Children laid out without overlap (their x-ranges don't intersect).
    check (r0.x + r0.w <= r1.x) or (r1.x + r1.w <= r0.x)

# ── Backwards compat: legacy attrs still work ────────────────────────

suite "InputBox — backwards-compat with legacy prompt / icons":
  test "no slot children: prompt= label still painted":
    let b = buildIB("<InputBox border=\"\" prompt=\"# 0\"/>")
    let rec = b.renderAt(0, 0, 30, 3)
    # The label "# 0" should be in the draw output.
    var sawPrompt = false
    for call in rec.calls:
      if call.op == doString and call.text.find("# 0") >= 0:
        sawPrompt = true
        break
    check sawPrompt

  test "no slot children: icons= label still painted":
    let b = buildIB("<InputBox border=\"\" icons=\"GO\"/>")
    let rec = b.renderAt(0, 0, 30, 3)
    var sawIcons = false
    for call in rec.calls:
      if call.op == doString and call.text.find("GO") >= 0:
        sawIcons = true
        break
    check sawIcons

# ── Rendered output checks ──────────────────────────────────────────

suite "InputBox — slot children get rendered":
  test "slot child's content shows up in draw calls":
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-right\" content=\"GO\"/>" &
      "</InputBox>")
    let rec = b.renderAt(0, 0, 30, 3)
    var sawGo = false
    for call in rec.calls:
      if call.op == doString and call.text == "GO":
        sawGo = true
        break
    check sawGo

# ── Collision handling ──────────────────────────────────────────────

suite "InputBox — slot collision":
  test "narrow box drops right slot if it would collide with left":
    # 10-wide box with prompt-side content and 3 right-slot Texts can't
    # all fit. The loop bails out before overlapping the left slot.
    let b = buildIB(
      "<InputBox border=\"\">" &
      "<Text slot=\"top-left\" content=\"A\"/>" &
      "<Text slot=\"top-left\" content=\"B\"/>" &
      "<Text slot=\"top-left\" content=\"C\"/>" &
      "<Text slot=\"top-right\" content=\"X\"/>" &
      "<Text slot=\"top-right\" content=\"Y\"/>" &
      "<Text slot=\"top-right\" content=\"Z\"/>" &
      "</InputBox>")
    # Width 10 with corners = 8 usable cells. Left starts at x=2 with
    # 1-cell gap between Texts: A at 2, B at 4, C at 6 → lx becomes 8.
    # Right starts at x=8 (x1-1). Z's xStart = 8 collides with lx; bail.
    let rec = b.renderAt(0, 0, 10, 3)
    # Verify NO right-slot child overlaps a left-slot child.
    for li in 0 ..< 3:
      let lc = b.children[li]
      if lc.rect.w == 0: continue   # bailed out before assignment
      for ri in 3 ..< 6:
        let rc = b.children[ri]
        if rc.rect.w == 0: continue
        # No overlap: either rc is fully right of lc or fully left.
        check (lc.rect.x + lc.rect.w <= rc.rect.x) or
              (rc.rect.x + rc.rect.w <= lc.rect.x)
