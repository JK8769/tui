################################
# Imports
################################

import keys
import runes
import unicode
import strutils
import sequtils
import terminal
import posix, termios, unicode
import runes as tui_runes
import ./colors

type ReadProc* = proc(c: var char): int {.gcsafe, raises: [].}


################################
# Types and Defines
################################

type TString* = object
    str*: string
    styles*: set[Style]
    bg*: TuiColor
    fg*: TuiColor


type EscapeSequence* = enum
    EscKey, Up, Down, Left, Right, Delete,
    PasteBegin, PasteEnd, AltEnter, DoubleEsc,
    Home, End, WordLeft, WordRight, PageUp, PageDown,
    Mouse, CsiU, AltChar,
    F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12

var mouseX*, mouseY*: int
var mouseDown*: bool
var mouseBtn*: int
var mouseShift*, mouseCtrl*, mouseAlt*, mouseMotion*: bool
var csiUCodepoint*: int   # Unicode codepoint from CSI u sequence
var csiUModifiers*: int   # Modifier mask (1=shift, 2=alt, 4=ctrl, 8=super)
var altCharBuf*: char     # Character after ESC for Alt+key combos


type EchoMode* = enum
  Raw, Cooked, Silent, Masked

const
  EnableMouse* = ESC & CSI & "?1003h" & ESC & CSI & "?1006h"
  DisableMouse* = ESC & CSI & "?1003l" & ESC & CSI & "?1006l"
  EnableBracketedPaste* = ESC & "[?2004h"
  DisableBracketedPaste* = ESC & "[?2004l"
  DisableLineWrap* = ESC & "[?7l"    
  EnterAltScreen* = ESC & "[?1049h"
  ExitAltScreen* = ESC & "[?1049l"
  HideCursor* = ESC & "[?25l"
  ShowCursor* = ESC & "[?25h"

################################
# Templates and Functions
################################

proc newTString*(str: string, styles: set[Style] = {}, bg: TuiColor = colorDefault(), fg: TuiColor = colorDefault()): seq[TString] =
    result = @[TString(str: str, styles: styles, bg: bg, fg: fg)]

proc width*(ss: seq[TString]): uint =
    for s in ss:
        result += s.str.toRunes.width 

proc `&`*(s1: TString, s2: TString): seq[TString] =
    result = @[s1, s2]  


proc echo*(ss: seq[TString]) =
    for s in ss:
        var seq = "\e[0"
        let styleStr = stylesToAnsi(s.styles)
        if styleStr.len > 0: seq.add(";" & styleStr)
        seq.add(";" & s.fg.ansi(false))
        seq.add(";" & s.bg.ansi(true))
        seq.add("m")
        stdout.write(seq)
        stdout.write(s.str)
        stdout.write("\e[0m")
    stdout.write("\n")

proc write*(ss: seq[TString]) =
    for s in ss:
        var seq = "\e[0"
        let styleStr = stylesToAnsi(s.styles)
        if styleStr.len > 0: seq.add(";" & styleStr)
        seq.add(";" & s.fg.ansi(false))
        seq.add(";" & s.bg.ansi(true))
        seq.add("m")
        stdout.write(seq)
        stdout.write(s.str)
        stdout.write("\e[0m")

# proc progress_bar() =
#   for i in 0..100:
#     stdout.styledWriteLine(fgRed, "0% ", fgWhite, '#'.repeat i, if i > 50: fgGreen else: fgYellow, "\t", $i , "%")
#     sleep 42
#     cursorUp 1
#     eraseLine()

