################################
# Imports
################################

import unicode
import sequtils
import strutils

import ./keys, ./runes

################################
# Types and Defines
################################

type Text* = object
    rc*: tuple[rows: uint, cols: uint] # allowed max rows and columns, 0 means no limit
    lineStarts*: seq[int] # Starting index of each visual line in `data`
    ln*: int # line number, 0 .. (lineStarts.len - 1)
    rs*: uint # rune relative index from right of line
    totalLen*: int # Cached total runes count
    lineWidths*: seq[uint] # Cached visual width of each line
    data*: seq[Rune] # Primary flat buffer

proc len*(t: Text): int = t.lineStarts.len

template getLine*(t: Text, i: int): openArray[Rune] =
    let s = t.lineStarts[i]
    let e = if i == t.lineStarts.len - 1: t.data.len else: t.lineStarts[i+1]
    t.data.toOpenArray(s, e - 1)

proc `[]`*(t: Text, i: int): seq[Rune] =
    if i < 0 or i >= t.lineStarts.len: return @[]
    let s = t.lineStarts[i]
    let e = if i == t.lineStarts.len - 1: t.data.len else: t.lineStarts[i+1]
    if s >= t.data.len: return @[]
    t.data[s ..< e]

proc `[]`*(t: Text, x: HSlice[int, int]): seq[seq[Rune]] =
    for i in x.a .. x.b: result.add t[i]

proc `[]`*(t: Text, x: HSlice[int, BackwardsIndex]): seq[seq[Rune]] =
    let endIdx = t.lineStarts.len - x.b.int
    for i in x.a .. endIdx: result.add t[i]

proc `[]`*(t: Text, i: BackwardsIndex): seq[Rune] =
    t[t.lineStarts.len - i.int]

iterator items*(t: Text): seq[Rune] =
    for i in 0 ..< t.lineStarts.len:
        yield t[i]

iterator pairs*(t: Text): tuple[key: int, val: seq[Rune]] =
    for i in 0 ..< t.lineStarts.len:
        yield (i, t[i])

type Texts* = object
    txs*: seq[Text]
    idx*: int # current text index
    width*: uint # width of text viewer

type DirectionX* = enum
    Left, Right

type DirectionY* = enum
    Up, Down

type DirectionType* = enum
    Dx, Dy
    
type Direction* = object
    case kind*: DirectionType
    of Dx:
        dx*: DirectionX
    of Dy:
        dy*: DirectionY
    

################################
# Templates and Functions
################################

# constructor
proc newText*(  
            rc: tuple[rows: uint, cols: uint], 
            tx: seq[seq[Rune]] = @["".toRunes], 
            ln: int = 0,
            rs: uint = 0,
            data: seq[Rune] = @[]
            ): Text =
    var d = if data.len > 0: data else: tx.concat
    var lineStarts: seq[int] = @[]
    var lineWidths: seq[uint] = @[]
    if tx.len > 0:
        var current = 0
        for i in 0 ..< tx.len:
            lineStarts.add current
            lineWidths.add tx[i].width
            current += tx[i].len
    else: lineStarts = @[0]; lineWidths = @[0.uint]
    
    Text(rc: rc, lineStarts: lineStarts, ln: ln, rs: rs, totalLen: d.len, data: d, lineWidths: lineWidths)

proc newTexts*(
                width: uint, 
                txs: seq[Text] = @[newText((0.uint, width))], 
                idx: int = 0
                ): Texts = 
    Texts(txs: txs, idx: idx, width: width)

#-----------------------------------------
# helper procs
#-----------------------------------------

proc clamp(x, min, max: uint): uint = max(min, min(x, max)) 
template within(x, min, max: int): bool = (x >= min) and (x <= max)


template atLineBegin*(t: Text): bool =
    let lineLen = if t.ln == t.lineStarts.len - 1: t.data.len - t.lineStarts[t.ln] else: t.lineStarts[t.ln + 1] - t.lineStarts[t.ln]
    t.rs == lineLen.uint
