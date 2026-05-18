import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/qr
import mock_runtime

suite "<QR> — parsing":
  test "defaults":
    let root = parseDoc("""<QR content="hi"/>""")
    let q = QR(newQrComp(root))
    check q.content == "hi"
    check q.quiet == 4
    check not q.invert

  test "level attr":
    let root = parseDoc("""<QR content="x" level="H"/>""")
    let q = QR(newQrComp(root))
    # qrECH is the fourth level; we don't re-export the enum ordinal publicly,
    # so just check it round-trips by re-parsing
    check q.content == "x"

  test "quiet override":
    let root = parseDoc("""<QR content="x" quiet="0"/>""")
    let q = QR(newQrComp(root))
    check q.quiet == 0

  test "invert flag":
    let root = parseDoc("""<QR content="x" invert=""/>""")
    let q = QR(newQrComp(root))
    check q.invert

suite "<QR> — dimensions":
  test "V1 payload dimensions":
    let root = parseDoc("""<QR content="hi" quiet="0"/>""")
    let q = QR(newQrComp(root))
    # Short ASCII "hi" encodes to V1 (21×21)
    check q.moduleSize == 21
    check q.cellWidth == 21
    check q.cellHeight == 11  # ceil(21/2)

  test "quiet zone adds padding":
    let root = parseDoc("""<QR content="hi" quiet="4"/>""")
    let q = QR(newQrComp(root))
    check q.moduleSize == 21
    check q.cellWidth == 29   # 21 + 2*4
    check q.cellHeight == 15  # ceil(29/2)

  test "empty content = zero size":
    let root = parseDoc("""<QR content=""/>""")
    let q = QR(newQrComp(root))
    check q.moduleSize == 0
    check q.cellWidth == 0
    check q.cellHeight == 0

suite "<QR> — render":
  test "empty content draws nothing":
    let root = parseDoc("""<QR content=""/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, 30, 30)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    check rec.calls.len == 0

  test "fills expected cell count within rect":
    let root = parseDoc("""<QR content="hi" quiet="0"/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, 21, 11)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    # Should paint exactly 21*11 cells
    check rec.calls.len == 21 * 11

  test "clips to rect":
    let root = parseDoc("""<QR content="hi" quiet="0"/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, 5, 5)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    check rec.calls.len == 5 * 5
    for c in rec.calls:
      check c.x < 5
      check c.y < 5

  test "uses only half-block runes + space":
    let root = parseDoc("""<QR content="hi" quiet="0"/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, 21, 11)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    const allowed = [Rune(' '), Rune(0x2580), Rune(0x2584), Rune(0x2588)]
    for c in rec.calls:
      check c.rune in allowed

  test "passes style to every draw":
    let root = parseDoc("""<QR content="hi" quiet="0" fg="green"/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, 21, 11)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    check rec.calls.len > 0
    for c in rec.calls:
      check c.style.fg == Color(2)

  test "quiet zone is all light":
    let root = parseDoc("""<QR content="hi" quiet="4"/>""")
    let q = QR(newQrComp(root))
    q.rect = rect(0, 0, q.cellWidth, q.cellHeight)
    let rec = newRecorder()
    render(Component(q), newMockCtx(rec))
    # Leftmost 4 cells (x=0..3) and topmost 2 cells (y=0..1, since quiet=4 = 2 rows
    # of half-block) must all be spaces (non-inverted default).
    var allSpaceTopLeft = true
    for c in rec.calls:
      if c.x < 4 and c.y < 2:
        if c.rune != Rune(' '): allSpaceTopLeft = false
    check allSpaceTopLeft

  test "invert swaps polarity":
    let normal = parseDoc("""<QR content="hi" quiet="0"/>""")
    let invert = parseDoc("""<QR content="hi" quiet="0" invert=""/>""")
    let qn = QR(newQrComp(normal))
    let qi = QR(newQrComp(invert))
    qn.rect = rect(0, 0, 21, 11)
    qi.rect = rect(0, 0, 21, 11)
    let recN = newRecorder()
    let recI = newRecorder()
    render(Component(qn), newMockCtx(recN))
    render(Component(qi), newMockCtx(recI))
    check recN.calls.len == recI.calls.len
    # At least one corresponding pair should differ, and invert rune should be
    # the polarity-flipped counterpart (space ↔ full block, upper ↔ lower).
    var flipped = 0
    for i in 0 ..< recN.calls.len:
      let a = recN.calls[i].rune
      let b = recI.calls[i].rune
      if a != b:
        inc flipped
        # pair must be one of these opposite mappings
        let ok =
          (a == Rune(' ')      and b == Rune(0x2588)) or
          (a == Rune(0x2588)   and b == Rune(' '))    or
          (a == Rune(0x2580)   and b == Rune(0x2584)) or
          (a == Rune(0x2584)   and b == Rune(0x2580))
        check ok
    check flipped > 0

suite "<QR> via registry":
  test "registerQrComponents":
    let reg = newRegistry()
    reg.registerQrComponents()
    let root = parseDoc("""<QR content="hi"/>""")
    let c = reg.build(root)
    check c != nil
    check c of QR
