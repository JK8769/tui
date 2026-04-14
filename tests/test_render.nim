import tui/[input, terms, events, text, runes, colors]
import os, strutils, terminal

# This script is for visual verification of the TUI rendering.
# It uses Cooked mode to show the output clearly in the terminal.

proc main() =
  let header = newTString(" TUI RENDER TEST ", fg = colorCyan())
  let footerSingle = newTString(" [Enter] Submit | [Esc][Esc] Clear ", fg = colorYellow())
  let footerMulti = newTString(" [Alt+Enter] New Line | [CTRL+S] Save ", fg = colorYellow())
  let footer = (sl: footerSingle, ml: footerMulti, ac: footerSingle)
  let ps = (tag: "ZEN", pmpt: "type here...", icons: @["☯", "▶"])
  
  # Test with a specific width
  let width: uint = 60
  var widget = newInputWidget(header, footer, ps, mode = Cooked, width = width)
  widget.isFocused = true
  
  echo "\n--- Rendering Single Line (Mixed Lang) ---"
  let mixedStr = "Hello 你好 Русский 123"
  discard widget.handleEvent(TuiEvent(kind: Key, str: mixedStr))
  # No need for manual drawInit as handleEvent does it or we can force redraw
  echo "Buffer Content:"
  echo $$widget.buffer
  
  echo "\n--- Rendering Multi-line (Wrapping) ---"
  # Clear and test wrapping
  widget.buffer = newTexts(widget.buffer.width)
  let longStr = "This is a long line that should wrap inside the 60-char widget with borders."
  discard widget.handleEvent(TuiEvent(kind: Key, str: longStr))
  echo "Buffer Content:"
  echo $$widget.buffer
  
  echo "\n--- Rendering Finished ---"

main()
