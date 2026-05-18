import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/input
import mock_runtime

proc mk(xml: string): Input = Input(newInput(parseDoc(xml)))

suite "<Input> — parsing":
  test "defaults":
    let i = mk("<Input/>")
    check i.runes.len == 0
    check i.cursor == 0
    check i.placeholder == ""
    check not i.focused
    check i.mask == Rune(0)
    check i.maxLen == 0

  test "value initializes buffer + cursor at end":
    let i = mk("""<Input value="hi"/>""")
    check i.text == "hi"
    check i.cursor == 2

  test "placeholder + mask + focused":
    let i = mk("""<Input placeholder="name…" mask="•" maxlen="20" focused=""/>""")
    check i.placeholder == "name\u2026"
    check i.mask == Rune(0x2022)
    check i.maxLen == 20
    check i.focused

suite "<Input> — editing":
  test "insert char at cursor":
    let i = mk("""<Input focused=""/>""")
    check i.handleEvent(charEvent(Rune('a')))
    check i.handleEvent(charEvent(Rune('b')))
    check i.text == "ab"
    check i.cursor == 2

  test "backspace removes left of cursor":
    let i = mk("""<Input value="abc" focused=""/>""")
    check i.handleEvent(keyEvent(kcBackspace))
    check i.text == "ab"
    check i.cursor == 2

  test "backspace at start is no-op":
    let i = mk("""<Input value="a" focused=""/>""")
    i.cursor = 0
    check i.handleEvent(keyEvent(kcBackspace))
    check i.text == "a"
    check i.cursor == 0

  test "delete removes at cursor":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.cursor = 1
    check i.handleEvent(keyEvent(kcDelete))
    check i.text == "ac"
    check i.cursor == 1

  test "delete at end is no-op":
    let i = mk("""<Input value="a" focused=""/>""")
    check i.handleEvent(keyEvent(kcDelete))
    check i.text == "a"
    check i.cursor == 1

  test "arrows move cursor":
    let i = mk("""<Input value="abc" focused=""/>""")
    check i.handleEvent(keyEvent(kcLeft))
    check i.cursor == 2
    check i.handleEvent(keyEvent(kcHome))
    check i.cursor == 0
    check i.handleEvent(keyEvent(kcRight))
    check i.cursor == 1
    check i.handleEvent(keyEvent(kcEnd))
    check i.cursor == 3

  test "cursor never leaves bounds":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.cursor = 0
    discard i.handleEvent(keyEvent(kcLeft))
    check i.cursor == 0
    i.cursor = 2
    discard i.handleEvent(keyEvent(kcRight))
    check i.cursor == 2

  test "maxlen stops inserts but swallows the key":
    let i = mk("""<Input value="ab" maxlen="2" focused=""/>""")
    check i.handleEvent(charEvent(Rune('c'))) == true
    check i.text == "ab"

  test "UTF-8 runes insert as single units":
    let i = mk("""<Input focused=""/>""")
    check i.handleEvent(charEvent(Rune(0x1F600)))  # 😀
    check i.runes.len == 1
    check i.cursor == 1

suite "<Input> — paste":
  test "paste inserts each rune":
    let i = mk("""<Input focused=""/>""")
    check i.handleEvent(pasteEvent("hi"))
    check i.text == "hi"
    check i.cursor == 2

  test "paste respects maxlen":
    let i = mk("""<Input maxlen="3" focused=""/>""")
    discard i.handleEvent(pasteEvent("abcdef"))
    check i.text == "abc"

suite "<Input> — focus":
  test "unfocused ignores keys":
    let i = mk("""<Input value="a"/>""")
    check i.handleEvent(charEvent(Rune('x'))) == false
    check i.text == "a"

  test "evFocus toggles state":
    let i = mk("""<Input/>""")
    discard i.handleEvent(focusEvent(true))
    check i.focused
    discard i.handleEvent(focusEvent(false))
    check not i.focused

  test "enter/tab/escape are not consumed":
    let i = mk("""<Input focused=""/>""")
    check i.handleEvent(keyEvent(kcEnter)) == false
    check i.handleEvent(keyEvent(kcTab)) == false
    check i.handleEvent(keyEvent(kcEscape)) == false