template atLineEnd*(t: Text): bool = t.rs == 0.uint
template atTextBegin*(t: Text): bool = t.ln == 0 and t.atLineBegin
template lastLN*(t: Text): int = t.lineStarts.len - 1
template atTextEnd*(t: Text): bool = t.ln == t.lastLN and t.atLineEnd
template atFirstLine*(t: Text): bool = t.ln == 0
template atLastLine*(t: Text): bool = t.ln == t.lastLN
template moveToLineBegin*(t: Text) = 
    let lineLen = if t.ln == t.lineStarts.len - 1: t.data.len - t.lineStarts[t.ln] else: t.lineStarts[t.ln+1] - t.lineStarts[t.ln]
    t.rs = lineLen.uint
template moveToLineEnd*(t: Text) = t.rs = 0.uint

template isEmpty*(t: Text): bool = t.lineStarts.len == 1 and t.data.len == 0

template lrWidth*(t: Text): uint =
    if t.atLineBegin(): 0.uint else: t[t.ln][^(t.rs + 1).int].width
template rrWidth*(t: Text): uint =
    if t.rs == 0 : 0.uint else: t[t.ln][^(t.rs.int)].width

template curLine*(t: Text): seq[Rune] = t[t.ln]
template prvLine*(t: Text): seq[Rune] = t[t.ln - 1]
template nxtLine*(t: Text): seq[Rune] = t[t.ln + 1]
template firstLine(t: Text): seq[Rune] = t[0]
template lastLine(t: Text): seq[Rune] = t[^1]
template curLineR*(t: Text): seq[Rune] = t.curLine[^(t.rs.int) .. ^1]
template curLineL*(t: Text): seq[Rune] = t.curLine[0 .. ^(t.rs.int + 1)]
template curLineWidth*(t: Text): uint = t.curLine.width
template curLineRwidth*(t: Text): uint = 
    if t.atLineEnd: 0.uint else: t.curLineR.width
template curLineLwidth*(t: Text): uint = 
    if t.atLineBegin: 0.uint else: t.curLine.width(t.rs)

proc curLineLwidthCached*(t: Text): uint =
    if t.atLineBegin: 0.uint
    elif t.rs == 0: t.lineWidths[t.ln]
    else: t.curLine.width(t.rs)

proc nIndex*(t: Text): int = 
    let lineLen = if t.ln == t.lineStarts.len - 1: t.data.len - t.lineStarts[t.ln] else: t.lineStarts[t.ln+1] - t.lineStarts[t.ln]
    lineLen - (t.rs.int + 1)
proc absoluteIndex*(t: Text): int =
    t.lineStarts[t.ln] + t.nIndex + 1

template cursorBegin*(t: var Text) = t.ln = 0; t.moveToLineBegin()
template cursorEnd*(t: var Text) = t.ln = t.lastLN; t.moveToLineEnd()
template cursorFirstLine*(t: var Text, rs: uint) = t.ln = 0; t.rs = rs
template cursorLastLine*(t: var Text, rs: uint) = t.ln = t.lastLN; t.rs = rs

template delLR*(t: var Text) = t.curLine.delete(t.nIndex())
template delRR*(t: var Text) = t.curLine.delete(t.nIndex() + 1); t.rs.dec

template atFirstText*(t: Texts): bool = t.idx == 0
template atLastText*(t: Texts): bool = t.idx == t.txs.len - 1
template curText*(t: Texts): Text = t.txs[t.idx]
template prvText*(t: Texts): Text = t.txs[t.idx - 1]
template nxtText*(t: Texts): Text = t.txs[t.idx + 1]
template prvTexts*(t: Texts): seq[Text] = t.txs[0 ..< t.idx]
template prvTexts*(t: Texts, idx: int): seq[Text] = t.txs[0 ..< idx]
template line*(t: Texts, idx, ln: int): seq[Rune] = t.txs[idx][ln]

proc absoluteIndex*(t: Texts): int =
    for i in 0 ..< t.idx:
        result += t.txs[i].absoluteIndex
    result += t.curText.absoluteIndex


