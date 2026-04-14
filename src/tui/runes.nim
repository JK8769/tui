import terminal
import unicode
import unicodedb/widths
import sequtils

proc getRunes*(c: char): seq[Rune] =
    let h = uint(c)
    if h <= 127: result = [c].toRunes 
    elif h shr 5 == 0b110: result = [c, getch()].toRunes 
    elif h shr 4 == 0b1110: result = [c, getch(), getch()].toRunes
    elif h shr 3 == 0b11110: result = [c, getch(), getch(), getch()].toRunes
    elif h shr 2 == 0b111110: result = [c, getch(), getch(), getch(), getch()].toRunes
    elif h shr 1 == 0b1111110: result = [c, getch(), getch(), getch(), getch(), getch()].toRunes
    else: 
        echo "Invalid UTF-8 start byte"
        quit(0)

proc `*` *(s: string, n: uint): string =
  if n == 0: return ""
  for i in 1..n:
    result.add(s)

proc width*(rune: Rune): uint =
    result = case rune.unicodeWidth():
        of uwdtWide, uwdtFull: 2
        else: 1

template width*(runes: seq[Rune]): uint = (runes.foldl(a + b.width.int, 0)).uint

proc width*(runes: seq[Rune], rs: uint): uint =
    if runes.len.uint <= rs: return 0
    runes[0 .. ^(rs.int + 1)].width

proc truncate*(runes: seq[Rune], maxWidth: uint): seq[Rune] =
    var w: uint = 0
    for r in runes:
        let rw = r.width
        if w + rw > maxWidth: break
        result.add r
        w += rw

template alignLeft*(runes: seq[Rune], totalWidth: uint): string = 
    let rw = runes.width()
    if totalWidth > rw: 
        ($runes) & (" " * (totalWidth - rw)) 
    else: 
        $runes.truncate(totalWidth)

proc nIndex*(rStr: seq[Rune], rs: uint, left: bool = true): int =
    if left:
        rStr.len - (rs.int + 1)
    else:
        rStr.len - rs.int

proc width*(ss: seq[string]): uint =
    for s in ss:
        result += s.toRunes.width 

proc split*(rStr: seq[Rune], rs: uint): (seq[Rune], seq[Rune]) =
    if rStr.len.uint < rs: return (rStr, @[])
    (rStr[0 ..< ^rs.int], rStr[^rs.int..^1])

proc getRS*(runes: seq[Rune], width: uint): uint =
    if width == 0: return runes.len.uint
    var w: uint = 0
    for rp, r in runes:
        w += r.width
        if w >= width: 
            return  runes.len.uint - (rp + 1).uint
    return 0