suite "<Input> — render":
  test "empty unfocused shows placeholder":
    let i = mk("""<Input placeholder="go"/>""")
    i.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # placeholder path uses drawString
    check rec.calls.len == 1
    check rec.calls[0].op == doString
    check rec.calls[0].text == "go"

  test "placeholder drawn italic (non-default style so diffing emits spaces)":
    let i = mk("""<Input placeholder="a b c"/>""")
    i.rect = rect(0, 0, 10, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check rec.calls.len == 1
    check rec.calls[0].op == doString
    check rec.calls[0].text == "a b c"
    check rec.calls[0].style.italic

  test "focused empty does not show placeholder":
    let i = mk("""<Input placeholder="go" focused=""/>""")
    i.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # 5 cells, all spaces, cursor at col 0 reversed
    check rec.calls.len == 5
    for c in rec.calls:
      check c.op == doRune

  test "cursor cell is reversed":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.cursor = 1
    i.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check rec.calls.len == 4
    # col 1 is cursor
    check rec.calls[1].style.reverse == true
    check rec.calls[0].style.reverse == false

  test "mask replaces runes":
    let i = mk("""<Input value="pw" mask="*" focused=""/>""")
    i.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check rec.calls[0].rune == Rune('*')
    check rec.calls[1].rune == Rune('*')

  test "horizontal scroll keeps cursor in view":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.cursor = 6
    i.rect = rect(0, 0, 3, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # width 3, cursor at rune 6 -> scroll = 4 -> visible: "ef" + cursor cell
    check rec.calls[0].rune == Rune('e')
    check rec.calls[1].rune == Rune('f')
    check rec.calls[2].rune == Rune(' ')
    check rec.calls[2].style.reverse == true

suite "<Input> — multiline editing (rect.h > 1)":
  test "Enter inserts '\\n' and is consumed":
    let i = mk("""<Input focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    check i.handleEvent(charEvent(Rune('a')))
    check i.handleEvent(keyEvent(kcEnter))
    check i.handleEvent(charEvent(Rune('b')))
    check i.text == "a\nb"
    check i.cursor == 3

  test "Enter NOT consumed when single-line":
    let i = mk("""<Input focused=""/>""")
    i.rect = rect(0, 0, 10, 1)
    check i.handleEvent(keyEvent(kcEnter)) == false

  test "Down moves cursor to next row, Up goes back":
    let i = mk("""<Input value="ab&#10;cd" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 1               # between 'a' and 'b' on row 0
    check i.handleEvent(keyEvent(kcDown))
    check i.cursor == 4        # between 'c' and 'd' on row 1
    check i.handleEvent(keyEvent(kcUp))
    check i.cursor == 1

  test "Up at first row is a no-op that still consumes":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 1
    check i.handleEvent(keyEvent(kcUp))
    check i.cursor == 1

  test "Down past last row is a no-op":
    let i = mk("""<Input value="ab&#10;cd" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 4
    check i.handleEvent(keyEvent(kcDown))
    check i.cursor == 4

  test "Down clamps to shorter row length":
    let i = mk("""<Input value="abcd&#10;x" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 3               # column 3 on row 0
    check i.handleEvent(keyEvent(kcDown))
    check i.cursor == 6        # end of row 1 ("x" is 1 char)

  test "Home / End jump within the current visual row":
    let i = mk("""<Input value="abc&#10;defg" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 5               # row 1, col 1
    check i.handleEvent(keyEvent(kcHome))
    check i.cursor == 4        # start of row 1
    check i.handleEvent(keyEvent(kcEnd))
    check i.cursor == 8        # end of row 1

suite "<Input> — soft wrap (rect.h > 1)":
  test "wrap splits long line at width boundary":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.rect = rect(0, 0, 3, 3)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # row 0 = "abc", row 1 = "def", row 2 = blanks
    check rec.calls[0].rune == Rune('a')
    check rec.calls[0].y == 0
    check rec.calls[3].rune == Rune('d')
    check rec.calls[3].y == 1
    check rec.calls[6].rune == Rune(' ')
    check rec.calls[6].y == 2

  test "hard '\\n' creates a new row, rest of row is blank-filled":
    let i = mk("""<Input value="a&#10;b" focused=""/>""")
    i.rect = rect(0, 0, 4, 2)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # row 0: 'a' then 3 blanks (no trailing '\n' painted)
    check rec.calls[0].rune == Rune('a')
    check rec.calls[1].rune == Rune(' ')
    # row 1: 'b' then 3 blanks
    check rec.calls[4].rune == Rune('b')

  test "vertical scroll keeps cursor row in view":
    let i = mk("""<Input value="1&#10;2&#10;3&#10;4&#10;5" focused=""/>""")
    i.rect = rect(0, 0, 3, 2)
    i.cursor = 8               # end of row 4 ("5")
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check i.scrollY == 3       # rows 3 ("4") and 4 ("5") visible
    check rec.calls[0].rune == Rune('4')
    check rec.calls[3].rune == Rune('5')

  test "cursor rendered at wrap boundary on next visual row":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(0, 0, 3, 2)
    i.cursor = 3               # at wrap point (end of row 0)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # row 1 col 0: blank cell rendered reversed (cursor)
    check rec.calls[3].y == 1
    check rec.calls[3].style.reverse == true

suite "<Input> — mouse click":
  test "click inside single-line positions cursor at visual col":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.rect = rect(0, 0, 6, 1)
    i.cursor = 0
    check i.handleEvent(mouseEvent(3, 0, mbLeft, maPress))
    check i.cursor == 3

  test "click past end clamps to runes.len":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.rect = rect(0, 0, 6, 1)
    check i.handleEvent(mouseEvent(5, 0, mbLeft, maPress))
    check i.cursor == 2

  test "click respects horizontal scroll":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.rect = rect(0, 0, 3, 1)
    i.cursor = 6               # forces scroll = 4; visible: "ef "
    check i.handleEvent(mouseEvent(1, 0, mbLeft, maPress))
    check i.cursor == 5        # scroll (4) + col (1) = rune 5 ('f')

  test "click in multiline positions cursor by (row, col)":
    let i = mk("""<Input value="abc&#10;defg" focused=""/>""")
    i.rect = rect(0, 0, 5, 3)
    check i.handleEvent(mouseEvent(2, 1, mbLeft, maPress))
    check i.cursor == 6        # row 1 start = 4; col 2 -> 4 + 2 = 6 ('f')

  test "click on wrap-row uses visual row, not rune count":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.rect = rect(0, 0, 3, 3)
    check i.handleEvent(mouseEvent(1, 1, mbLeft, maPress))
    check i.cursor == 4        # row 1 start = 3; col 1 -> rune 4 ('e')

  test "click outside rect is ignored":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(2, 2, 3, 1)
    i.cursor = 0
    check i.handleEvent(mouseEvent(0, 0, mbLeft, maPress)) == false
    check i.cursor == 0

  test "non-left button click is ignored":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(0, 0, 3, 1)
    check i.handleEvent(mouseEvent(1, 0, mbRight, maPress)) == false

  test "mouse release is not consumed":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(0, 0, 3, 1)
    check i.handleEvent(mouseEvent(1, 0, mbLeft, maRelease)) == false

  test "click works even when unfocused (cursor moves, no focus change)":
    let i = mk("""<Input value="abc"/>""")
    i.rect = rect(0, 0, 3, 1)
    i.cursor = 0
    check i.handleEvent(mouseEvent(2, 0, mbLeft, maPress))
    check i.cursor == 2
    check not i.focused

suite "<Input> — mouse wheel (multi-line)":
  # 6 rows of 1 char each, viewport=3 rows → scrollY ranges [0..3].
  proc mkLong(): Input =
    let i = mk("""<Input value="1&#10;2&#10;3&#10;4&#10;5&#10;6" focused=""/>""")
    i.rect = rect(0, 0, 3, 3)
    i.cursor = 11           # at end of row 5 ("6") — forces scrollY=3 initially
    discard i.ensureRows()  # populate row cache so handleEvent has fresh layout
    i

  test "wheel-up inside rect scrolls viewport up by ScrollWheelStep":
    let i = mkLong()
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check i.scrollY == 3                              # tail-snapped on render
    check i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress))
    check i.scrollY == 0                              # 3 - ScrollWheelStep(3)

  test "wheel-up moves cursor into the new viewport (no auto-snap-back)":
    let i = mkLong()
    render(Component(i), newMockCtx(newRecorder()))
    check i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress))
    check i.scrollY == 0
    # Sanity-check the cursor is now in the new viewport by rendering again
    # and verifying scrollY didn't get snapped back to 3.
    render(Component(i), newMockCtx(newRecorder()))
    check i.scrollY == 0

  test "wheel-down inside rect scrolls viewport down":
    let i = mkLong()
    render(Component(i), newMockCtx(newRecorder()))
    # Pre-condition: wheel up first so we have room to scroll back down.
    discard i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress))
    check i.scrollY == 0
    check i.handleEvent(mouseEvent(1, 1, mbWheelDown, maPress))
    check i.scrollY == 3                              # 0 + ScrollWheelStep

  test "wheel-up at top is a no-op (returns false)":
    let i = mkLong()
    render(Component(i), newMockCtx(newRecorder()))
    discard i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress))
    check i.scrollY == 0
    check i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress)) == false
    check i.scrollY == 0

  test "wheel-down at bottom is a no-op":
    let i = mkLong()
    render(Component(i), newMockCtx(newRecorder()))
    check i.scrollY == 3                              # already at bottom
    check i.handleEvent(mouseEvent(1, 1, mbWheelDown, maPress)) == false
    check i.scrollY == 3

  test "single-line Input ignores wheel events":
    let i = mk("""<Input value="abcdef" focused=""/>""")
    i.rect = rect(0, 0, 3, 1)
    check i.handleEvent(mouseEvent(1, 0, mbWheelUp, maPress)) == false

  test "wheel outside rect is ignored":
    let i = mkLong()
    i.rect = rect(5, 5, 3, 3)
    render(Component(i), newMockCtx(newRecorder()))
    check i.handleEvent(mouseEvent(0, 0, mbWheelUp, maPress)) == false

  test "wheel does not require focus (host owns focus routing)":
    let i = mk("""<Input value="1&#10;2&#10;3&#10;4&#10;5&#10;6"/>""")
    i.rect = rect(0, 0, 3, 3)
    i.cursor = 11
    render(Component(i), newMockCtx(newRecorder()))
    check not i.focused
    check i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress))
    check i.scrollY == 0

  test "buffer shorter than viewport: wheel is a no-op":
    let i = mk("""<Input value="hi" focused=""/>""")
    i.rect = rect(0, 0, 5, 3)
    check i.handleEvent(mouseEvent(1, 1, mbWheelUp, maPress)) == false
    check i.handleEvent(mouseEvent(1, 1, mbWheelDown, maPress)) == false

suite "<Input> via registry":
  test "registerInputComponents":
    let reg = newRegistry()
    reg.registerInputComponents()
    let root = parseDoc("""<Input value="x"/>""")
    let c = reg.build(root)
    check c != nil
    check c of Input

suite "<Input> — mixed-width (CJK / emoji)":
  # `你` + `好` are 2 cells each. `a` + `b` are 1. `😀` is 2.
  # Input stores runes, lays out by cells.

  test "wrap breaks before a wide rune that would overflow":
    # `a你b` = 1 + 2 + 1 = 4 cells. At width=3, `a` fits (1 cell), `你`
    # would push to 3 cells — exactly width=3 — so it fits too. Then `b`
    # at cells=3+1=4 > 3 triggers wrap.
    let i = mk("""<Input value="a&#20320;b" focused=""/>""")
    i.rect = rect(0, 0, 3, 3)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # Row 0: a 你 . → col 0 = 'a', col 1 = '你', col 2 skipped (wide rune
    # continuation → NOT redrawn; we pad nothing). Let's verify col 1 is 你.
    var sawYou = false
    for c in rec.calls:
      if c.op == doRune and c.x == 1 and c.y == 0 and c.rune == Rune(0x4F60):
        sawYou = true
    check sawYou
    # Row 1 starts with 'b' at col 0.
    var sawB = false
    for c in rec.calls:
      if c.op == doRune and c.x == 0 and c.y == 1 and c.rune == Rune('b'):
        sawB = true
    check sawB

  test "two CJK runes (4 cells) wrap at width=3":
    # `你好` = 4 cells. At width=3: `你` fits (2 cells), adding `好` →
    # cells=4 > 3 ⇒ wrap before `好`.
    let i = mk("""<Input value="&#20320;&#22909;" focused=""/>""")
    i.rect = rect(0, 0, 3, 3)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # Row 0: '你' at col 0 (spans col 0-1 visually), col 2 = blank.
    # Row 1: '好' at col 0.
    var row0Ni, row1Hao = false
    for c in rec.calls:
      if c.op == doRune and c.x == 0 and c.y == 0 and c.rune == Rune(0x4F60):
        row0Ni = true
      if c.op == doRune and c.x == 0 and c.y == 1 and c.rune == Rune(0x597D):
        row1Hao = true
    check row0Ni
    check row1Hao

  test "wide rune never split across a wrap boundary":
    # `a你` = 3 cells. At width=2: `a` fits, `你` would overflow, wrap
    # before `你`. `你` goes entirely on row 1 — NOT half on row 0, half
    # on row 1.
    let i = mk("""<Input value="a&#20320;" focused=""/>""")
    i.rect = rect(0, 0, 2, 3)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    var row0A, row1Ni = false
    for c in rec.calls:
      if c.op == doRune and c.x == 0 and c.y == 0 and c.rune == Rune('a'):
        row0A = true
      if c.op == doRune and c.x == 0 and c.y == 1 and c.rune == Rune(0x4F60):
        row1Ni = true
    check row0A
    check row1Ni

  test "single-line: wide rune renders without overwriting next cell":
    # `你b` in rect.w=4. Col 0 = '你' (spans 0-1 visually); col 2 = 'b';
    # col 3 = ' '. We never drawRune at col 1 — that's the wide rune's
    # continuation cell, owned by `你` at col 0.
    let i = mk("""<Input value="&#20320;b" focused=""/>""")
    i.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # Collect what was drawn at each column.
    var colRune: array[4, Rune]
    for j in 0 ..< 4: colRune[j] = Rune(0)
    for c in rec.calls:
      if c.op == doRune: colRune[c.x] = c.rune
    check colRune[0] == Rune(0x4F60)   # 你
    check colRune[1] == Rune(0)        # continuation cell NOT drawn
    check colRune[2] == Rune('b')
    check colRune[3] == Rune(' ')

  test "cursor-after-wide-rune lands on the correct cell column":
    # `你b`, cursor=1 (between 你 and b). cursorCol should be 2 cells
    # (past 你), NOT 1 rune-index.
    let i = mk("""<Input value="&#20320;b" focused=""/>""")
    i.cursor = 1
    i.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # `b` drawn at col 2, reversed (cursor is on it because cursor=1
    # means "before rune 1 = before b", rendered as reverse on b's cell).
    var bReversed = false
    for c in rec.calls:
      if c.op == doRune and c.x == 2 and c.rune == Rune('b'):
        bReversed = c.style.reverse
    check bReversed

  test "cursor-on-wide-rune reverses the wide rune itself":
    # cursor=0 on `你b` — cursor lives on rune 0 (`你`). The wide rune is
    # drawn reversed at col 0. Its continuation cell (col 1) is NOT
    # drawn by us; the terminal naturally extends the reverse over it.
    let i = mk("""<Input value="&#20320;b" focused=""/>""")
    i.cursor = 0
    i.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    var niReversed = false
    for c in rec.calls:
      if c.op == doRune and c.x == 0 and c.rune == Rune(0x4F60):
        niReversed = c.style.reverse
    check niReversed

  test "click past wide rune: cell 2 lands on `b` (next rune)":
    # `a你b` → a at col 0, 你 at cols 1-2, b at col 3.
    # Click col 3 → cursor on b (rune 2).
    let i = mk("""<Input value="a&#20320;b" focused=""/>""")
    i.rect = rect(0, 0, 5, 1)
    i.cursor = 0
    check i.handleEvent(mouseEvent(3, 0, mbLeft, maPress))
    check i.cursor == 2       # b

  test "click inside wide rune's span lands on the wide rune":
    # Click col 1 or col 2 (你's cells) → cursor on 你 (rune 1). User's
    # click anywhere on the glyph selects the glyph.
    let i = mk("""<Input value="a&#20320;b" focused=""/>""")
    i.rect = rect(0, 0, 5, 1)
    i.cursor = 0
    check i.handleEvent(mouseEvent(1, 0, mbLeft, maPress))
    check i.cursor == 1
    i.cursor = 0
    check i.handleEvent(mouseEvent(2, 0, mbLeft, maPress))
    check i.cursor == 1

  test "arrow Right advances cursor by whole rune (not half)":
    # cursor=0 → Right → cursor=1 (past 你, not mid-glyph). Mattering
    # only because cursor is rune-indexed; if it were cell-indexed
    # Left/Right could land at col 1 (mid-你). Confirms the contract.
    let i = mk("""<Input value="&#20320;&#22909;" focused=""/>""")
    i.cursor = 0
    check i.handleEvent(keyEvent(kcRight))
    check i.cursor == 1       # past 你
    check i.handleEvent(keyEvent(kcRight))
    check i.cursor == 2       # past 好
    check i.handleEvent(keyEvent(kcLeft))
    check i.cursor == 1       # back to between

  test "Down preserves visual column across mixed-width rows":
    # Row 0: `你好` (4 cells, 2 runes). Row 1: `abcd` (4 cells, 4 runes).
    # Cursor at end of row 0 (rune 2, col 4). Down should land at col 4
    # on row 1 — rune 6 (end of abcd).
    let i = mk("""<Input value="&#20320;&#22909;&#10;abcd" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 2              # end of 你好
    check i.handleEvent(keyEvent(kcDown))
    check i.cursor == 7       # \n is rune 2, 'a'=3, 'b'=4, 'c'=5, 'd'=6,
                              # end = 7

  test "Up from short ASCII row lands at mid-glyph → snaps to rune start":
    # Row 0: `你好` (col 4 max). Row 1: `abc` (col 3 max).
    # Cursor at end of row 1 (rune 6, col 3). Up → target col 3 on row 0.
    # Col 3 falls inside `好` (cols 2-3). We snap to the rune whose start
    # is at or past col 3 → that's the rune AFTER `好` = end of runes in
    # row 0 = rune 2 (\n position, same as row.stop=2).
    # Because we clamp col to row.cells (min(3, 4)=3), runeAtCell looks
    # for the rune at cell 3. `你` starts at cell 0, `好` at cell 2 (cells
    # after `你`). cells + 2 > 3 ⇒ return 1 (`好`). So cursor = 1.
    let i = mk("""<Input value="&#20320;&#22909;&#10;abc" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 6              # end of "abc"
    check i.handleEvent(keyEvent(kcUp))
    check i.cursor == 1       # lands on 好 (nearest rune start at/past col 3)

  test "zero-width variation selector doesn't shift cursor column":
    # Buffer: `a` + FE0F + `b`. FE0F has cellWidth=0. `a` = 1 cell, `b` = 1.
    # cellsBetween(runes, 0, 3) = 1 (a) + 0 (FE0F) + 1 (b) = 2.
    # If I place cursor at 3 (end), cursorCol = 2.
    let i = mk("""<Input focused=""/>""")
    i.runes = @[Rune('a'), Rune(0xFE0F), Rune('b')]
    i.cursor = 3
    i.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    # Expected: col 0 = a, col 1 = b (overlay FE0F also painted there,
    # last write wins — it's the FE0F), col 2 = cursor cell.
    var cursorAt2 = false
    for c in rec.calls:
      if c.op == doRune and c.x == 2 and c.style.reverse:
        cursorAt2 = true
    check cursorAt2

suite "<Input> — row-layout cache":
  test "new Input starts with dirty cache":
    let i = mk("<Input/>")
    check i.rowsDirty

  test "ensureRows builds cache and clears dirty flag":
    let i = mk("""<Input value="abc"/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    check i.rowsCache.len >= 1
    check i.rowsCacheWidth == 10

  test "render populates the cache (multi-line)":
    let i = mk("""<Input value="ab"/>""")
    i.rect = rect(0, 0, 10, 3)
    let rec = newRecorder()
    render(Component(i), newMockCtx(rec))
    check not i.rowsDirty
    check i.rowsCacheWidth == 10

  test "char insert marks cache dirty":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(charEvent(Rune('c')))
    check i.rowsDirty

  test "backspace marks cache dirty":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(keyEvent(kcBackspace))
    check i.rowsDirty

  test "backspace at start does NOT mark dirty (no mutation)":
    let i = mk("""<Input focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 0
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(keyEvent(kcBackspace))
    check not i.rowsDirty

  test "delete at end does NOT mark dirty (no mutation)":
    let i = mk("""<Input value="a" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    i.cursor = 1
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(keyEvent(kcDelete))
    check not i.rowsDirty

  test "enter in multiline marks cache dirty":
    let i = mk("""<Input value="ab" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(keyEvent(kcEnter))
    check i.rowsDirty

  test "paste marks cache dirty":
    let i = mk("""<Input focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(pasteEvent("xyz"))
    check i.rowsDirty

  test "empty paste does NOT mark dirty":
    let i = mk("""<Input focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(pasteEvent(""))
    check not i.rowsDirty

  test "arrow keys do NOT mark dirty (cursor-only change)":
    let i = mk("""<Input value="abc" focused=""/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    discard i.handleEvent(keyEvent(kcLeft))
    discard i.handleEvent(keyEvent(kcRight))
    discard i.handleEvent(keyEvent(kcHome))
    discard i.handleEvent(keyEvent(kcEnd))
    check not i.rowsDirty

  test "width change triggers rebuild even when not dirty":
    # 7 runes avoids exact-fill; keeps row count predictable.
    let i = mk("""<Input value="abcdefg"/>""")
    i.rect = rect(0, 0, 4, 3)
    let rows1 = i.ensureRows()
    check rows1.len == 2               # abcd | efg
    check i.rowsCacheWidth == 4
    # Shrink width; cache is NOT dirty but width differs → rebuild.
    i.rect = rect(0, 0, 2, 3)
    let rows2 = i.ensureRows()
    check rows2.len == 4               # ab | cd | ef | g
    check i.rowsCacheWidth == 2

  test "invalidateRows sets the dirty flag":
    let i = mk("""<Input value="a"/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    check not i.rowsDirty
    # Host mutates runes directly.
    i.runes.add Rune('b')
    i.invalidateRows()
    check i.rowsDirty
    discard i.ensureRows()
    check not i.rowsDirty

  test "ensureRows is idempotent between edits":
    let i = mk("""<Input value="hello"/>""")
    i.rect = rect(0, 0, 10, 3)
    discard i.ensureRows()
    let rowsLen1 = i.rowsCache.len
    # Second call returns the cached layout with identical length — no rebuild.
    discard i.ensureRows()
    check i.rowsCache.len == rowsLen1
    check not i.rowsDirty
