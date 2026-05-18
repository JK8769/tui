## Tests for G2 (scrollable Box) and G3 (`tail="auto"`).
##
## Together they unblock the chat_view migration: a feed of variable-height
## messages can now be expressed as a scrollable content-sized Box that
## auto-tails on append unless the user has scrolled away.

import std/[unittest, strutils, strtabs]
import tui/runtime
import ttml/[parser, types]
import tui/components/[box, text, markdown]
import mock_runtime

proc buildBox(xml: string): Box =
  let reg = newRegistry()
  reg.registerBoxComponents()
  reg.registerTextComponents()
  reg.registerMarkdownComponents()
  Box(reg.build(parseDoc(xml)))

proc renderAt(b: Box, x, y, w, h: int) =
  b.rect = rect(x, y, w, h)
  var rec = newRecorder()
  var ctx = newMockCtx(rec)
  render(b, ctx)

proc wheelEvent(button: MouseButton, x, y: int): Event =
  mouseEvent(x, y, button, maPress)

# ── G2 — scroll axis declaration ────────────────────────────────────

suite "Box — scroll axis attribute":
  test "scroll=\"none\" is the same as omitting":
    let b1 = buildBox("<Box class=\"flex-col\"/>")
    let b2 = buildBox("<Box class=\"flex-col\" scroll=\"none\"/>")
    check b1.scrollAxis == saNone
    check b2.scrollAxis == saNone
    check b1.effectiveScrollAxis == saNone

  test "scroll=\"y\" enables vertical":
    let b = buildBox("<Box class=\"flex-col\" scroll=\"y\"/>")
    check b.scrollAxis == saY
    check b.effectiveScrollAxis == saY

  test "scroll=\"x\" enables horizontal":
    let b = buildBox("<Box class=\"flex-row\" scroll=\"x\"/>")
    check b.scrollAxis == saX
    check b.effectiveScrollAxis == saX

  test "scroll=\"auto\" follows layout direction":
    let bc = buildBox("<Box class=\"flex-col\" scroll=\"auto\"/>")
    let br = buildBox("<Box class=\"flex-row\" scroll=\"auto\"/>")
    check bc.effectiveScrollAxis == saY
    check br.effectiveScrollAxis == saX

  test "unknown scroll value falls back to none":
    let b = buildBox("<Box class=\"flex-col\" scroll=\"sideways\"/>")
    check b.scrollAxis == saNone

# ── G2 — layout with scroll ─────────────────────────────────────────

suite "Box — scrollable layout uses natural sizes":
  test "scrollable flex-col uses naturalHeight for each child":
    # Three children, each Markdown of fixed lines. Scrollable column
    # should give each its natural height even though we'd normally
    # split the remainder.
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b\"/>" &      # natural 2
      "<Markdown content=\"x&#10;y&#10;z\"/>" &  # natural 3
      "<Markdown content=\"q\"/>" &              # natural 1
      "</Box>")
    b.renderAt(0, 0, 20, 100)
    check b.children[0].rect.h == 2
    check b.children[1].rect.h == 3
    check b.children[2].rect.h == 1
    # Children stack contiguously from the top.
    check b.children[0].rect.y == 0
    check b.children[1].rect.y == 2
    check b.children[2].rect.y == 5

  test "non-scrollable flex-col keeps old flex-remainder behavior":
    let b = buildBox(
      "<Box class=\"flex-col\">" &
      "<Text content=\"a\"/>" &
      "<Text content=\"b\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 10)
    check b.children[0].rect.h == 5    # remainder split
    check b.children[1].rect.h == 5

  test "explicit h=N still honored inside scrollable box":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Text h=\"4\" content=\"fixed\"/>" &
      "<Markdown content=\"x&#10;y\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 100)
    check b.children[0].rect.h == 4   # explicit honored
    check b.children[1].rect.h == 2   # natural

# ── G2 — contentHeight + maxScrollY ─────────────────────────────────

suite "Box — content height vs viewport":
  test "contentHeight sums natural sizes":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b\"/>" &      # 2
      "<Markdown content=\"x&#10;y&#10;z\"/>" &  # 3
      "</Box>")
    b.renderAt(0, 0, 20, 100)
    check b.contentHeight == 5

  test "maxScrollY = contentHeight - viewport, never negative":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e\"/>" &  # 5
      "</Box>")
    b.renderAt(0, 0, 20, 3)   # viewport 3
    check b.maxScrollY == 2

  test "maxScrollY = 0 when content fits viewport":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 10)
    check b.maxScrollY == 0

