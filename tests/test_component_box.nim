import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/[box, text, rule]
import mock_runtime

proc buildTestRegistry(): Registry =
  result = newRegistry()
  result.registerBoxComponents()
  result.registerTextComponents()
  result.registerRuleComponents()

suite "<Box> — parsing":
  test "defaults":
    let root = parseDoc("<Box/>")
    let b = Box(newBox(root))
    check b.layout == blColumn
    check not b.border
    check not b.rounded
    check b.title == ""

  test "border + title + rounded":
    let root = parseDoc("""<Box border="" rounded="" title="Agents"/>""")
    let b = Box(newBox(root))
    check b.border
    check b.rounded
    check b.title == "Agents"

  test "flex-row class":
    let root = parseDoc("""<Box class="flex-row"/>""")
    let b = Box(newBox(root))
    check b.layout == blRow

suite "<Box> — rect math":
  test "innerRect shrinks by 1 when bordered":
    let root = parseDoc("""<Box border=""/>""")
    let b = Box(newBox(root))
    b.rect = rect(0, 0, 10, 5)
    let inner = b.innerRect
    check inner == rect(1, 1, 8, 3)

  test "innerRect equals rect without border":
    let root = parseDoc("<Box/>")
    let b = Box(newBox(root))
    b.rect = rect(2, 3, 4, 5)
    check b.innerRect == rect(2, 3, 4, 5)

suite "<Box> — children layout":
  test "column splits inner height evenly":
    let reg = buildTestRegistry()
    let doc = parseDoc("<Box><Text>a</Text><Text>b</Text></Box>")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 4)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children.len == 2
    check b.children[0].rect == rect(0, 0, 10, 2)
    check b.children[1].rect == rect(0, 2, 10, 2)

  test "row splits inner width evenly":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box class="flex-row"><Text>a</Text><Text>b</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 4)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children[0].rect == rect(0, 0, 5, 4)
    check b.children[1].rect == rect(5, 0, 5, 4)

  test "last child absorbs remainder":
    let reg = buildTestRegistry()
    let doc = parseDoc("<Box><Text>a</Text><Text>b</Text><Text>c</Text></Box>")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 10)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # each gets 3, last gets 4
    check b.children[0].rect.h == 3
    check b.children[1].rect.h == 3
    check b.children[2].rect.h == 4

suite "<Box> — child sizing (rule 1+2)":
  test "column honors h= hint on one child":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box><Text>a</Text><Text h="3">b</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 10)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # first child is flex (gets 7), second has h=3
    check b.children[0].rect == rect(0, 0, 10, 7)
    check b.children[1].rect == rect(0, 7, 10, 3)

  test "column all explicit — exact sizes":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box><Text h="2">a</Text><Text h="5">b</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 10)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children[0].rect.h == 2
    check b.children[1].rect.h == 5  # does NOT absorb remainder — hint wins

  test "column all flex — even split (regression)":
    let reg = buildTestRegistry()
    let doc = parseDoc("<Box><Text>a</Text><Text>b</Text></Box>")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 4)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children[0].rect == rect(0, 0, 10, 2)
    check b.children[1].rect == rect(0, 2, 10, 2)

  test "column mixed — hinted reserved, flex split the rest":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box><Text>a</Text><Text>b</Text><Text h="3">c</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 10)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # 10 - 3 = 7 to split across 2 flex → 3 and 4 (last absorbs remainder)
    check b.children[0].rect.h == 3
    check b.children[1].rect.h == 4
    check b.children[2].rect.h == 3

  test "column over-budget — hints honored, flex collapses to 0":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box><Text>flex</Text><Text h="10">big</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 6)  # only 6 rows, child wants 10
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children[0].rect.h == 0   # flex got squeezed out
    check b.children[1].rect.h == 10  # hint honored as given (overflows box)

  test "row honors w= hint":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box class="flex-row"><Text w="4">a</Text><Text>b</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 20, 5)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.children[0].rect == rect(0, 0, 4, 5)
    check b.children[1].rect == rect(4, 0, 16, 5)

  test "malformed h= falls back to flex":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box><Text h="oops">a</Text><Text>b</Text></Box>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 10)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # both treated as flex → even split 5/5
    check b.children[0].rect.h == 5
    check b.children[1].rect.h == 5

suite "<Box> — border rendering":
  test "corners + edges drawn":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box border=""/>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 4, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # 4 corners + 2*(w-2) horizontal + 2*(h-2) vertical = 4 + 4 + 2 = 10 runes
    check rec.calls.len == 10
    # First draw is top-left corner
    check rec.calls[0].rune == Rune(0x250C)
    check rec.calls[0].x == 0
    check rec.calls[0].y == 0

  test "rounded corners":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box border="" rounded=""/>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 3, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x256D)  # rounded TL

  test "title embedded":
    let reg = buildTestRegistry()
    let doc = parseDoc("""<Box border="" title="Hi"/>""")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    var sawTitle = false
    for c in rec.calls:
      if c.op == doString and c.text == " Hi " and c.x == 2 and c.y == 0:
        sawTitle = true
    check sawTitle

suite "<Box> — renders children":
  test "child drawString calls reach recorder":
    let reg = buildTestRegistry()
    let doc = parseDoc("<Box><Text>hello</Text></Box>")
    let b = Box(reg.build(doc))
    b.rect = rect(0, 0, 10, 1)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    var sawHello = false
    for c in rec.calls:
      if c.op == doString and c.text == "hello":
        sawHello = true
    check sawHello