proc height*(t: Text): int = t.lineStarts.len
proc height*(t: Texts): int = t.txs.foldl(a + b.height, 0)

proc update*(t: var Text, dx, dy: int) =
    let Width_max = (if t.rc.cols == 0: uint.high else: t.rc.cols)
    let rStr = t.curLine
    let Width_rs = rStr.width - t.curLineRwidth

    if dy != 0: 
        let ln_new = clamp(t.ln + dy, 0, t.len - 1)
        let rStr_new = t[ln_new]
        let Width = clamp((Width_rs.int + dx).uint, 0, rStr_new.width)
        if Width == 0:
            t.rs = rStr_new.len.uint
        else:
            t.rs = rStr_new.getRS(Width)    
        t.ln = ln_new
    else:
        let Width = clamp((Width_rs.int + dx).uint, 0, Width_max)
        t.rs = rStr.getRS(Width) 

template update(t: var Text, runes: seq[Rune], i, j, k: int, isFinal: bool = false) =
    t.lineStarts.add j
    t.lineWidths.add runes[j .. i].width
    t.totalLen += (i - j + 1)
    if k >= j and k <= i:
        t.rs = (i - k + 1).uint
        t.ln = t.lineStarts.len - 1
    elif isFinal and k == i + 1:
        t.rs = 0
        t.ln = t.lineStarts.len - 1
    

proc moveToLogicalIndex*(t: var Text, k: int) =
    if t.lineStarts.len == 0: return
    # Find which line k falls into
    for i in 0 ..< t.lineStarts.len:
        let start = t.lineStarts[i]
        let endIdx = if i == t.lineStarts.len - 1: t.data.len else: t.lineStarts[i+1]
        if k >= start and k <= endIdx:
            t.ln = i
            t.rs = (endIdx - k).uint
            break

proc moveToLogicalIndex*(t: var Texts, k: int) =
    var currentK = 0
    for i in 0 ..< t.txs.len:
        let textLen = t.txs[i].len
        if k >= currentK and k <= currentK + textLen:
            t.idx = i
            t.curText.moveToLogicalIndex(k - currentK)
            break
        currentK += textLen
template init(t: var Text, rc: tuple[rows: uint, cols: uint], rs: uint) =
    t.rc = rc
    t.rs = rs

proc getRS*(t: Texts, line: seq[Rune]): tuple[rs: uint, dx: int] =
  let curW = t.curText.curLineLwidth
  let rs = line.getRS(curW)
  let newW = line.width(rs)
  return (rs, newW.int - curW.int)

proc newRS*(t: Text, ni: int): uint =
  if ni < 0: return t.curLine.len.uint
  if ni >= t.curLine.len: return 0.uint
  return (t.curLine.len - (ni + 1)).uint

proc toText*(runes: seq[Rune], rc: tuple[rows: uint, cols: uint], rs: uint, k: int): Text =
    result.rc = rc
    result.rs = rs
    result.data = runes
    result.totalLen = 0 # Incremented by update
    result.lineStarts = @[]
    result.lineWidths = @[]
    
    if runes.len == 0:
        result.lineStarts = @[0]
        result.lineWidths = @[0.uint]
        return

    if rc.cols == 0:
        if runes.len > 0:
            result.update(runes, runes.len - 1, 0, k, isFinal = true)
        return

    var w, j = 0
    for i, r in runes:
        w += r.width.int; let d = w - rc.cols.int
        if d > 0: # wrap occurred
            let id = i - 1 
            result.update(runes, id, j, k)
            j = i; w = r.width.int
        
        if (i == runes.len - 1) and (j <= i):
            result.update(runes, i, j, k, isFinal = true)

proc addLines*(t: var Text, lines: seq[seq[Rune]]) =
    if lines.len == 0: return
    var extraData: seq[Rune] = @[]
    var extraStarts: seq[int] = @[]
    var extraWidths: seq[uint] = @[]
    var current = 0
    for l in lines:
        extraStarts.add current
        extraWidths.add l.width
        extraData.add l
        current += l.len
    
    # Prepend data
    t.data = extraData & t.data
    # Shift existing lineStarts
    for i in 0 ..< t.lineStarts.len:
        t.lineStarts[i] += extraData.len
    
    t.lineStarts = extraStarts & t.lineStarts
    t.lineWidths = extraWidths & t.lineWidths
    t.ln += lines.len
    t.totalLen += extraData.len

