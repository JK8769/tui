import unicode, strutils, sequtils, tables, math
import tui/[canvas, runes, colors]
import nimPNG, streams

# Basic 5x7 bitmask font for High-Fidelity Pixel Rendering
# (Transferred from big_text.nim)
proc getBlockFont*(): Table[char, seq[int]] =
    result = {
        'A': @[0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'B': @[0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        'C': @[0b01111, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b01111],
        'D': @[0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110],
        'E': @[0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        'F': @[0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        'G': @[0b01111, 0b10000, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111],
        'H': @[0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'I': @[0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        'J': @[0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100],
        'K': @[0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        'L': @[0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        'M': @[0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        'N': @[0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001],
        'O': @[0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'P': @[0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        'Q': @[0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10011, 0b01111],
        'R': @[0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        'S': @[0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        'T': @[0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        'U': @[0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'V': @[0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        'W': @[0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001],
        'X': @[0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        'Y': @[0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100],
        'Z': @[0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        ' ': @[0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000],
        '0': @[0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        '1': @[0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        '2': @[0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111],
        '3': @[0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110],
        '4': @[0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        '5': @[0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        '6': @[0b01110, 0b10000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        '7': @[0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        '8': @[0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        '9': @[0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110],
        '!': @[0b00100, 0b00100, 0b00100, 0b00100, 0b00000, 0b00000, 0b00100],
        '?': @[0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b00000, 0b00100],
        '.': @[0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00100],
        ':': @[0b00000, 0b00100, 0b00000, 0b00000, 0b00000, 0b00100, 0b00000],
        '-': @[0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000],
        '+': @[0b00000, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0b00000],
    }.toTable

proc mixColors(c1, c2: TuiColor, t: float): TuiColor =
    # Linear interpolation between two RGB colors
    if c1.kind == Rgb and c2.kind == Rgb:
        let r = uint8(float(c1.r) * (1.0 - t) + float(c2.r) * t)
        let g = uint8(float(c1.g) * (1.0 - t) + float(c2.g) * t)
        let b = uint8(float(c1.b) * (1.0 - t) + float(c2.b) * t)
        return TuiColor(kind: Rgb, r: r, g: g, b: b)
    return c2

# Helper: Rasterize intensity field to canvas
proc renderIntensityField(canvas: var Canvas, intensityField: Table[(int, int), float], x, y: int, coreColor, glowColor: TuiColor) =
    # Find bounds local to the field
    var minX = int.high
    var maxX = int.low
    var minY = int.high
    var maxY = int.low
    
    if intensityField.len == 0: return

    for k in intensityField.keys:
        minX = min(minX, k[0])
        maxX = max(maxX, k[0])
        minY = min(minY, k[1])
        maxY = max(maxY, k[1])
        
    let logicalMinY = minY div 2
    let logicalMaxY = (maxY + 1) div 2
    
    for py in logicalMinY .. logicalMaxY:
        for px in minX .. maxX:
            # Map back to field coordinates
            let iTop = intensityField.getOrDefault((px, py * 2), 0.0)
            let iBot = intensityField.getOrDefault((px, py * 2 + 1), 0.0)
            
            if iTop > 0.1 or iBot > 0.1:
                # Use Upper Half Block '▀'
                let cTop = if iTop > 1.2: coreColor 
                           else: mixColors(glowColor, colorDefault(), iTop)
                           
                let cBot = if iBot > 1.2: coreColor
                           else: mixColors(glowColor, colorDefault(), iBot)
                
                # Draw to canvas at offset (x, y)
                canvas.drawChar(x + px, y + py, "▀".toRunes[0], cTop, cBot)

proc drawPixelGaussianText*(canvas: var Canvas, x, y: int, text: string, coreColor: TuiColor, glowColor: TuiColor) =
    # 1. High-Res Accumulation Buffer (2x Height)
    var intensityField = initTable[(int, int), float]()
    let blockFont = getBlockFont() # 5x7 Bitmask Font
    
    var curX = 0 # Local X relative to start
    for c in text.toUpperAscii():
        if blockFont.hasKey(c):
            let glyph = blockFont[c]
            # Parse bitmask into emitters
            for row in 0 ..< 7: # Fixed height 7
                let rowData = glyph[row]
                for col in 0 ..< 5: # Fixed width 5
                    if (rowData and (1 shl (4 - col))) != 0:
                        # Emitter at (curX + col, row)
                        # Map to 2x grid: (ex, ey*2)
                        let ex = curX + col
                        let ey = row * 2
                        
                        # Splat Kernel (tuned for 5x7 blocks)
                        # Core
                        intensityField[(ex, ey)] = intensityField.getOrDefault((ex, ey), 0.0) + 1.5
                        intensityField[(ex, ey+1)] = intensityField.getOrDefault((ex, ey+1), 0.0) + 1.5
                        
                        # Neighbors (Cross)
                        let nInc = 0.6
                        intensityField[(ex+1, ey)] = intensityField.getOrDefault((ex+1, ey), 0.0) + nInc
                        intensityField[(ex-1, ey)] = intensityField.getOrDefault((ex-1, ey), 0.0) + nInc # Left
                        intensityField[(ex, ey-1)] = intensityField.getOrDefault((ex, ey-1), 0.0) + nInc # Top
                        intensityField[(ex, ey+2)] = intensityField.getOrDefault((ex, ey+2), 0.0) + nInc # Bottom
                        
                        # Diagonals / Soft Glow
                        let dInc = 0.3
                        intensityField[(ex+1, ey+1)] = intensityField.getOrDefault((ex+1, ey+1), 0.0) + dInc
                        intensityField[(ex-1, ey+1)] = intensityField.getOrDefault((ex-1, ey+1), 0.0) + dInc
            
            curX += 6 # Fixed spacing 5 + 1

    # 2. Rasterization
    renderIntensityField(canvas, intensityField, x, y, coreColor, glowColor)

proc getPixelTextWidth*(text: string): int =
    return text.len * 6 - 1

proc imageToAnsi*(path: string, coreColor, glowColor: TuiColor, scale: float = 1.0, width: int = 0, height: int = 0): Canvas =
    # Load PNG
    try:
        let content = readFile(path)
        let png = decodePNG32(content)
        if png == nil: return newCanvas(1, 1)

        var intensityField = initTable[(int, int), float]()
        
        # Heuristic: Check for alpha usage
        var hasAlpha = false
        for i in countup(3, png.data.len-1, 4):
            if png.data[i].uint8 < 255:
                hasAlpha = true
                break
        
        # Iterate pixels
        for y in 0 ..< png.height:
            for x in 0 ..< png.width:
                let idx = (y * png.width + x) * 4
                let r = png.data[idx].float / 255.0
                let g = png.data[idx+1].float / 255.0
                let b = png.data[idx+2].float / 255.0
                let a = png.data[idx+3].float / 255.0
                
                let lum = 0.2126*r + 0.7152*g + 0.0722*b
                
                # Determine "Intensity" (Presence)
                var val = 0.0
                if hasAlpha:
                    val = a
                else:
                    val = 1.0 - lum
                    
                if val > 0.1:
                    var fx, fy: int
                    
                    var targetW = width
                    var targetH = height
                    
                    # Aspect Ratio Calculation
                    if targetW > 0 and targetH == 0:
                        # W is fixed, H is dependent
                        # Ratio R = pngW / pngH
                        # Target H = targetW / R * correction
                        # Correction: Terminal cells are roughly 0.55 aspect (tall). 
                        # So we need fewer vertical cells.
                        targetH = int(float(targetW) / (float(png.width) / float(png.height)) * 0.55)
                    elif targetH > 0 and targetW == 0:
                         # H is fixed
                         targetW = int(float(targetH) * (float(png.width) / float(png.height)) / 0.55)

                    if targetW > 0 and targetH > 0:
                        # Fixed size mapping (Stretch to fit calculated or provided)
                        # Target Logical Grid is (targetW, targetH * 2)
                        fx = int((x.float / png.width.float) * targetW.float)
                        fy = int((y.float / png.height.float) * (targetH.float * 2.0))
                    else:
                        # Scale based mapping (Aspect ratio corrected)
                        fx = int(x.float * scale)
                        fy = int(y.float * scale * 2.0 * 0.55) 
                    
                    # Splat
                    let center = val * 2.0
                    intensityField[(fx, fy)] = intensityField.getOrDefault((fx, fy), 0.0) + center
                    
                    # Tiny glow
                    let nInc = val * 0.5
                    intensityField[(fx+1, fy)] = intensityField.getOrDefault((fx+1, fy), 0.0) + nInc
                    intensityField[(fx-1, fy)] = intensityField.getOrDefault((fx-1, fy), 0.0) + nInc
        
        # Determine canvas size
        var finalW = 0
        var finalH = 0
        
        # Recalculate aspect targets for canvas dimension
        var calcW = width
        var calcH = height
        if calcW > 0 and calcH == 0:
             calcH = int(float(calcW) / (float(png.width) / float(png.height)) * 0.55)
        elif calcH > 0 and calcW == 0:
             calcW = int(float(calcH) * (float(png.width) / float(png.height)) / 0.55)

        if calcW > 0 and calcH > 0:
            finalW = calcW
            finalH = calcH
        else:
            var maxX = 0
            var maxY = 0
            for k in intensityField.keys:
                maxX = max(maxX, k[0])
                maxY = max(maxY, k[1])
            finalW = maxX + 1
            finalH = (maxY + 1) div 2 + 1
            
        result = newCanvas(finalW, finalH)
        
        renderIntensityField(result, intensityField, 0, 0, coreColor, glowColor)
    except:
        return newCanvas(1, 1)
