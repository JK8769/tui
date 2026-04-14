import unittest
import unicode
import tui/[input, events, terms, runes, text]

var testInput: string
var testPos: int

let mockRead: ReadProc = proc(c: var char): int {.gcsafe, raises: [].} =
  {.cast(gcsafe).}:
    if testPos < testInput.len:
      c = testInput[testPos]
      testPos.inc
      return 1
    else:
      return 0

suite "Bracketed Paste Tests":

  test "getPaste reads payload until PasteEnd":
    testInput = "Hello World" & '\e' & "[201~"
    testPos = 0
    
    let result = getPaste(mockRead)
    check ($result) == "Hello World"

  test "InputWidget handles PasteBegin event":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    
    testInput = "Pasted Text" & '\e' & "[201~"
    testPos = 0
        
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 100, readProc = mockRead)
    widget.isFocused = true
    
    # Simulate PasteBegin escape sequence
    let ev = TuiEvent(kind: Esc, esq: PasteBegin)
    discard widget.handleEvent(ev)
    
    let content = ($$widget.buffer).strip()
    check content == "Pasted Text"

  test "Bracketed Paste with UTF-8 payload":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    
    let utf8Payload = "你好"
    testInput = utf8Payload & '\e' & "[201~"
    testPos = 0
        
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 100, readProc = mockRead)
    widget.isFocused = true
    
    let ev = TuiEvent(kind: Esc, esq: PasteBegin)
    discard widget.handleEvent(ev)
    
    let content = ($$widget.buffer).strip()
    check content == utf8Payload
