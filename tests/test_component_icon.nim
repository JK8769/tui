import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/icon
import mock_runtime

suite "<Icon> — glyph resolution":
  test "literal glyph wins":
    let root = parseDoc("""<Icon glyph="★"/>""")
    let i = Icon(newIcon(root))
    check i.glyph == Rune(0x2605)

  test "named icon resolves":
    let root = parseDoc("""<Icon name="check"/>""")
    let i = Icon(newIcon(root))
    check i.glyph == Rune(0x2713)

  test "unknown name falls back to '?'":
    let root = parseDoc("""<Icon name="bogus"/>""")
    let i = Icon(newIcon(root))
    check i.glyph == Rune('?')

  test "glyph attr takes precedence over name":
    let root = parseDoc("""<Icon name="check" glyph="X"/>""")
    let i = Icon(newIcon(root))
    check i.glyph == Rune('X')

  test "astral plane glyph":
    let root = parseDoc("""<Icon name="folder"/>""")
    let i = Icon(newIcon(root))
    check i.glyph == Rune(0x1F4C1)

  test "new Zen-facing glyphs":
    let cases = {
      "rocket":        0x1F680,
      "wrench":        0x1F527,
      "scroll":        0x1F4DC,
      "hamburger":     0x2630,
      "menu":          0x2630,
      "pencil":        0x270E,
      "chevron-down":  0x25BC,
      "chevron-right": 0x25B6,
      "search":        0x1F50D,
    }
    for (name, cp) in cases:
      let root = parseDoc("""<Icon name="""" & name & """"/>""")
      let i = Icon(newIcon(root))
      check i.glyph == Rune(cp)

suite "<Icon> — render":
  test "draws single rune at rect origin":
    let root = parseDoc("""<Icon name="star"/>""")
    let i = Icon(newIcon(root))
    i.rect = rect(3, 7, 1, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].op == doRune
    check rec.calls[0].x == 3
    check rec.calls[0].y == 7
    check rec.calls[0].rune == Rune(0x2605)

  test "passes style":
    let root = parseDoc("""<Icon name="warning" fg="yellow"/>""")
    let i = Icon(newIcon(root))
    i.rect = rect(0, 0, 1, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check rec.calls[0].style.fg == Color(3)

suite "<Icon> via registry":
  test "registerIconComponents":
    let reg = newRegistry()
    reg.registerIconComponents()
    let root = parseDoc("""<Icon name="check"/>""")
    let c = reg.build(root)
    check c != nil
    check c of Icon
