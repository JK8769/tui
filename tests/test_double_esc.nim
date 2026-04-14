import tui/[input, terms, events, text, runes, keys]
import os, strutils, terminal, unicode

proc checkState(widget: InputWidget, expectedEmpty: bool, step: string) =
  echo "--- Checking State at ", step, " ---"
  if widget.isEmpty == expectedEmpty:
    echo "SUCCESS: isEmpty is ", expectedEmpty
  else:
    echo "FAIL: isEmpty is ", widget.isEmpty, " but expected ", expectedEmpty

proc main() =
  let header = newTString("Header")
  let ps = (tag: "ZEN", pmpt: ">", icons: @["*", ">"])
  var widget = newInputWidget(header, (sl: @[], ml: @[], ac: @[]), ps, mode = Silent, width = 20)
  
  echo "Input 'test'"
  discard widget.handleEvent(TuiEvent(kind: Key, str: "test"))
  checkState(widget, false, "Initial")
  
  echo "Double ESC (Fast - DoubleEsc event)"
  # This simulates what readEscSeq would return if two ESCs are very close
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: DoubleEsc))
  checkState(widget, true, "After DoubleEsc")

  echo "\nInput 'test2'"
  discard widget.handleEvent(TuiEvent(kind: Key, str: "test2"))
  checkState(widget, false, "Before slow double ESC")

  echo "Two sequential EscKey events (within 300ms)"
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: EscKey))
  sleep(50)
  discard widget.handleEvent(TuiEvent(kind: Esc, esq: EscKey))
  checkState(widget, true, "After sequential EscKey")

  echo "\n--- Finished ---"

main()
