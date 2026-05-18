import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/list
import mock_runtime

proc buildList(xml: string): List =
  let reg = newRegistry()
  reg.registerListComponents()
  let root = parseDoc(xml)
  List(reg.build(root))

suite "<List> / <ListItem> — parsing":
  test "list with items":
    let l = buildList("""
      <List>
        <ListItem>Alpha</ListItem>
        <ListItem>Beta</ListItem>
      </List>
    """)
    check l.itemCount == 2
    check ListItem(l.children[0]).label == "Alpha"
    check ListItem(l.children[1]).label == "Beta"

  test "item icon resolves":
    let l = buildList("""
      <List>
        <ListItem icon="folder">Docs</ListItem>
      </List>
    """)
    check ListItem(l.children[0]).iconGlyph == Rune(0x1F4C1)

  test "disabled flag":
    let l = buildList("""
      <List>
        <ListItem>ok</ListItem>
        <ListItem disabled="">no</ListItem>
      </List>
    """)
    check not ListItem(l.children[0]).disabled
    check ListItem(l.children[1]).disabled

  test "selected attr":
    let l = buildList("""<List selected="2"><ListItem>a</ListItem><ListItem>b</ListItem><ListItem>c</ListItem></List>""")
    check l.selected == 2

  test "focused attr":
    let l = buildList("""<List focused=""><ListItem>a</ListItem></List>""")
    check l.focused

suite "<List> — navigation":
  test "Down moves selection forward":
    let l = buildList("""<List focused=""><ListItem>a</ListItem><ListItem>b</ListItem></List>""")
    check l.handleEvent(keyEvent(kcDown))
    check l.selected == 1

  test "Up moves selection backward":
    let l = buildList("""<List focused="" selected="1"><ListItem>a</ListItem><ListItem>b</ListItem></List>""")
    check l.handleEvent(keyEvent(kcUp))
    check l.selected == 0

  test "Down clamps at end":
    let l = buildList("""<List focused=""><ListItem>a</ListItem><ListItem>b</ListItem></List>""")
    discard l.handleEvent(keyEvent(kcDown))
    discard l.handleEvent(keyEvent(kcDown))
    check l.selected == 1

  test "Up clamps at 0":
    let l = buildList("""<List focused=""><ListItem>a</ListItem></List>""")
    discard l.handleEvent(keyEvent(kcUp))
    check l.selected == 0

  test "Home / End":
    let l = buildList("""<List focused=""><ListItem>a</ListItem><ListItem>b</ListItem><ListItem>c</ListItem></List>""")
    check l.handleEvent(keyEvent(kcEnd))
    check l.selected == 2
    check l.handleEvent(keyEvent(kcHome))
    check l.selected == 0

  test "PageDown / PageUp step by rect.h":
    let l = buildList("""
      <List focused="">
        <ListItem>a</ListItem><ListItem>b</ListItem><ListItem>c</ListItem>
        <ListItem>d</ListItem><ListItem>e</ListItem>
      </List>
    """)
    l.rect = rect(0, 0, 10, 2)
    check l.handleEvent(keyEvent(kcPageDown))
    check l.selected == 2
    check l.handleEvent(keyEvent(kcPageDown))
    check l.selected == 4
    check l.handleEvent(keyEvent(kcPageUp))
    check l.selected == 2

  test "unfocused swallows nothing":
    let l = buildList("""<List><ListItem>a</ListItem><ListItem>b</ListItem></List>""")
    check l.handleEvent(keyEvent(kcDown)) == false
    check l.selected == 0

  test "evFocus toggles focus":
    let l = buildList("""<List><ListItem>a</ListItem></List>""")
    discard l.handleEvent(focusEvent(true))
    check l.focused
    discard l.handleEvent(focusEvent(false))
    check not l.focused

  test "Enter not consumed":
    let l = buildList("""<List focused=""><ListItem>a</ListItem></List>""")
    check l.handleEvent(keyEvent(kcEnter)) == false

suite "<List> — render":
  test "renders one row per item":
    let l = buildList("""<List focused=""><ListItem>ab</ListItem><ListItem>cd</ListItem></List>""")
    l.rect = rect(0, 0, 5, 2)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    # per row: 5 space fills (drawRune) + 1 label drawString = 12 total
    var drawStrings = 0
    for call in rec.calls:
      if call.op == doString: inc drawStrings
    check drawStrings == 2

  test "selected row has reverse style":
    let l = buildList("""<List focused="" selected="0"><ListItem>ab</ListItem><ListItem>cd</ListItem></List>""")
    l.rect = rect(0, 0, 5, 2)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    var selReverse, unselReverse = false
    for call in rec.calls:
      if call.op == doString:
        if call.text == "ab" and call.style.reverse: selReverse = true
        if call.text == "cd" and call.style.reverse: unselReverse = true
    check selReverse
    check not unselReverse

  test "unfocused has no inverted row":
    let l = buildList("""<List selected="0"><ListItem>ab</ListItem></List>""")
    l.rect = rect(0, 0, 5, 1)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    for call in rec.calls:
      if call.op == doString and call.text == "ab":
        check call.style.reverse == false

  test "icon rendered as leading rune":
    let l = buildList("""<List><ListItem icon="star">Hi</ListItem></List>""")
    l.rect = rect(0, 0, 10, 1)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    var hasStar = false
    for call in rec.calls:
      if call.op == doRune and call.rune == Rune(0x2605) and call.x == 0:
        hasStar = true
    check hasStar

  test "clips to rect.h":
    let l = buildList("""
      <List>
        <ListItem>a</ListItem><ListItem>b</ListItem><ListItem>c</ListItem>
      </List>
    """)
    l.rect = rect(0, 0, 4, 2)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    # With rect.h == 2, only 2 rows render; each has a drawString for label.
    var strings = 0
    for call in rec.calls:
      if call.op == doString: inc strings
    check strings == 2

  test "long label truncated to fit":
    let l = buildList("""<List><ListItem>abcdefghij</ListItem></List>""")
    l.rect = rect(0, 0, 4, 1)
    let rec = newRecorder()
    render(Component(l), newMockCtx(rec))
    for call in rec.calls:
      if call.op == doString:
        var n = 0
        for _ in call.text.runes: inc n
        check n <= 4

suite "<List> via registry":
  test "registerListComponents":
    let reg = newRegistry()
    reg.registerListComponents()
    let root = parseDoc("""<List><ListItem>a</ListItem></List>""")
    let c = reg.build(root)
    check c != nil
    check c of List
    check c.children.len == 1
    check c.children[0] of ListItem
