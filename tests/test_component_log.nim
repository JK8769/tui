import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/log
import mock_runtime

proc buildLog(xml: string): Log =
  let reg = newRegistry()
  reg.registerLogComponents()
  let root = parseDoc(xml)
  Log(reg.build(root))

suite "<Log> — parsing":
  test "default max":
    let l = buildLog("""<Log/>""")
    check l.maxLines == DefaultMaxLines
    check l.lineCount == 0

  test "max attr":
    let l = buildLog("""<Log max="50"/>""")
    check l.maxLines == 50

  test "max attr: bogus falls back":
    let l = buildLog("""<Log max="not a number"/>""")
    check l.maxLines == DefaultMaxLines

  test "max clamped to 1":
    let l = buildLog("""<Log max="0"/>""")
    check l.maxLines == 1

suite "<Log> — runtime mutation":
  test "append single line":
    let l = buildLog("""<Log/>""")
    l.append("hello")
    check l.lineCount == 1
    check l.lines[0] == "hello"

  test "append openArray":
    let l = buildLog("""<Log/>""")
    l.append(@["a", "b", "c"])
    check l.lineCount == 3
    check l.lines == @["a", "b", "c"]

  test "append past maxLines drops oldest":
    let l = buildLog("""<Log max="3"/>""")
    l.append(@["a", "b", "c", "d", "e"])
    check l.lineCount == 3
    check l.lines == @["c", "d", "e"]

  test "clear":
    let l = buildLog("""<Log/>""")
    l.append(@["a", "b"])
    l.clear()
    check l.lineCount == 0

suite "<Log> — render":
  test "bottom-aligned when underfull":
    let l = buildLog("""<Log/>""")
    l.append(@["one", "two"])
    l.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    # 5 rows high, 2 lines → drawn at y=3 and y=4.
    var oneY, twoY = -1
    for call in rec.calls:
      if call.op == doString:
        if call.text == "one": oneY = call.y
        if call.text == "two": twoY = call.y
    check oneY == 3
    check twoY == 4

  test "shows tail when overflowing":
    let l = buildLog("""<Log/>""")
    l.append(@["a", "b", "c", "d", "e"])
    l.rect = rect(0, 0, 5, 3)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    var lines: seq[string]
    for call in rec.calls:
      if call.op == doString: lines.add call.text
    check lines == @["c", "d", "e"]

  test "long line truncated to rect.w":
    let l = buildLog("""<Log/>""")
    l.append("abcdefghij")
    l.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    for call in rec.calls:
      if call.op == doString:
        var n = 0
        for _ in call.text.runes: inc n
        check n <= 4

  test "empty log: no-op":
    let l = buildLog("""<Log/>""")
    l.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    check rec.calls.len == 0

  test "rect.h == 0: no-op":
    let l = buildLog("""<Log/>""")
    l.append("x")
    l.rect = rect(0, 0, 10, 0)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    check rec.calls.len == 0

  test "style applied":
    let l = buildLog("""<Log fg="yellow"/>""")
    l.append("hi")
    l.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    var sawStyled = false
    for call in rec.calls:
      if call.op == doString and call.text == "hi" and call.style.fg == Color(3):
        sawStyled = true
    check sawStyled

suite "<Log> via registry":
  test "registerLogComponents":
    let reg = newRegistry()
    reg.registerLogComponents()
    let root = parseDoc("""<Log max="5"/>""")
    let c = reg.build(root)
    check c != nil
    check c of Log
    check Log(c).maxLines == 5
