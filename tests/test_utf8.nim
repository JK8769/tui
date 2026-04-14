import unittest
import strutils
import tui/[input, events, text, runes, terms, keys]

suite "InputWidget Tests":

  test "InputWidget handles UTF-8 multi-byte characters":
    # Initialize widget with fixed width to avoid getTermSize() dependency
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    
    # Use fixed width of 100
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 100)
    widget.isFocused = true
    
    # Simulate receiving a full UTF-8 string event (as assembled by inputWorker)
    let utf8Str = "你好"
    let ev = TuiEvent(kind: Key, str: utf8Str)
    
    # Process event
    # Output will be mixed with test output due to rendering, but that's expected for this integration test
    discard widget.handleEvent(ev)
    
    # Check buffer content
    let content = ($$widget.buffer).strip()
    check content == utf8Str
    
  test "InputWidget handles mixed ASCII and UTF-8":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 100)
    widget.isFocused = true
    
    let str1 = "Hello "
    let str2 = "世界"
    
    discard widget.handleEvent(TuiEvent(kind: Key, str: str1))
    discard widget.handleEvent(TuiEvent(kind: Key, str: str2))
    
    let content = ($$widget.buffer).strip()
    check content == "Hello 世界"

  test "InputWidget handles multi-line mixed language input":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 100)
    widget.isFocused = true

    # ENTER is \r, which splits lines in Texts
    let inputStr = "English text" & ENTER & "中文测试" & ENTER & "Русский текст"
    discard widget.handleEvent(TuiEvent(kind: Key, str: inputStr))

    let content = ($$widget.buffer)
    # $$ adds \n after each line
    # $$ adds \n after each line, but apparently not the last one in this implementation?
    # Or $$ logic changed. Debug output shows no trailing newline.
    let expected = "English text\n中文测试\nРусский текст"
    check content == expected

  test "InputWidget handles wrapping for long mixed text":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 15, dynWidth = false) 
    widget.isFocused = true 
    
    # Extra width is 13 (mx:6+3, px:1+1, BWIDTH:1*2). 
    # Buffer width will be 15 - 13 = 2.
    
    # "Hello 你好" (8+2=10)
    # " World is big" (13)
    # Total "Hello 你好 World is big" = 10 + 13 = 23.
    # 23 > 2, so wrapping MUST occur.
    
    let inputStr = "Hello 你好 World is big"
    discard widget.handleEvent(TuiEvent(kind: Key, str: inputStr))
    
    let content = ($$widget.buffer)
    
    # The wrap point depends on exact width. 
    # "Hello 你好 " is width 11.
    # "World is big" is width 12.
    # Both should fit in 17 individually.
    # We just want to check it wrapped (contains at least one newline).
    check content.contains("\n")
    check content.strip().replace("\n", "") == inputStr.replace("\n", "")

  test "InputWidget handles wrapping for very long mixed text (width > 100)":
    let header = newTString("header")
    let footer = (sl: newTString("footer"), ml: newTString("footer"), ac: newTString("footer"))
    let ps = (tag: "#", pmpt: ">", icons: @["icon"])
    var widget = newInputWidget(header, footer, ps, mode = Silent, width = 120) 
    widget.isFocused = true 
    
    # Extra width is 13. Buffer width = 120 - 13 = 107.
    # We need a string longer than 107.
    let longStr = "This is a long English sentence that should eventually wrap. " &
                  "这也是一段很长的中文句子，用于测试在超过一百个字符宽度时的自动换行功能是否正常工作。" &
                  "Это длинное предложение на русском языке для проверки автоматического переноса строк при большой ширине виджета."
    
    discard widget.handleEvent(TuiEvent(kind: Key, str: longStr))
    
    let content = ($$widget.buffer)
    check content.contains("\n")
    check content.strip().replace("\n", "") == longStr.replace("\n", "")
