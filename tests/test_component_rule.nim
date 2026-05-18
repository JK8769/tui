import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/rule
import mock_runtime

suite "<Rule> component — direction & glyph":
  test "default is horizontal with U+2500":
    let root = parseDoc("<Rule/>")
    let r = Rule(newRule(root))
    check r.dir == rdHorizontal
    check r.ch == Rune(0x2500)

  test "dir=vertical selects U+2502":
    let root = parseDoc("""<Rule dir="vertical"/>""")
    let r = Rule(newRule(root))
    check r.dir == rdVertical
    check r.ch == Rune(0x2502)

  test "custom char":
    let root = parseDoc("""<Rule char="="/>""")
    let r = Rule(newRule(root))
    check r.ch == Rune('=')

suite "<Rule> component — render":
  test "horizontal spans rect.w":
    let root = parseDoc("<Rule/>")
    let r = Rule(newRule(root))
    r.rect = rect(2, 5, 4, 1)
    let rec = newRecorder()
    render(Component(r), newMockCtx(rec))
    check rec.calls.len == 4
    check rec.calls[0].x == 2
    check rec.calls[0].y == 5
    check rec.calls[3].x == 5
    check rec.calls[3].y == 5

  test "vertical spans rect.h":
    let root = parseDoc("""<Rule dir="vertical"/>""")
    let r = Rule(newRule(root))
    r.rect = rect(0, 0, 1, 3)
    let rec = newRecorder()
    render(Component(r), newMockCtx(rec))
    check rec.calls.len == 3
    check rec.calls[2].y == 2

  test "passes style to every draw":
    let root = parseDoc("""<Rule fg="cyan"/>""")
    let r = Rule(newRule(root))
    r.rect = rect(0, 0, 2, 1)
    let rec = newRecorder()
    render(Component(r), newMockCtx(rec))
    check rec.calls.len == 2
    check rec.calls[0].style.fg == Color(6)
    check rec.calls[1].style.fg == Color(6)

suite "<Rule> via registry":
  test "registerRuleComponents":
    let reg = newRegistry()
    reg.registerRuleComponents()
    let root = parseDoc("<Rule/>")
    let c = reg.build(root)
    check c != nil
    check c of Rule
