import tui/[input, terms, events, text, runes, keys]
import os, strutils, terminal, unicode

proc checkState(widget: InputWidget, expectedLines: seq[string], step: string) =
  let curT = widget.buffer.curText
  echo "--- Checking State at ", step, " ---"
  echo "Current Text Block (idx=", widget.buffer.idx, "):"
  for i, line in curT:
    let s = $line
    echo "Line ", i, ": '", s, "'"
    if i < expectedLines.len:
      if s != expectedLines[i]:
        echo "FAIL: Expected '", expectedLines[i], "', got '", s, "'"
    else:
      echo "FAIL: Unexpected extra line"
  if curT.len < expectedLines.len:
    echo "FAIL: Missing lines"

proc main() =
  let header = newTString("Header")
  let ps = (tag: "ZEN", pmpt: ">", icons: @["*", ">"])
  var widget = newInputWidget(header, (sl: @[], ml: @[], ac: @[]), ps, mode = Silent, width = 20)
  widget.isFocused = true
  
  echo "Input '123456789'"
  discard widget.handleEvent(TuiEvent(kind: Key, str: "123456789"))
  # 123456789 (single line due to width calc)
  checkState(widget, @["123456789"], "Step 1")
  
  echo "Moving left twice"
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: Left))
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: Left))
  
  echo "Deleting '7'"
  discard widget.handleEvent(TuiEvent(kind: Key, str: $BACKSPACE))
  checkState(widget, @["12345689"], "Step 2")

  echo "\n--- Step 3: Merge blocks via Backspace ---"
  widget.buffer = newTexts(widget.buffer.width)
  discard widget.handleEvent(TuiEvent(kind: Key, str: "AAA"))
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: AltEnter))
  discard widget.handleEvent(TuiEvent(kind: Key, str: "BBB"))
  # Move to beginning of second block
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: Left))
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: Left))
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: Left))
  # Now at beginning of "BBB" (idx=1, ln=0, rs=3)
  echo "Pos before backspace: idx=", widget.buffer.idx, " ln=", widget.buffer.curText.ln, " rs=", widget.buffer.curText.rs
  
  discard widget.handleEvent(TuiEvent(kind: Key, str: $BACKSPACE))
  # Should merge Up. Resulting block: "AAABBB"
  checkState(widget, @["AAABBB"], "Step 3")
  
  echo "\n--- Finished ---"

main()
