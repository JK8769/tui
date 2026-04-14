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
  var res: seq[string] = @[]
  if styleBright in styles: res.add("1")
  if styleDim in styles: res.add("2")
  if styleItalic in styles: res.add("3")
  if styleUnderscore in styles: res.add("4")
  if styleBlink in styles: res.add("5")
  if styleReverse in styles: res.add("7")
  if styleHidden in styles: res.add("8")
  if styleStrikethrough in styles: res.add("9")
  return res.join(";")

proc `==`*(a, b: TuiColor): bool =
  if a.kind != b.kind: return false
  case a.kind
  of Default: return true
  of Standard: return a.intVal == b.intVal
  of Color256: return a.index == b.index
  of Rgb: return a.r == b.r and a.g == b.g and a.b == b.b
