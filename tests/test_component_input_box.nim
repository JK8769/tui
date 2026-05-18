import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/input
import tui/components/input_box
import mock_runtime

proc mk(xml: string): InputBox = InputBox(newInputBox(parseDoc(xml)))

suite "<InputBox> — parsing":
  test "defaults":
    let b = mk("<InputBox/>")
    check not b.border
    check not b.rounded
    check b.prompt == ""
    check b.icons == ""
    check b.input != nil
    check b.input.runes.len == 0

  test "chrome attrs":
    let b = mk("""<InputBox border="" rounded="" prompt="# 0" icons="↩"/>""")
    check b.border
    check b.rounded
    check b.prompt == "# 0"
    check b.icons == "\u21A9"

  test "editing attrs forward to inner Input":
    let b = mk("""<InputBox value="hi" placeholder="search…" mask="•" maxlen="20" focused=""/>""")
    check b.input.text == "hi"
    check b.input.cursor == 2
    check b.input.placeholder == "search\u2026"
    check b.input.mask == Rune(0x2022)
    check b.input.maxLen == 20
    check b.focused
    check b.input.focused

suite "<InputBox> — rect math":
  test "innerRect with border: 2-cell pad + vertically centered":
    let b = mk("""<InputBox border=""/>""")
    b.rect = rect(0, 0, 20, 3)
    let r = b.innerRect
    check r == rect(2, 1, 16, 1)

  test "innerRect without border: spans rect verbatim":
    let b = mk("<InputBox/>")
    b.rect = rect(5, 2, 10, 3)
    let r = b.innerRect
    check r == rect(5, 2, 10, 3)

  test "innerRect in taller box fills interior (multiline support)":
    let b = mk("""<InputBox border=""/>""")
    b.rect = rect(0, 0, 20, 5)
    let r = b.innerRect
    # inner spans the full interior between borders — rect.h > 1 makes the
    # inner <Input> multiline automatically.
    check r == rect(2, 1, 16, 3)

  test "innerRect without border spans full rect (multiline allowed)":
    let b = mk("<InputBox/>")
    b.rect = rect(0, 0, 10, 4)
    check b.innerRect == rect(0, 0, 10, 4)