const trigrams*: seq[string] = @[ "☰", "☱", "☲", "☳", "☴", "☵", "☶", "☷"]
# const icons*: seq[string] = @["☯", "🌑", "🌒", "🌓", "🌔", "🌕", "🌖", "🌗", "🌘"]
const icons*: seq[string] = @["☯", "🌑", "🌒", "🌓", "🌔", "🌕", "🌖", "🌗", "🌘", "🌑", "☯"]
# const icons*: seq[string] = @["🌑", "🌒", "🌓", "🌔", "🌕", "🌖", "🌗", "🌘", "🌑"]
const icons2*: seq[string] = @["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

import os, random
# proc frames(j: uint, icon: string, l: uint, bl, br: string): string =
#     if j < l: 
#         return bl & " " * j & icon & " " * (l - j) & br
#     else:
#         return bl & " " * (l * 2 - j) & icon & " " * (j - l) & br


type
  Direction = enum # Export enum if needed elsewhere
    Forward, Backward, PingPong, Stationary



template frame(i: uint, len: uint, icon: string, bl, br: string): string =
    let sp = " " * len
    let (sl, sr) = (sp[0 ..< i.int], sp[i.int ..< ^1])
    bl & sl & icon & sr & br

template draw_frames(len: uint, dir: Direction, draw_code: untyped): untyped =
    when dir == Forward:
        for i in 0 ..< len:
            draw_code(i)
    elif dir == Backward:
        for i in countdown(len - 1, 1):
            draw_code(i)

proc animate(s: int, ft: int, bs: seq[string] = trigrams) =
    var b = bs; b.shuffle
    var j, k = 0
    var len = 16.uint
    while (ft * len.int ) < s:
        draw_frames(len, Forward) do (i: uint):
            # let icon = if icons[i mod icons.len].toRunes.width > 2: "---" else: icons[i mod icons.len]
            let icon = b[i.int mod b.len]
            stdout.styledWrite(fgCyan, frame(i, len, icon, b[j] & " ", " " & b[k + 1]))
            stdout.write("\r"); stdout.flushFile()
            sleep(ft)
        k.inc; if k == b.len - 1 : k = 0
        # len.inc
        draw_frames(len, Backward) do (i: uint):
            let icon = b[i.int mod b.len]
            # let icon = icons[0]
            stdout.styledWrite(fgCyan, frame(i, len, icon, b[j] & " ", " " & b[k + 1]))
            stdout.write("\r"); stdout.flushFile()
            sleep(ft)
        j.inc; if j == b.len : j = 0
        # len.inc

proc play(icons: seq[string], dt: int, time: int, motion: Direction = PingPong, stop_by: uint = icons.len.uint div 2, stop_dt_mul: int = 3 ) =
    var len  = icons.len.uint
    while (dt * len.int) < time:
        case motion:
        of Forward:
            draw_frames(len, Forward) do (i: uint):
                stdout.styledWrite(frame(i, len, icons[i.int], " ", " "))
                stdout.write("\r"); stdout.flushFile()
                sleep(dt)
        of Backward:
            draw_frames(len, Backward) do (i: uint):
                stdout.styledWrite(frame(i, len, icons[i.int], " ", " "))
                stdout.write("\r"); stdout.flushFile()
                sleep(dt)
        of PingPong:
            draw_frames(len, Forward) do (i: uint):
                stdout.styledWrite(frame(i, len, icons[i.int], "|", "|"))
                stdout.write("\r"); stdout.flushFile()
                # sleep(dt)
                # if i == len div 2: sleep((dt * 3) div 2) else: sleep(dt)
                if i == stop_by : sleep(dt * stop_dt_mul) else: sleep(dt)
                # if i == len div 2: sleep(dt * 4)
                # elif i == len div 2 - 1: sleep(dt * 2)
                # elif i == len div 2 + 1: sleep(dt * 2)
                # else: sleep(dt)

            draw_frames(len, Backward) do (i: uint):
                stdout.styledWrite(frame(i, len, icons[i.int], "|", "|"))
                stdout.write("\r"); stdout.flushFile()
                # sleep(dt)
                # if i == len div 2: sleep((dt * 3) div 2) else: sleep(dt)
                if i == stop_by: sleep(dt * stop_dt_mul) else: sleep(dt)
                # if i == len div 2: sleep(dt * 4)
                # elif i == len div 2 - 1: sleep(dt * 2)
                # elif i == len div 2 + 1: sleep(dt * 2)
                # else: sleep(dt)
        else:
            draw_frames(len, Forward) do (i: uint):
                stdout.styledWrite(icons[i.int])
                stdout.write("\r"); stdout.flushFile()
                if i == len div 2: sleep(dt * 6) else: sleep(dt)
                # sleep(dt)

    
proc segments(icons: string, w: uint): seq[string] =
    let runes = icons.toRunes
    let l = (runes.len + w.int)
    for i in 0 .. l:
        if i == 0 or i == l:
            result.add(" " * w)
        elif i < w.int:
            let r = runes[0 ..< i] # partitial rune
            result.add if r.width < w: $r & " " * (w.uint - r.width) else: $r
        elif i > runes.len:
            let r = runes[(i - w.int) .. ^1]
            result.add if r.width < w: " " * (w.uint - r.width) & $r else: $r
        else:
            result.add  $runes[(i - w.int) ..< i]
            

proc spinner*(spinner: seq[string] = icons, info: string = "", s: int) =
    let dt = 25
    # let icons = "◦-◎-⦿-◉-⦿-◎-◦☯◦-◎-⦿-◉-⦿-◎-◦".toRunes.mapIt($it)
    # let icons = "◜·◝◟◦◞◜·◝◟◦◞◜·◝◟◦◞☯◜·◝◟◦◞◜·◝◟◦◞◜·◝◟◦◞".toRunes.mapIt($it)
    # let icons = "🌑🌒🌓🌔🌕🌖🌗🌘☯🌒🌓🌔🌕🌖🌗🌘🌑".toRunes.mapIt($it)
    # let icons = "🌘🌗🌖🌕🌔🌓🌒◟◞☯◜◝🌘🌗🌖🌕🌔🌓🌒".toRunes.mapIt($it)
    # let icons = "🌘🌗🌖🌕🌔🌓🌒◟◞☯◜◝🌒🌓🌔🌕🌖🌗🌘".toRunes.mapIt($it)
    # let icons = "🌘🌗🌖🌕🌕🌕🌔🌓🌒".toRunes.mapIt($it)
    # let icons = "⚀⚁⚂⚃⚄⚅".toRunes.mapIt($it)
    # let icons = "⚊⚊⚊⚌⚍☰☱☲☴⚇☉☯☯☯☉⚇☳☵☶☷⚎⚏⚋⚋⚋".toRunes.mapIt($it)
    # let icons = "⡀⠄⠂⠁⠈⠐⠠⢀⠠⠐⠈⠁⠂-⚊⚌⚍☯⚎⚏⚋-⠐⠈⠁⠂⠄⡀⠄⠂⠁⠈⠐⠠⢀".toRunes.mapIt($it)
    # let icons = "⡀⠄⠂⠁⠈⠐⠠⢀⠠⠐⠈⠁⠂-⚊⚌⚍☯☯☯⚎⚏⚋-⠐⠈⠁⠂⠄⡀⠄⠂⠁⠈⠐⠠⢀".toRunes.mapIt($it)
    # let icons = "⡀⠄⠂⠁⠈⠐⠠⢀⠠⠐⠈⠁⠂⚊⚌⚍ ☯ ⚎⚏⚋⠐⠈⠁⠂⠄⡀⠄⠂⠁⠈⠐⠠⢀".segment(6)
    let circles = "⚬❍○◌⊙⊚∘⚬❍○◌⊙⊚∘⚬❍○◌⊙⊚∘" 
    # let icons = "◜·◝◟∘◞◜·◝◟∘◞◜·◝◟∘◞⚊ ⚌ ⚍ ☯ ⚎ ⚏ ⚋ ◜·◝◟∘◞◜·◝◟∘◞◜·◝◟∘◞"
    let icons = "◟∘◞◜·◝◟∘◞⚊ ⚌ ⚍ ☯ ⚎ ⚏ ⚋ ◜·◝◟∘◞◜·◝"
    echo icons, icons.toRunes.len
    echo circles
    #animate(s, dt)
    # echo icons.segments(6)
    icons.segments(6).play(dt, s)
    # circles.segments(6).play(dt, s)
    # icons.play(dt, s, Direction.Stationary)
    eraseLine(); stdout.flushFile();


#-----------------------------------------
# terminal mode procs
#-----------------------------------------

proc setRawMode*(enable: bool) =
  var mode: Termios
  let fd = 0.FileHandle # stdin
  if tcGetAttr(fd, addr mode) != 0: return

  if enable:
    mode.c_iflag = mode.c_iflag and not (IGNBRK or BRKINT or PARMRK or ISTRIP or INLCR or IGNCR or ICRNL or IXON)
    mode.c_oflag = mode.c_oflag and not OPOST
    mode.c_lflag = mode.c_lflag and not (ECHO or ECHONL or ICANON or ISIG or IEXTEN)
    mode.c_cflag = mode.c_cflag and not (CSIZE or PARENB)
    mode.c_cflag = mode.c_cflag or CS8
  else:
    # This is a bit tricky as we don't store the old mode easily here.
    # But usually just re-enabling ECHO and ICANON is enough for most shells.
    mode.c_lflag = mode.c_lflag or (ECHO or ICANON or ISIG)
    mode.c_iflag = mode.c_iflag or (ICRNL or IXON)
    mode.c_oflag = mode.c_oflag or OPOST

  discard tcSetAttr(fd, TCSAFLUSH, addr mode)

#-----------------------------------------
# terminal size procs
#-----------------------------------------

proc getRows(): string =
    result = $getch()
    if result == ";": return "" else: result.add getRows()

proc getCols(): string =
    result = $getch()
    if result == "t": return "" else: result.add getCols()

# proc getTermSize*(): (uint, uint) =
# TIOCGWINSZ is platform dependent
when defined(macosx):
  const TIOCGWINSZ = 0x40087468
else:
  const TIOCGWINSZ = 0x5413

type
  Winsize* = object
    ws_row*, ws_col*, ws_xpixel*, ws_ypixel*: uint16

proc ioctl(fd: cint, request: culong, arg: ptr Winsize): cint {.importc, header: "<sys/ioctl.h>".}

proc getTermSize*(): tuple[rows: uint, cols: uint] =
  ## Robust terminal size detection using ioctl (TIOCGWINSZ)
  ## Falls back to 24x80 if logic fails or returns zero (Zellij approach).
  var ws: Winsize
  # Try ioctl on stdout(1), then stdin(0), then stderr(2)
  for fd in [1, 0, 2]:
    if ioctl(fd.cint, TIOCGWINSZ.culong, addr ws) != -1:
      if ws.ws_row != 0 and ws.ws_col != 0:
        return (ws.ws_row.uint, ws.ws_col.uint)

  # Fallback to standard terminal module
  try:
    let (c, r) = terminal.terminalSize()
    if r > 0 and c > 0:
      return (r.uint, c.uint)
  except:
    discard

  # Default fallback
  return (24, 80)


#-----------------------------------------
# cursor click procs
#-----------------------------------------

proc readXYZ(): (int, int, bool) =
    var xy = ""
    while true:
        var c: char
        if read(0, addr c, 1) <= 0: continue
        if c == 'm' :
            let xy = xy.split(';').map(parseInt)
            return (xy[0], xy[1], true)
        if c == 'M' :
            let xy = xy.split(';').map(parseInt)
            return (xy[0], xy[1], false)
        xy.add c

# ESC [< 
proc readClick*():(int, (int, int, bool)) =
    var c3, c4: char
    discard read(0, addr c3, 1)
    discard read(0, addr c4, 1)
    if c3 in {'0', '1', '2'} and c4 == ';':
        return (($c3).parseInt, readXYZ()) 


#-----------------------------------------
#  Bracketed Paste procs
#-----------------------------------------

proc getPaste*(readProc: ReadProc = nil): seq[Rune] =
    let reader = if readProc != nil: readProc else: (proc(c: var char): int = read(0, addr c, 1))
    const MAX_WIDTH = 2016
    var c: char
    while reader(c) > 0:
        if c == ESC: break
        if ($result).len >= MAX_WIDTH:
            result.add "\r[...]".toRunes; return
        else:
            # Assembly multi-byte character if needed
            var str = $c
            let h = uint8(c)
            if h >= 128:
                var needed = 0
                if (h shr 5) == 0b110: needed = 1
                elif (h shr 4) == 0b1110: needed = 2
                elif (h shr 3) == 0b11110: needed = 3
                elif (h shr 2) == 0b111110: needed = 4
                elif (h shr 1) == 0b1111110: needed = 5
                
                for i in 1..needed:
                    var nextC: char
                    if reader(nextC) > 0:
                      str.add(nextC)
            result.add str.toRunes
            
    var c1, c2, c3, c4, c5: char
    discard reader(c1)
    discard reader(c2)
    discard reader(c3)
    discard reader(c4)
    discard reader(c5)
    # Check for [201~ (PasteEnd)
    if (c1, c2, c3, c5) == ('[', '2', '0', '~') and c4 == '1':
        return result

    
# proc getPaste*(): seq[Rune] =
#     while true:
#         let c = getch()
#         if c == ESC:
#             let (c1, c2, c3, c4, c5) = (getch(), getch(), getch(), getch(), getch())
#             if (c1, c2, c3, c5) == ('[', '2', '0', '~'):
#                 if c4 == '0': result.add "\r...\r".toRunes
#                 return 
#         else:
#             result.add c.getRunes()



#-----------------------------------------
# terminal input procs
#-----------------------------------------

proc keyPressed*(): bool =
  var fds: TFdSet
  FD_ZERO(fds)
  FD_SET(0, fds)
  var tv = Timeval(tv_sec: 0.Time, tv_usec: 0.Suseconds)
  return select(1, addr fds, nil, nil, addr tv) > 0

#-----------------------------------------
# escape sequence procs
#-----------------------------------------



# esc can return response to upper level
proc readEscSeq*(): EscapeSequence =
    # Wait a bit for the rest of the sequence
    # Increased timeout for buffered PTY input
    var found = false
    # Reduced timeout for better responsiveness (50ms)
    for i in 0..5: # 50ms total
        if keyPressed(): 
            found = true
            break
        sleep(10)
    
    if not found: return EscKey

    var c1: char
    if read(0, addr c1, 1) <= 0: return EscKey

    if c1 == CSI: # '['
        var c2: char
        if read(0, addr c2, 1) <= 0: return EscKey
        case ord(c2)
        of 67: # right arrow ->     ESC[C = [27, 91, 67]
            return Right
        of 68: # left arrow <-      ESC[D = [27, 91, 68]
            return Left
        of 65: # up arrow ↑         ESC[A = [27, 91, 65]
            return Up
        of 66: # down arrow ↓       ESC[B = [27, 91, 66]
            return Down
        of 60: # '<' - SGR Mouse Mode
            # Parse <ID;x;y[mM]
            var buf = ""
            var isPress = false
            while true:
                var c: char
                if read(0, addr c, 1) <= 0: break
                if c == 'm' or c == 'M':
                    isPress = (c == 'M')
                    break
                buf.add c

            let parts = buf.split(';')
            if parts.len >= 3:
                try:
                    let btn = parseInt(parts[0])
                    mouseX = parseInt(parts[1])
                    mouseY = parseInt(parts[2])

                    mouseBtn = btn and 0b11000011 # Keep buttons 1-3 and wheel bits
                    mouseMotion = (btn and 32) != 0
                    mouseShift = (btn and 4) != 0
                    mouseAlt = (btn and 8) != 0
                    mouseCtrl = (btn and 16) != 0
                    # Pure hover motion (no button) sends btn=35 (32+3), terminator 'M'
                    # Don't treat that as mouseDown — only real clicks/drags are down
                    mouseDown = isPress and not (mouseMotion and (btn and 3) == 3)
                    return Mouse
                except:
                    return EscKey
            return EscKey
        of 77: # 'M' - Legacy Mouse Mode
            var c3, c4, c5: char
            if read(0, addr c3, 1) <= 0: return EscKey
            if read(0, addr c4, 1) <= 0: return EscKey
            if read(0, addr c5, 1) <= 0: return EscKey
            
            # X10 encoding: value + 32
            let btn = ord(c3) - 32
            mouseX = ord(c4) - 32
            mouseY = ord(c5) - 32
            
            mouseBtn = btn and 0b11000011
            mouseMotion = (btn and 32) != 0
            mouseShift = (btn and 4) != 0
            mouseAlt = (btn and 8) != 0
            mouseCtrl = (btn and 16) != 0

            # Button 3 (bits 0 and 1 set?) Low 2 bits.
            if (btn and 3) == 3:
                mouseDown = false
            else:
                mouseDown = true
            
            return Mouse
        of 50: # paste start        ESC[200~ = [27, 91, 50, 48, 48, 126]
            var c3, c4, c5: char
            if read(0, addr c3, 1) <= 0: return EscKey
            if read(0, addr c4, 1) <= 0: return EscKey
            if read(0, addr c5, 1) <= 0: return EscKey
            if (c3 == '0' and c5 == '~'):
                if c4 == '0': return PasteBegin elif c4 == '1': return PasteEnd 
        of 51: # delete             ESC[3~ [27, 91, 51, 126] 
            var c3: char
            if read(0, addr c3, 1) <= 0: return EscKey
            if c3 == '~':
                return Delete
        of 53: # PageUp         ESC[5~
            var c3: char
            if read(0, addr c3, 1) <= 0: return EscKey
            if c3 == ';': # Modifier
               # Read until ~
                var buf = "5;"
                for _ in 0..16:
                   var c: char
                   if read(0, addr c, 1) <= 0: break
                   buf.add c
                   if c == '~': break
                # Assuming simple check for now, can extend specific modifiers later if mapped in enum
                return PageUp
            elif c3 == '~':
                return PageUp
        of 54: # PageDown       ESC[6~
            var c3: char
            if read(0, addr c3, 1) <= 0: return EscKey
            if c3 == ';':
                var buf = "6;"
                for _ in 0..16:
                   var c: char
                   if read(0, addr c, 1) <= 0: break
                   buf.add c
                   if c == '~': break
                return PageDown
            elif c3 == '~':
                return PageDown
        of 49: # [1...] -> F-keys?
            var buf = "1"
            # Use bounded loop to prevent infinite hangs
            for _ in 0..32:
                var c: char
                if read(0, addr c, 1) <= 0: break
                buf.add c
                if c == '~' or (c >= 'A' and c <= 'Z'): break
            
            # Handle Modifier Arrow Keys
            if buf.contains("1;5") or buf.contains(";5"):  # Ctrl
                if buf.endsWith("D"): return Home
                elif buf.endsWith("C"): return End
                elif buf.endsWith("A"): return Up
                elif buf.endsWith("B"): return Down
            
            elif buf.contains("1;3") or buf.contains(";3"): # Alt/Option
                if buf.endsWith("D"): return WordLeft
                elif buf.endsWith("C"): return WordRight
                elif buf.endsWith("A"): return Up
                elif buf.endsWith("B"): return Down
            
            case buf
            of "11~": return F1
            of "12~": return F2
            of "13~": return F3
            of "14~": return F4
            of "15~": return F5
            of "17~": return F6
            of "18~": return F7
            of "19~": return F8
            of "20~": return F9
            of "21~": return F10
            of "23~": return F11
            of "24~": return F12
            else: return EscKey
        of 79: # ESC O P etc (SS3)
            var c3: char
            if read(0, addr c3, 1) <= 0: return EscKey
            case c3
            of 'P': return F1
            of 'Q': return F2
            of 'R': return F3
            of 'S': return F4
            else: return EscKey
        else:
            # Generic CSI parameter sequence: ESC [ <digits;digits> <terminator>
            # Handles CSI u (kitty keyboard protocol): ESC[codepoint;modifiersu
            if c2 >= '0' and c2 <= '9':
              var buf = $c2
              for _ in 0..32:
                var c: char
                if read(0, addr c, 1) <= 0: break
                buf.add c
                if c == 'u' or c == '~' or (c >= 'A' and c <= 'Z'): break
              if buf.endsWith("u"):
                # CSI u: codepoint;modifiers u
                let parts = buf[0..^2].split(';')
                try:
                  csiUCodepoint = parseInt(parts[0])
                  csiUModifiers = if parts.len > 1: parseInt(parts[1]) - 1 else: 0
                  return CsiU
                except: discard
            # else: swallow unknown sequence
    elif c1 == ENTER or c1 == NEWLINE:
        return AltEnter 
    elif c1 == ESC:
        return DoubleEsc
    elif c1 == 'b': return WordLeft
    elif c1 == 'f': return WordRight
    elif c1.ord >= 32 and c1.ord < 127:
        # Alt+printable char (ESC followed by printable ASCII)
        altCharBuf = c1
        return AltChar
    else:
        return EscKey