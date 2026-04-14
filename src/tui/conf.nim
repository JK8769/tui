import unicode

type
  Corner* = enum
    TopLeft, TopRight, BottomRight, BottomLeft

  BoxStyle* = object
    horizontal*: Rune
    vertical*: Rune
    topLeft*: Rune
    topRight*: Rune
    bottomLeft*: Rune
    bottomRight*: Rune

template R(s: string): Rune = s.toRunes[0]

const
  BoxRounded* = BoxStyle(
    horizontal: R("─"), vertical: R("│"),
    topLeft: R("╭"), topRight: R("╮"), 
    bottomLeft: R("╰"), bottomRight: R("╯")
  )

  BoxSharp* = BoxStyle(
    horizontal: R("─"), vertical: R("│"),
    topLeft: R("┌"), topRight: R("┐"), 
    bottomLeft: R("└"), bottomRight: R("┘")
  )
  
  BoxHeavy* = BoxStyle(
    horizontal: R("━"), vertical: R("┃"),
    topLeft: R("┏"), topRight: R("┓"), 
    bottomLeft: R("┗"), bottomRight: R("┛")
  )

  BoxDouble* = BoxStyle(
    horizontal: R("═"), vertical: R("║"),
    topLeft: R("╔"), topRight: R("╗"), 
    bottomLeft: R("╚"), bottomRight: R("╝")
  )

  BoxAscii* = BoxStyle(
    horizontal: R("-"), vertical: R("|"),
    topLeft: R("+"), topRight: R("+"), 
    bottomLeft: R("+"), bottomRight: R("+")
  )

  BoxDefault* = BoxRounded
    
  BORDER* = "│╭╮╰╯─".toRunes # Legacy support
  BWIDTH* = 1
  MIN_WIDTH* = 64.uint