proc insert*(t: var Text, rune: seq[Rune]): tuple[dh: int, dl: int, dr: int] =
    if rune.len == 0: return (0, 0, 0)
    
    let absIdx = t.absoluteIndex
    t.data.insert(rune, absIdx)
    
    # Simple re-wrap of the whole Text block for correctness
    # In Phase 5 we can optimize this to be incremental again
    let newText = t.data.toText(t.rc, 0, absIdx + rune.len)
    
    result = (newText.len - t.len, newText.ln - t.ln, newText.rs.int - t.rs.int)
    t = newText
    
proc delete*(t: var Text, dir: DirectionX): tuple[dh: int, dl: int, dr: int] =
    let absIdx = t.absoluteIndex
    var newAbsIdx = absIdx
    
    if dir == Left:
        if absIdx <= 0: return (0, 0, 0)
        t.data.delete(absIdx - 1)
        newAbsIdx = absIdx - 1
    else:
        if absIdx >= t.data.len: return (0, 0, 0)
        t.data.delete(absIdx)
        # newAbsIdx stays same
        
    let newText = t.data.toText(t.rc, 0, newAbsIdx)
    result = (newText.len - t.len, newText.ln - t.ln, newText.rs.int - t.rs.int)
    t = newText

proc toText*(runes: seq[Rune], width: uint, cursorBegin: bool = false): Text =
    let rc = (0.uint, width)
    if runes.width > width: result = newText(rc); discard result.insert(runes) else: result = newText(rc, @[runes])
    if cursorBegin: result.cursorBegin()

proc split*(runes: seq[Rune], width: uint): tuple[runes_l: seq[Rune], txs: seq[Text], runes_r: seq[Rune]] =
    # Normalize newlines to \r before splitting
    let s = ($runes).replace("\r\n", "\r").replace("\n", "\r")
    let txs = s.split(ENTER) 
    for tx in txs[1 .. ^2]:
        result.txs.add tx.strip(leading = false).toRunes.toText(width)
    result.runes_l = txs[0].strip(leading = false).toRunes
    result.runes_r = txs[^1].strip(leading = false).toRunes

template insert*(t: var Texts, extraTxs: seq[Text], next: bool = false) =
    let idx = if next: t.idx + 1 else: t.idx
    t.txs.insert(extraTxs, idx) 
    t.idx += extraTxs.len

# merge need to handle empty text case
template merge*(t: var Texts, dir: DirectionY) =
    let idx = if dir == Up: t.idx - 1 else: t.idx + 1
    let ni = t.curText.nIndex 
    if not t.txs[idx].isEmpty:
        let runes = t.txs[idx].data
        discard t.curText.insert(runes); if dir == Down: t.curText.rs = newRS(t.curText, ni) #print t.curText
    t.txs.delete(idx); if dir == Up: t.idx = idx


proc insert*(t: var Texts, runes: seq[Rune]): tuple[dh: int, dl: int, dr: int] =
    if runes.contains(ENTER.Rune) or runes.contains(NEWLINE.Rune): # insert with \n, idx will change
        let th = t.height
        let (runes_l, txs, runes_r) = split(runes, t.width)
        if t.curText.atTextEnd:
            result = t.curText.insert(runes_l) # insert runes_l into current text
            let txs = if runes_r.len != 0: txs & runes_r.toText(t.width) elif txs.len == 0: @[newText((0.uint, t.width))] else: txs
            t.insert(txs, next = true); result.dh = t.height - th # insert txs & runes_r after current text and update curText idx
        elif t.curText.atTextBegin:
            result = t.curText.insert(runes_r) # insert runes_r into current text
            let txs = runes_l.toText(t.width) & txs
            t.insert(txs); result.dh = t.height - th # insert runes_l & txs before current text
        else:
            let lines_r = runes_r & t.curText.data[t.curText.absoluteIndex .. ^1]
            var newLines = t.curText[0 .. t.curText.ln]
            newLines[^1] = t.curText.curLineL
            t.txs[t.idx] = newText(t.curText.rc, newLines)
            t.curText.rs = 0
            
            result = t.insert(runes_l) # insert runes_l into current text
            let nextTxs = txs & lines_r.toText(t.width, cursorBegin = true)
            t.insert(nextTxs, next = true); result.dh = t.height - th # insert txs & lines_r after current text
    else: # simple insert to current text, idx not change
        result = t.curText.insert(runes)


