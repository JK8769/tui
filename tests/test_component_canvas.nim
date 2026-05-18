import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/canvas
import mock_runtime

suite "<Canvas> — parsing":
  test "defaults":
    let root = parseDoc("""<Canvas width="8" height="6"/>""")
    let c = Canvas(newCanvas(root))
    check c.w == 8
    check c.h == 6
    check c.res == crHalf
    check c.pixels.len == 48

  test "braille resolution":
    let root = parseDoc("""<Canvas width="4" height="8" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    check c.res == crBraille

  test "empty canvas":
    let root = parseDoc("""<Canvas width="0" height="0"/>""")
    let c = Canvas(newCanvas(root))
    check c.pixels.len == 0

suite "<Canvas> — pixel ops":
  test "setPixel / getPixel round-trip":
    let root = parseDoc("""<Canvas width="4" height="4"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(1, 2, true)
    check c.getPixel(1, 2)
    check not c.getPixel(0, 0)

  test "out of bounds is silent":
    let root = parseDoc("""<Canvas width="4" height="4"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(-1, 0, true)
    c.setPixel(10, 10, true)
    check not c.getPixel(-1, 0)
    check not c.getPixel(10, 10)

  test "clear":
    let root = parseDoc("""<Canvas width="3" height="3"/>""")
    let c = Canvas(newCanvas(root))
    for x in 0..2:
      for y in 0..2:
        c.setPixel(x, y, true)
    c.clear()
    for p in c.pixels: check not p

  test "drawRect fills":
    let root = parseDoc("""<Canvas width="6" height="6"/>""")
    let c = Canvas(newCanvas(root))
    c.drawRect(1, 1, 3, 3, true)
    check c.getPixel(1, 1)
    check c.getPixel(3, 3)
    check not c.getPixel(0, 0)
    check not c.getPixel(4, 4)

suite "<Canvas> — cell dimensions":
  test "half-block halves height":
    let root = parseDoc("""<Canvas width="8" height="6"/>""")
    let c = Canvas(newCanvas(root))
    check c.cellWidth == 8
    check c.cellHeight == 3

  test "half-block odd height rounds up":
    let root = parseDoc("""<Canvas width="4" height="5"/>""")
    let c = Canvas(newCanvas(root))
    check c.cellHeight == 3

  test "braille halves width, quarters height":
    let root = parseDoc("""<Canvas width="4" height="8" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    check c.cellWidth == 2
    check c.cellHeight == 2

suite "<Canvas> — render (half)":
  test "empty canvas draws all spaces":
    let root = parseDoc("""<Canvas width="4" height="4"/>""")
    let c = Canvas(newCanvas(root))
    c.rect = rect(0, 0, 4, 2)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls.len == 8
    for call in rec.calls:
      check call.rune == Rune(' ')

  test "top pixel lit -> upper half block":
    let root = parseDoc("""<Canvas width="1" height="2"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(0, 0, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].rune == Rune(0x2580)

  test "bottom pixel lit -> lower half block":
    let root = parseDoc("""<Canvas width="1" height="2"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(0, 1, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x2584)

  test "both lit -> full block":
    let root = parseDoc("""<Canvas width="1" height="2"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(0, 0, true)
    c.setPixel(0, 1, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x2588)

  test "clips to rect":
    let root = parseDoc("""<Canvas width="10" height="10"/>""")
    let c = Canvas(newCanvas(root))
    c.rect = rect(0, 0, 3, 2)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls.len == 3 * 2

  test "passes style":
    let root = parseDoc("""<Canvas width="2" height="2" fg="red"/>""")
    let c = Canvas(newCanvas(root))
    c.rect = rect(0, 0, 2, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    for call in rec.calls:
      check call.style.fg == Color(1)

suite "<Canvas> — render (braille)":
  test "empty braille draws U+2800":
    let root = parseDoc("""<Canvas width="2" height="4" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].rune == Rune(0x2800)

  test "single pixel at (0,0) lights dot1 (bit0)":
    let root = parseDoc("""<Canvas width="2" height="4" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(0, 0, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x2801)

  test "all 8 dots lit -> U+28FF":
    let root = parseDoc("""<Canvas width="2" height="4" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    for y in 0..3:
      for x in 0..1:
        c.setPixel(x, y, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x28FF)

  test "bottom-right pixel (1,3) lights dot8 (bit7)":
    let root = parseDoc("""<Canvas width="2" height="4" resolution="braille"/>""")
    let c = Canvas(newCanvas(root))
    c.setPixel(1, 3, true)
    c.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(c), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x2880)  # 0x2800 + 0x80

suite "<Canvas> via registry":
  test "registerCanvasComponents":
    let reg = newRegistry()
    reg.registerCanvasComponents()
    let root = parseDoc("""<Canvas width="4" height="4"/>""")
    let c = reg.build(root)
    check c != nil
    check c of Canvas
