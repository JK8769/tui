import unicode, strutils, sequtils, tables
import ./canvas, ./runes, ./colors

# Simple 5x7 bitmask font for BigText
# Each character is 5 bits wide, 7 rows high.
# Encoded as 7 integers (one per row).
# Full alphabet A-Z, 0-9, and some symbols.

type 
    BigFont* = object
        name*: string
        height*: int
        spacing*: int
        glyphs*: Table[char, seq[string]]


proc parseFlf*(name: string, content: string): BigFont =
    let lines = content.splitLines()
    if lines.len < 1: return BigFont(name: name, height: 1, spacing: 1)

    # Header: flf2a$ 6 5 20 15 11
    # Height is index 1
    let header = lines[0].split()
    let height = parseInt(header[1])
    # let hardBlank = header[0][^1] # Usually '$' or '@'
    var commentLines = 0
    if header.len > 5:
        commentLines = parseInt(header[5])
    
    result = BigFont(name: name, height: height, spacing: 1)
    
    # Text starts after header + comments
    var idx = 1 + commentLines
    
    # Standard ASCII 32 .. 126
    for code in 32 .. 126:
        if idx + height > lines.len: break
        
        var glyph: seq[string] = @[]
        for i in 0 ..< height:
            var line = lines[idx + i]
            # Strip end markers (@ or #)
            # Standard: End with @ or @@.
            if line.endsWith("@@"):
                line = line[0 .. ^3]
            elif line.endsWith("@"):
                line = line[0 .. ^2]
            elif line.endsWith("##"):
                line = line[0 .. ^3]
            elif line.endsWith("#"):
                line = line[0 .. ^2]
                
            # Replace hardblanks here? For now keep simpler.
            glyph.add(line)
            
        result.glyphs[chr(code)] = glyph
        idx += height

const ANSI_SHADOW_DATA = staticRead("fonts/ansi_shadow.flf")
const SLANT_DATA = staticRead("fonts/slant.flf")

let AnsiShadowFont* = parseFlf("ANSI Shadow", ANSI_SHADOW_DATA)
let SlantFont* = parseFlf("Slant", SLANT_DATA)

proc drawBigText*(canvas: var Canvas, x, y: int, text: string, fg: TuiColor = colorDefault(), bg: TuiColor = colorDefault(), symbol: string = "", font: BigFont = SlantFont) =
    var curX = x
    
    for c in text.toUpperAscii():
        if font.glyphs.hasKey(c):
            let glyph = font.glyphs[c]
            
            # Draw Glyph
            for row in 0 ..< font.height:
                if row < glyph.len:
                    let line = glyph[row]
                    # We draw transparency: don't overwrite if space
                    var col = 0
                    for r in line.toRunes:
                        if r != " ".toRunes[0]:
                            canvas.drawChar(curX + col, y + row, r, fg, bg)
                        col += r.width.int
            
            # Calculate width of this glyph (max row length)
            var maxW = 0
            for row in 0 ..< font.height:
                if row < glyph.len:
                    maxW = max(maxW, glyph[row].toRunes.width.int)
            curX += maxW + font.spacing


import math

proc mixColors(c1, c2: TuiColor, t: float): TuiColor =
    # Linear interpolation between two RGB colors
    if c1.kind == Rgb and c2.kind == Rgb:
        let r = uint8(float(c1.r) * (1.0 - t) + float(c2.r) * t)
        let g = uint8(float(c1.g) * (1.0 - t) + float(c2.g) * t)
        let b = uint8(float(c1.b) * (1.0 - t) + float(c2.b) * t)
        return TuiColor(kind: Rgb, r: r, g: g, b: b)
    return c2

proc drawGaussianText*(canvas: var Canvas, x, y: int, text: string, coreColor: TuiColor, glowColor: TuiColor, font: BigFont = SlantFont) =
    # 1. Sparse Accumulation Buffer
    var intensityField = initTable[(int, int), float]()
    
    var curX = x
    for c in text.toUpperAscii():
        if font.glyphs.hasKey(c):
            let glyph = font.glyphs[c]
            
            var maxW = 0
            
            # Parse glyph into emitters
            for row in 0 ..< font.height:
                if row < glyph.len:
                    let line = glyph[row]
                    maxW = max(maxW, line.toRunes.width.int)
                    
                    var col = 0
                    for r in line.toRunes:
                        if r != " ".toRunes[0]:
                            # This is an emitter at (curX + col, y + row)
                            let ex = curX + col
                            let ey = y + row
                            
                            # Splat Kernel (3x3 Gaussian-ish)
                            intensityField[(ex, ey)] = intensityField.getOrDefault((ex, ey), 0.0) + 1.0
                            
                            # Neighbors (Cross)
                            let neighborInc = 0.4
                            intensityField[(ex+1, ey)] = intensityField.getOrDefault((ex+1, ey), 0.0) + neighborInc
                            intensityField[(ex-1, ey)] = intensityField.getOrDefault((ex-1, ey), 0.0) + neighborInc
                            intensityField[(ex, ey+1)] = intensityField.getOrDefault((ex, ey+1), 0.0) + neighborInc
                            intensityField[(ex, ey-1)] = intensityField.getOrDefault((ex, ey-1), 0.0) + neighborInc
                            
                            # Corners (Diagonals)
                            let cornerInc = 0.2
                            intensityField[(ex+1, ey+1)] = intensityField.getOrDefault((ex+1, ey+1), 0.0) + cornerInc
                            intensityField[(ex-1, ey-1)] = intensityField.getOrDefault((ex-1, ey-1), 0.0) + cornerInc
                            intensityField[(ex+1, ey-1)] = intensityField.getOrDefault((ex+1, ey-1), 0.0) + cornerInc
                            intensityField[(ex-1, ey+1)] = intensityField.getOrDefault((ex-1, ey+1), 0.0) + cornerInc

                        col += r.width.int
            
            curX += maxW + font.spacing

    # 2. Rasterization
    # Map intensity to usage
    for pos, val in intensityField:
        let (px, py) = pos
        let v = min(val, 2.0)
        
        var charToDraw = " "
        var fgColor = glowColor
        
        if v >= 1.5:
            charToDraw = "@" # Core hot spot
            fgColor = coreColor
        elif v >= 1.0:
            charToDraw = "%" # Strong glow
            fgColor = mixColors(glowColor, coreColor, 0.5)
        elif v >= 0.6:
            charToDraw = "*" # Medium glow
            fgColor = glowColor
        elif v >= 0.3:
            charToDraw = "." # Faint glow
            fgColor = glowColor
            
        if charToDraw != " ":
            canvas.drawChar(px, py, charToDraw.toRunes[0], fgColor, colorDefault())

proc getBigTextWidth*(text: string, font: BigFont = SlantFont): int =
    var total = 0
    for c in text.toUpperAscii():
        if font.glyphs.hasKey(c):
            var maxW = 0
            let glyph = font.glyphs[c]
            for row in 0 ..< font.height:
                if row < glyph.len:
                    maxW = max(maxW, glyph[row].toRunes.width.int)
            total += maxW + font.spacing
    return if total > 0: total - font.spacing else: 0
