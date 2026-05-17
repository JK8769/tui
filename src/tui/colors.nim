import terminal, strutils

type
  ColorKind* = enum
    Default,
    Standard,
    Color256,
    Rgb

  TuiColor* = object
    case kind*: ColorKind
    of Default: discard
    of Standard:
      intVal*: int
    of Color256:
      index*: uint8
    of Rgb:
      r*, g*, b*: uint8

proc colorDefault*(): TuiColor = TuiColor(kind: Default)
proc colorStandard*(v: int): TuiColor = TuiColor(kind: Standard, intVal: v)
proc color256*(idx: uint8): TuiColor = TuiColor(kind: Color256, index: idx)
proc colorRgb*(r, g, b: uint8): TuiColor = TuiColor(kind: Rgb, r: r, g: g, b: b)

# Convenience basic colors
proc colorBlack*(): TuiColor = colorStandard(0)
proc colorRed*(): TuiColor = colorStandard(1)
proc colorGreen*(): TuiColor = colorStandard(2)
proc colorYellow*(): TuiColor = colorStandard(3)
proc colorBlue*(): TuiColor = colorStandard(4)
proc colorMagenta*(): TuiColor = colorStandard(5)
proc colorCyan*(): TuiColor = colorStandard(6)
proc colorWhite*(): TuiColor = colorStandard(7)

proc ansi*(c: TuiColor, isBg: bool): string =
  let prefix = if isBg: "48" else: "38"
  case c.kind
  of Default: 
    return if isBg: "49" else: "39"
  of Standard:
    # map standard 0..7 to 30..37 (fg) or 40..47 (bg)
    let val = if isBg: c.intVal + 40 else: c.intVal + 30
    return $val
  of Color256:
    return prefix & ";5;" & $c.index
  of Rgb:
    return prefix & ";2;" & $c.r & ";" & $c.g & ";" & $c.b

proc stylesToAnsi*(styles: set[Style]): string =
  # Build directly without seq allocation
  for s in styles:
    if result.len > 0: result.add(';')
    case s
    of styleBright: result.add('1')
    of styleDim: result.add('2')
    of styleItalic: result.add('3')
    of styleUnderscore: result.add('4')
    of styleBlink: result.add('5')
    of styleReverse: result.add('7')
    of styleHidden: result.add('8')
    of styleStrikethrough: result.add('9')
    else: discard

proc `==`*(a, b: TuiColor): bool =
  if a.kind != b.kind: return false
  case a.kind
  of Default: return true
  of Standard: return a.intVal == b.intVal
  of Color256: return a.index == b.index
  of Rgb: return a.r == b.r and a.g == b.g and a.b == b.b
