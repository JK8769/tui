import std/[unittest, tables]
import tui/runtime
import ttml/[types, parser]
import tui/components/text
import mock_runtime

suite "runtime — color parsing":
  test "named ANSI":
    check parseColor("red") == Color(1)
    check parseColor("bright-cyan") == Color(14)

  test "default":
    check parseColor("default") == DefaultColor
    check parseColor("") == DefaultColor

  test "hex":
    check parseColor("#ff8800") == rgb(0xff, 0x88, 0x00)

  test "unknown returns default":
    check parseColor("burgundy") == DefaultColor

suite "runtime — styleFromAttrs":
  test "reads fg and bg":
    let n = newNode("Text")
    n.attrs["fg"] = "red"
    n.attrs["bg"] = "black"
    let s = styleFromAttrs(n)
    check s.fg == Color(1)
    check s.bg == Color(0)

  test "boolean flags":
    let n = newNode("Text")
    n.attrs["bold"] = ""
    n.attrs["underline"] = "true"
    let s = styleFromAttrs(n)
    check s.bold
    check s.underline
    check not s.italic

suite "<Text> component — content":
  test "content from #text children":
    let root = parseDoc("<Text>hello world</Text>")
    let t = Text(newText(root))
    check t.content == "hello world"

  test "content attr takes precedence over children":
    let root = parseDoc("""<Text content="attr">children</Text>""")
    let t = Text(newText(root))
    check t.content == "attr"

  test "empty text":
    let root = parseDoc("<Text/>")
    let t = Text(newText(root))
    check t.content == ""

suite "<Text> component — render":
  test "draws at rect origin":
    let root = parseDoc("<Text>hi</Text>")
    let t = Text(newText(root))
    t.rect = rect(5, 3, 10, 1)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    check rec.calls.len == 1
    let c = rec.calls[0]
    check c.op == doString
    check c.x == 5
    check c.y == 3
    check c.text == "hi"

  test "empty text does not draw":
    let root = parseDoc("<Text/>")
    let t = Text(newText(root))
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    check rec.calls.len == 0

  test "styled text carries style to draw":
    let root = parseDoc("""<Text fg="red" bold="">boom</Text>""")
    let t = Text(newText(root))
    t.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].style.fg == Color(1)
    check rec.calls[0].style.bold

suite "registry — Text":
  test "registerTextComponents + build":
    let r = newRegistry()
    r.registerTextComponents()
    let root = parseDoc("<Text>hi</Text>")
    let comp = r.build(root)
    check comp != nil
    check comp of Text
    check Text(comp).content == "hi"

suite "<Text> — natural sizing":
  # Without these methods, slot hosts like <InputBox> fall back to the
  # base `naturalWidth = 1` and any Text wider than 1 cell overflows
  # the chrome it's anchored to. Caught in production: a "deepseek-chat
  # ⏷" platform indicator painted past the bottom-border corner.
  test "naturalWidth = content cell width (ASCII)":
    let t = Text(newText(parseDoc("<Text>deepseek-chat</Text>")))
    check t.naturalWidth(1) == 13

  test "naturalWidth handles wide runes (CJK)":
    let t = Text(newText(parseDoc("<Text>你好</Text>")))
    check t.naturalWidth(1) == 4              # 2 CJK runes × 2 cells

  test "naturalWidth = 0 for empty content":
    let t = Text(newText(parseDoc("<Text/>")))
    check t.naturalWidth(1) == 0

  test "naturalHeight is always 1":
    let t = Text(newText(parseDoc("<Text>anything</Text>")))
    check t.naturalHeight(80) == 1
