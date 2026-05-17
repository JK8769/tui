
const
  ESC* = 0x1B.chr # ESC
  CSI* = 0x5B.chr # 91, ([) 
  ENTER* = 0x0D.chr # 13, (\r) 
  CTRL_S* = 0x13.chr # 19, Ctrl+S 
  CTRL_Q* = 0x11.chr # 17, Ctrl+Q
  CTRL_H* = 0x08.chr # 8, Ctrl+H
  CTRL_R* = 0x12.chr # 18, Ctrl+R
  CTRL_V* = 0x16.chr # 22, Ctrl+V
  NEWLINE* = 0x0A.chr # Line Feed (\n)
  TAB* = 0x09.chr # Tab
  BACKSPACE* = 0x7F.chr # DEL
  BACKSPACE_ALT* = 0x08.chr # BS

const
  EscapeKey* = "⎋"
  CommandKey* = "⌘"
  OptionKey* = "⌥"
  ShiftKey* = "⇧"
  ReturnKey* = "↩"
  # A: KeyboardKeys[1],  1  ,  2  ,  3  ,  4  ,  5  ,  6  ,  7  ,  8  ,  9  ,  10 ,  11 ,  12 ,  13 ,  14 ,  15 ,  16 ,  17 ,  18 ,  19 ,  20 ,  21 ,  22 ,  23 ,  24 ,  25 ,  26 ,
  KeyboardKeys* = ["⌨", "🅰", "🅱", "🅲", "🅳", "🅴", "🅵", "🅶", "🅷", "🅸", "🅹", "🅺", "🅻", "🅼", "🅽", "🅾", "🅿", "🆀", "🆁", "🆂", "🆃", "🆄", "🆅", "🆆", "🆇", "🆈", "🆉"]



const
  Subscripts* = ["₀", "₁", "₂", "₃", "₄", "₅", "₆", "₇", "₈", "₉", "₁₀", "₁₁", "₁₂"]
  FnKey* = "🅵"

const
  CheckMark1* = "✔"
  CheckMark0* = "✘"

const 
  SharpSign* = "♯"
  Musicsigns* = ["♩", "♪", "♫", "♬", "♭", "♮"]
  Facesigns* = ["☻", "☹"]
  CurrencySigns* = ["¢", "£", "¥", "€", "₫"]

