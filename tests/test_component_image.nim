import std/unittest
import tui/runtime
import ttml/parser
import tui/components/image
import mock_runtime

proc buildImage(xml: string): Image =
  let reg = newRegistry()
  reg.registerImageComponents()
  let root = parseDoc(xml)
  Image(reg.build(root))

suite "<Image> — parsing":
  test "defaults":
    let i = buildImage("""<Image/>""")
    check i.src == ""
    check i.alt == ""
    check i.fit == ifFill
    check i.width == 0
    check i.height == 0

  test "src + alt":
    let i = buildImage("""<Image src="logo.png" alt="logo"/>""")
    check i.src == "logo.png"
    check i.alt == "logo"

  test "fit variants":
    check buildImage("""<Image fit="contain"/>""").fit == ifContain
    check buildImage("""<Image fit="cover"/>""").fit == ifCover
    check buildImage("""<Image fit="fill"/>""").fit == ifFill
    check buildImage("""<Image fit="bogus"/>""").fit == ifFill

  test "explicit w/h":
    let i = buildImage("""<Image w="20" h="10"/>""")
    check i.width == 20
    check i.height == 10

  test "malformed dims clamp to 0":
    let i = buildImage("""<Image w="oops" h="-5"/>""")
    check i.width == 0
    check i.height == 0

suite "<Image> — effectiveSize":
  test "explicit dims win":
    let i = buildImage("""<Image w="7" h="3"/>""")
    i.rect = rect(0, 0, 40, 20)
    let (w, h) = i.effectiveSize()
    check w == 7
    check h == 3

  test "falls back to rect":
    let i = buildImage("""<Image/>""")
    i.rect = rect(0, 0, 40, 20)
    let (w, h) = i.effectiveSize()
    check w == 40
    check h == 20

suite "<Image> — render fallback":
  test "alt wins over src for label":
    let i = buildImage("""<Image src="logo.png" alt="LOGO"/>""")
    i.rect = rect(0, 0, 20, 5)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].text == "[ LOGO ]"

  test "src used when no alt":
    let i = buildImage("""<Image src="p.png"/>""")
    i.rect = rect(0, 0, 20, 5)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].text == "[ p.png ]"

  test "generic label when bare":
    let i = buildImage("""<Image/>""")
    i.rect = rect(0, 0, 20, 5)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].text == "[ image ]"

  test "label centered horizontally":
    let i = buildImage("""<Image alt="x"/>""")
    i.rect = rect(0, 0, 10, 3)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    # label is "[ x ]" → 5 runes; box 10 wide → x offset = (10 - 5) / 2 = 2
    check rec.calls[0].x == 2

  test "skips when label wider than box":
    let i = buildImage("""<Image alt="waytoolongforabox"/>""")
    i.rect = rect(0, 0, 5, 3)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    check rec.calls.len == 0

  test "skips when zero-sized":
    let i = buildImage("""<Image alt="x"/>""")
    i.rect = rect(0, 0, 0, 0)
    let rec = newRecorder()
    render(i, newMockCtx(rec))
    check rec.calls.len == 0
