import std/[unittest, unicode]
import tui/runtime
import ttml/parser
import tui/components/table
import mock_runtime

proc buildTable(xml: string): Table =
  let reg = newRegistry()
  reg.registerTableComponents()
  let root = parseDoc(xml)
  Table(reg.build(root))

suite "<Table> — parsing":
  test "columns from cols attr":
    let t = buildTable("""<Table cols="method,path,count"/>""")
    check t.columns == @["method", "path", "count"]
    check t.rowCount == 0

  test "cols with whitespace trimmed":
    let t = buildTable("""<Table cols=" a , b ,c "/>""")
    check t.columns == @["a", "b", "c"]

  test "empty cols drops empty entries":
    let t = buildTable("""<Table cols="a,,b"/>""")
    check t.columns == @["a", "b"]

  test "selected attr":
    let t = buildTable("""<Table cols="x" selected="2"/>""")
    check t.selected == 2

  test "focused attr":
    let t = buildTable("""<Table focused=""/>""")
    check t.focused

  test "no cols attr is valid":
    let t = buildTable("""<Table/>""")
    check t.columns.len == 0

suite "<Table> — runtime mutation":
  test "setRows":
    let t = buildTable("""<Table cols="a,b"/>""")
    t.setRows(@[@["1", "2"], @["3", "4"]])
    check t.rowCount == 2
    check t.rows[1] == @["3", "4"]

  test "appendRow":
    let t = buildTable("""<Table cols="a"/>""")
    t.appendRow(@["x"])
    t.appendRow(@["y"])
    check t.rowCount == 2
    check t.rows[0] == @["x"]

  test "clear":
    let t = buildTable("""<Table cols="a"/>""")
    t.appendRow(@["x"]); t.appendRow(@["y"])
    t.clear()
    check t.rowCount == 0

  test "setColumns":
    let t = buildTable("""<Table/>""")
    t.setColumns(@["a", "b", "c"])
    check t.colCount == 3

suite "<Table> — navigation":
  test "Down/Up moves selection":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    t.setRows(@[@["1"], @["2"], @["3"]])
    check t.handleEvent(keyEvent(kcDown))
    check t.selected == 1
    check t.handleEvent(keyEvent(kcUp))
    check t.selected == 0

  test "Down clamps at end":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    t.setRows(@[@["1"], @["2"]])
    discard t.handleEvent(keyEvent(kcDown))
    discard t.handleEvent(keyEvent(kcDown))
    check t.selected == 1

  test "Up clamps at 0":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    t.setRows(@[@["1"]])
    discard t.handleEvent(keyEvent(kcUp))
    check t.selected == 0

  test "Home / End":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    t.setRows(@[@["1"], @["2"], @["3"]])
    check t.handleEvent(keyEvent(kcEnd))
    check t.selected == 2
    check t.handleEvent(keyEvent(kcHome))
    check t.selected == 0

  test "unfocused swallows nothing":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["1"], @["2"]])
    check t.handleEvent(keyEvent(kcDown)) == false
    check t.selected == 0

  test "Enter not consumed":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    t.setRows(@[@["1"]])
    check t.handleEvent(keyEvent(kcEnter)) == false

  test "evFocus toggles focus":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["1"]])
    discard t.handleEvent(focusEvent(true))
    check t.focused
    discard t.handleEvent(focusEvent(false))
    check not t.focused

  test "empty table: nav no-op":
    let t = buildTable("""<Table focused="" cols="a"/>""")
    check t.handleEvent(keyEvent(kcDown)) == false

suite "<Table> — render":
  test "header row drawn":
    let t = buildTable("""<Table cols="a,b"/>""")
    t.setRows(@[@["1", "2"]])
    t.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var sawHeaderA, sawHeaderB = false
    for call in rec.calls:
      if call.op == doString:
        if call.text == "a" and call.style.bold: sawHeaderA = true
        if call.text == "b" and call.style.bold: sawHeaderB = true
    check sawHeaderA
    check sawHeaderB

  test "rule row drawn between header and data":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["x"]])
    t.rect = rect(0, 0, 5, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var sawRule = false
    for call in rec.calls:
      if call.op == doRune and call.rune == Rune(0x2500) and call.y == 1:
        sawRule = true
    check sawRule

  test "data rows drawn":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["x"], @["y"]])
    t.rect = rect(0, 0, 5, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var rowsDrawn = 0
    for call in rec.calls:
      if call.op == doString and (call.text == "x" or call.text == "y"):
        inc rowsDrawn
    check rowsDrawn == 2

  test "selected row has reverse style":
    let t = buildTable("""<Table focused="" cols="a" selected="0"/>""")
    t.setRows(@[@["x"], @["y"]])
    t.rect = rect(0, 0, 5, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var selReverse, unselReverse = false
    for call in rec.calls:
      if call.op == doString:
        if call.text == "x" and call.style.reverse: selReverse = true
        if call.text == "y" and call.style.reverse: unselReverse = true
    check selReverse
    check not unselReverse

  test "unfocused: no reverse on any row":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["x"]])
    t.rect = rect(0, 0, 5, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    for call in rec.calls:
      if call.op == doString and call.text == "x":
        check call.style.reverse == false

  test "clips to rect.h":
    let t = buildTable("""<Table cols="a"/>""")
    t.setRows(@[@["1"], @["2"], @["3"], @["4"], @["5"]])
    t.rect = rect(0, 0, 5, 4)  # header + rule + 2 data rows
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var dataRows = 0
    for call in rec.calls:
      if call.op == doString and call.text in ["1", "2", "3", "4", "5"]:
        inc dataRows
    check dataRows == 2

  test "long cell truncated to column width":
    let t = buildTable("""<Table cols="short"/>""")
    t.setRows(@[@["abcdefghij"]])
    t.rect = rect(0, 0, 5, 3)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    for call in rec.calls:
      if call.op == doString and call.text != "short":
        var n = 0
        for _ in call.text.runes: inc n
        check n <= 5

  test "no columns, no rows: no crash":
    let t = buildTable("""<Table/>""")
    t.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    check rec.calls.len == 0

  test "rows without columns still render":
    let t = buildTable("""<Table/>""")
    t.setRows(@[@["a", "b"]])
    t.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    render(Component(t), newMockCtx(rec))
    var sawA, sawB = false
    for call in rec.calls:
      if call.op == doString:
        if call.text == "a": sawA = true
        if call.text == "b": sawB = true
    check sawA
    check sawB

suite "<Table> via registry":
  test "registerTableComponents":
    let reg = newRegistry()
    reg.registerTableComponents()
    let root = parseDoc("""<Table cols="a,b"/>""")
    let c = reg.build(root)
    check c != nil
    check c of Table
    check Table(c).columns == @["a", "b"]