template canDelete*(t: Texts, dir: DirectionX): bool =
    not (dir == Left and t.atFirstText and t.curText.atTextBegin or dir == Right and t.atLastText and t.curText.atTextEnd)

proc delete*(t: var Texts, dir: DirectionX = Left): tuple[dh: int, dl: int, dr: int] =
    let th = t.height
    if t.curText.isEmpty: # delete empty text
        if dir == Left:
            t.txs.delete(t.idx); t.idx.dec; t.curText.cursorEnd()
            result = (-1, 0, 0)
        else:
            t.txs.delete(t.idx); t.curText.cursorBegin()
            result = (-1, 0, 0)
    elif t.curText.atTextEnd and dir == Right: # merge down
        t.merge(Down)
        result = (t.height - th, 0, 0)
    elif t.curText.atTextBegin and dir == Left: # merge up
        t.merge(Up) 
        result = (t.height - th, 0, 0)
    else: # regular delete
        result = t.curText.delete(dir)
  
proc moveCursor*(t: var Texts, dir: Direction, contMotion: bool = false): tuple[dx: int, dy: int]=
    case dir.kind:
    of Dx:
        if dir.dx == Left: 
            if not (t.curText.atTextBegin and t.atFirstText): # can move left
                if t.curText.atTextBegin: # at text begin 
                    if contMotion: t.idx.dec; t.curText.cursorEnd()
                elif t.curText.atLineBegin: # at line begin
                    if contMotion: t.curText.ln.dec; t.curText.rs = 0
                else: # general case for move left, dy = 0
                    result.dx = -t.curText.lrWidth.int; t.curText.rs.inc
        else:
            if not (t.curText.atTextEnd and t.atLastText): # can move right
                if t.curText.atTextEnd: # at text end
                    if contMotion: t.idx.inc; t.curText.cursorBegin()
                elif t.curText.atLineEnd: # at line end
                    if contMotion: t.curText.ln.inc; t.curText.moveToLineBegin()
                else: # general case for move right, dy = 0
                    result.dx = t.curText.rrWidth.int; t.curText.rs.dec
    of Dy:
        if dir.dy == Up:
            if not (t.curText.atFirstLine and t.atFirstText): # can move up
                if t.curText.atFirstLine: # at first line, move to previous text's last line
                    let (rs, dx) = t.getRS(t.prvText.lastLine)
                    t.idx.dec; t.curText.cursorLastLine(rs) 
                    result = (dx, -1)
                else: # general case for move up, dy = -1
                    let (rs, dx) = t.getRS(t.curText.prvLine)
                    t.curText.ln.dec; t.curText.rs = rs
                    result = (dx, -1)
        else:
            if not (t.curText.atLastLine and t.atLastText): # can move down
                if t.curText.atLastLine: # at last line, move to next text's first line
                    let (rs, dx) = t.getRS(t.nxtText.firstLine)
                    t.idx.inc; t.curText.cursorFirstLine(rs)
                    result = (dx, 1)
                else: # general case for move down, dy = 1
                    let (rs, dx) = t.getRS(t.curText.nxtLine)
                    t.curText.ln.inc; t.curText.rs = rs
                    result = (dx, 1)