suite "<InputBox> — border rendering":
  test "corners + edges drawn":
    let b = mk("""<InputBox border=""/>""")
    b.rect = rect(0, 0, 4, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # Border: 4 corners + 2*(w-2) horizontals + 2*(h-2) verticals = 10 runes
    var borderRunes = 0
    for c in rec.calls:
      if c.op == doRune: inc borderRunes
    # 10 border runes + 0-width inner Input (w=4-4=0) ⇒ Input draws nothing
    check borderRunes == 10
    check rec.calls[0].rune == Rune(0x250C)  # sharp TL
    check rec.calls[0].x == 0
    check rec.calls[0].y == 0

  test "rounded corners":
    let b = mk("""<InputBox border="" rounded=""/>""")
    b.rect = rect(0, 0, 4, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check rec.calls[0].rune == Rune(0x256D)  # rounded TL

  test "prompt embedded left at offset 2":
    let b = mk("""<InputBox border="" prompt="# 0"/>""")
    b.rect = rect(0, 0, 20, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    var sawPrompt = false
    for c in rec.calls:
      if c.op == doString and c.text == " # 0 " and c.x == 2 and c.y == 0:
        sawPrompt = true
    check sawPrompt

  test "icons embedded right, offset 2 from right edge":
    let b = mk("""<InputBox border="" icons="↩"/>""")
    b.rect = rect(0, 0, 20, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # label = " ↩ " (3 runes wide). Expected x = (0+20-1) - 1 - 3 = 15
    var sawIcons = false
    for c in rec.calls:
      if c.op == doString and c.text == " \u21A9 " and c.x == 15 and c.y == 0:
        sawIcons = true
    check sawIcons

  test "prompt skipped when too wide":
    let b = mk("""<InputBox border="" prompt="way-too-long-prompt-text"/>""")
    b.rect = rect(0, 0, 10, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    for c in rec.calls:
      if c.op == doString:
        check c.text != " way-too-long-prompt-text "

  test "no border means no chrome":
    let b = mk("""<InputBox prompt="# 0" icons="↩"/>""")
    b.rect = rect(0, 0, 10, 1)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # no border runes, no prompt/icons strings — just the inner Input's placeholder/cells
    for c in rec.calls:
      check c.rune != Rune(0x250C)  # no TL corner
      if c.op == doString:
        check c.text != " # 0 "

suite "<InputBox> — inner Input rendering":
  test "placeholder renders inside the box":
    let b = mk("""<InputBox border="" placeholder="search"/>""")
    b.rect = rect(0, 0, 20, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    var sawPlaceholder = false
    for c in rec.calls:
      if c.op == doString and c.text == "search" and c.x == 2 and c.y == 1:
        sawPlaceholder = true
    check sawPlaceholder

  test "focused empty renders inner Input cells at inner rect":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 8, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # Inner rect is (2,1,4,1) — 4 space runes on row 1
    var innerSpaces = 0
    for c in rec.calls:
      if c.op == doRune and c.rune == Rune(' ') and c.y == 1:
        inc innerSpaces
    check innerSpaces == 4

suite "<InputBox> — event forwarding":
  test "char insert reaches inner Input":
    let b = mk("""<InputBox focused=""/>""")
    check b.handleEvent(charEvent(Rune('h')))
    check b.handleEvent(charEvent(Rune('i')))
    check b.text == "hi"
    check b.cursor == 2

  test "backspace, arrows forward":
    let b = mk("""<InputBox value="abc" focused=""/>""")
    check b.handleEvent(keyEvent(kcBackspace))
    check b.text == "ab"
    check b.handleEvent(keyEvent(kcLeft))
    check b.cursor == 1

  test "evFocus propagates to both":
    let b = mk("<InputBox/>")
    check not b.focused
    check not b.input.focused
    discard b.handleEvent(focusEvent(true))
    check b.focused
    check b.input.focused
    discard b.handleEvent(focusEvent(false))
    check not b.focused
    check not b.input.focused

  test "unfocused ignores char":
    let b = mk("""<InputBox value="a"/>""")
    check b.handleEvent(charEvent(Rune('x'))) == false
    check b.text == "a"

suite "<InputBox> — accessors":
  test "text / runes / cursor / textLen forward":
    let b = mk("""<InputBox value="abc"/>""")
    check b.text == "abc"
    check b.textLen == 3
    check b.cursor == 3
    check b.runes.len == 3

suite "<InputBox> — multiline pass-through":
  test "taller bordered InputBox makes inner Input multiline":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 5)  # inner = 6x3 ⇒ multiline
    check b.handleEvent(charEvent(Rune('a')))
    check b.handleEvent(keyEvent(kcEnter))       # consumed only in multiline
    check b.handleEvent(charEvent(Rune('b')))
    check b.text == "a\nb"

  test "h==3 bordered InputBox stays single-line (Enter not consumed)":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 3)  # inner = 6x1 ⇒ single-line
    # render to populate inner rect
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    check b.handleEvent(keyEvent(kcEnter)) == false

  test "mouse click inside inner Input positions cursor":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 3)
    # render assigns inner rect = (2, 1, 6, 1)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    discard b.handleEvent(pasteEvent("abc"))
    b.input.cursor = 0         # reset after paste for clean click test
    # click at screen (4, 1) → col 2 inside inner Input → cursor = rune 2
    check b.handleEvent(mouseEvent(4, 1, mbLeft, maPress))
    check b.cursor == 2

  test "mouse click on border (outside inner Input) ignored":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 3)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    # (0, 0) is the top-left border corner, outside inner Input rect
    check b.handleEvent(mouseEvent(0, 0, mbLeft, maPress)) == false

suite "<InputBox> via registry":
  test "registerInputBoxComponents":
    let reg = newRegistry()
    reg.registerInputBoxComponents()
    let root = parseDoc("""<InputBox border="" prompt="# 0"/>""")
    let c = reg.build(root)
    check c != nil
    check c of InputBox
    check InputBox(c).prompt == "# 0"

suite "<InputBox> — mixed-width passthrough":
  test "wide runes wrap inside multiline box":
    # inner rect = 10-4=6 wide, 5-2=3 tall. `你好` = 4 cells, fits on one
    # row; insert 3 more CJK runes to force wrap.
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 5)
    discard b.handleEvent(pasteEvent("\xE4\xBD\xA0\xE5\xA5\xBD\xE4\xBD\xA0\xE5\xA5\xBD"))
    # 你好你好 = 4 runes × 2 cells = 8 cells. At inner width=6: first 3
    # runes (6 cells) fit on row 0; 4th wraps to row 1.
    check b.text == "你好你好"
    check b.runes.len == 4

  test "click on wide rune positions cursor in inner Input correctly":
    let b = mk("""<InputBox border="" focused=""/>""")
    b.rect = rect(0, 0, 10, 3)  # inner = (2, 1, 6, 1)
    let rec = newRecorder()
    render(Component(b), newMockCtx(rec))
    discard b.handleEvent(pasteEvent("a\xE4\xBD\xA0b"))  # a你b
    b.input.cursor = 0
    # Inner rect starts at x=2. Click at screen x=3 = inner col 1 = `你`.
    check b.handleEvent(mouseEvent(3, 1, mbLeft, maPress))
    check b.cursor == 1        # rune index of 你