# ── G2 — wheel events ───────────────────────────────────────────────

suite "Box — wheel events scroll":
  test "wheel-down advances scrollY by ScrollWheelStep":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g&#10;h&#10;i&#10;j\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    check b.scrollY == 0
    check b.handleEvent(wheelEvent(mbWheelDown, 5, 1)) == true
    check b.scrollY == ScrollWheelStep

  test "wheel-up reduces scrollY":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    b.scrollY = 4
    check b.handleEvent(wheelEvent(mbWheelUp, 5, 1)) == true
    check b.scrollY == 4 - ScrollWheelStep

  test "wheel events outside the rect are ignored":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e\"/>" &
      "</Box>")
    b.renderAt(0, 0, 10, 3)
    check b.handleEvent(wheelEvent(mbWheelDown, 99, 99)) == false
    check b.scrollY == 0

  test "wheel events on non-scrollable Box are not consumed":
    let b = buildBox(
      "<Box class=\"flex-col\">" &
      "<Text content=\"a\"/>" &
      "</Box>")
    b.renderAt(0, 0, 10, 5)
    check b.handleEvent(wheelEvent(mbWheelDown, 5, 1)) == false

  test "wheel-down clamps at maxScrollY":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d\"/>" &
      "</Box>")
    b.renderAt(0, 0, 10, 3)
    # contentH=4, viewport=3, maxScrollY=1
    b.scrollY = 0
    discard b.handleEvent(wheelEvent(mbWheelDown, 5, 1))
    check b.scrollY == 1   # clamped to max

  test "wheel-up clamps at 0":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e\"/>" &
      "</Box>")
    b.renderAt(0, 0, 10, 3)
    b.scrollY = 1
    discard b.handleEvent(wheelEvent(mbWheelUp, 5, 1))
    check b.scrollY == 0

# ── G2 — scrollTop / scrollLeft attributes ──────────────────────────

suite "Box — scrollTop / scrollLeft initial position":
  test "scrollTop=N initializes scrollY":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\" scrollTop=\"3\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g\"/>" &
      "</Box>")
    check b.scrollY == 3

  test "scrollLeft=N initializes scrollX":
    let b = buildBox(
      "<Box class=\"flex-row\" scroll=\"x\" scrollLeft=\"5\"/>")
    check b.scrollX == 5

# ── G3 — tail="auto" ────────────────────────────────────────────────

suite "Box — tail=\"auto\" pins to bottom":
  test "tail=auto snaps to maxScrollY on layout":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\" tail=\"auto\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    # contentH=5, viewport=3, maxScrollY=2 → tail snaps to 2
    check b.scrollY == 2

  test "tail=auto preserves on content growth":
    let b = buildBox(
      "<Box id=\"feed\" class=\"flex-col\" scroll=\"y\" tail=\"auto\">" &
      "<Markdown content=\"a&#10;b\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    # Initially fits in viewport, no scroll needed
    check b.scrollY == 0
    # Simulate growth: replace inner Markdown with a taller one.
    let bigger = parseDoc(
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f\"/>")
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    b.children[0] = reg.build(bigger)
    b.renderAt(0, 0, 20, 3)
    # Now contentH=6, viewport=3 → tail pins to 3
    check b.scrollY == 3

  test "wheel-up clears tail-auto":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\" tail=\"auto\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    check b.tailAuto == true
    check b.scrollY == 4   # contentH=7, viewport=3, max=4
    discard b.handleEvent(wheelEvent(mbWheelUp, 5, 1))
    check b.tailAuto == false

  test "wheel-down to bottom re-engages tail-auto":
    let b = buildBox(
      "<Box class=\"flex-col\" scroll=\"y\" tail=\"auto\">" &
      "<Markdown content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g\"/>" &
      "</Box>")
    b.renderAt(0, 0, 20, 3)
    # Initial: tail engaged
    discard b.handleEvent(wheelEvent(mbWheelUp, 5, 1))
    check b.tailAuto == false
    # Scroll back down — first event keeps tailAuto false, then a few more
    # until we're at the bottom
    while b.scrollY < b.maxScrollY:
      discard b.handleEvent(wheelEvent(mbWheelDown, 5, 1))
    # After reaching maxScrollY, tail re-engages
    check b.tailAuto == true

  test "tail-auto without scrollable axis is a no-op":
    let b = buildBox("<Box class=\"flex-col\" tail=\"auto\"/>")
    check b.tailAuto == true
    check b.effectiveScrollAxis == saNone
    # Render shouldn't crash
    b.renderAt(0, 0, 10, 5)