proc moveWordLeft*(t: var Texts): int =
    # Move left until a non-space char is found, then until space is found
    # Simplified logic: just jump over non-spaces, then spaces? No, usually jump to start of previous word.
    
    # Simple algorithm: 
    # 1. If at start of text, do nothing.
    # 2. Skip any immediate preceding spaces.
    # 3. Skip preceding non-spaces until space or start of line.
    
    # Phase 0: Ensure we can move left
    if t.curText.atTextBegin and t.atFirstText: return 0
    
    # We will simulate repeated left moves for simplicity in this TUI context
    var steps = 0
    
    # 1. Skip spaces (if any)
    while true:
        if t.curText.atTextBegin and t.atFirstText: break
        let prevRune = if t.curText.atLineBegin: ENTER.Rune 
                       elif t.curText.rs.int < t.curText.curLine.len: t.curText.curLine[^(t.curText.rs.int + 1)] 
                       else: ENTER.Rune
        
        if prevRune.isWhiteSpace():
            discard t.moveCursor(Direction(kind: Dx, dx: Left), true)
            steps.inc
        else:
            if steps == 0: # We were already on a char, maybe inside a word?
               discard # Continue to phase 2 to consume word
            break
            
    # 2. Skip word chars
    while true:
        if t.curText.atTextBegin and t.atFirstText: break
        let prevRune = if t.curText.atLineBegin: ENTER.Rune 
                       elif t.curText.rs.int < t.curText.curLine.len: t.curText.curLine[^(t.curText.rs.int + 1)] 
                       else: ENTER.Rune
        
        if not prevRune.isWhiteSpace():
            discard t.moveCursor(Direction(kind: Dx, dx: Left), true)
            steps.inc
        else:
            break
            
    return steps

proc moveWordRight*(t: var Texts): int =
    # Move right to the beginning of the next word.
    
    if t.curText.atTextEnd and t.atLastText: return 0
    
    var steps = 0
    
    # 1. Skip current word chars
    while true:
        if t.curText.atTextEnd and t.atLastText: break
         # Rune to the right?
         # rs is relative from right. 
         # Index of char to right:
         # lineLen - rs
        let nIndex = t.curText.nIndex + 1 # +1 to get current char cursor is "on" (before)
        let curRune = if t.curText.atLineEnd: ENTER.Rune
                      else: t.curText.curLine[nIndex]
                      
        if not curRune.isWhiteSpace():
             discard t.moveCursor(Direction(kind: Dx, dx: Right), true)
             steps.inc
        else:
             break

    # 2. Skip spaces
    while true:
        if t.curText.atTextEnd and t.atLastText: break
        let nIndex = t.curText.nIndex + 1
        let curRune = if t.curText.atLineEnd: ENTER.Rune
                      else: t.curText.curLine[nIndex] 
        
        if curRune.isWhiteSpace():
             discard t.moveCursor(Direction(kind: Dx, dx: Right), true)
             steps.inc
        else:
             break
             
    return steps

#-----------------------------------------
# shortcut procs
#-----------------------------------------
import strutils
proc getTextLineInfo*(t: Text): string =
    for line in t:
        result.add  "($#, $#), " % [$line.len, $line.width]

proc drawText*(t: Text, ln: int = 0) =
    for l in t[ln .. ^1]:
        echo l

proc draw*(t: Texts, idx, ln: int, toEnd: bool = true) =
    t.txs[idx].drawText(ln) # draw text with idx and ln
    if t.idx > idx or toEnd: # draw following texts
        let end_idx = if toEnd: t.txs.len - 1 else: t.idx 
        for tt in t.txs[idx + 1 .. end_idx]: 
            tt.drawText() 

template curPos*(t: Texts): tuple[idx: int, ln: int] =
    (t.idx, t.curText.ln)

#-----------------------------------------
# stringify procs
#-----------------------------------------

proc `$$`*(t: Text): string =
  for i, rLine in t:
    result.add($rLine)
    if i < t.len - 1: result.add("\n")

proc `$$`*(t: Texts): string =
  for i, text in t.txs:
    result.add($$text)
    if i < t.txs.len - 1: result.add("\n")
