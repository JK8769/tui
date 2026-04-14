import colors, oklch, tables, strutils

# Tailwind 4.0 OKLCH values (simplified representative samples)
# In a real implementation, we'd have the full 11-step scale for all 22 colors.
# I'll provide a base and a generator for the steps to avoid a 1000-line file.

type PaletteBase = object
    h: float
    c: float

const bases = {
  "red": PaletteBase(h: 25.0, c: 0.2),
  "orange": PaletteBase(h: 50.0, c: 0.18),
  "amber": PaletteBase(h: 70.0, c: 0.16),
  "yellow": PaletteBase(h: 90.0, c: 0.15),
  "lime": PaletteBase(h: 110.0, c: 0.18),
  "green": PaletteBase(h: 140.0, c: 0.16),
  "emerald": PaletteBase(h: 160.0, c: 0.16),
  "teal": PaletteBase(h: 180.0, c: 0.14),
  "cyan": PaletteBase(h: 210.0, c: 0.14),
  "sky": PaletteBase(h: 230.0, c: 0.14),
  "blue": PaletteBase(h: 250.0, c: 0.18),
  "indigo": PaletteBase(h: 270.0, c: 0.16),
  "violet": PaletteBase(h: 290.0, c: 0.18),
  "purple": PaletteBase(h: 310.0, c: 0.16),
  "fuchsia": PaletteBase(h: 330.0, c: 0.18),
  "pink": PaletteBase(h: 350.0, c: 0.18),
  "rose": PaletteBase(h: 10.0, c: 0.18),
  "slate": PaletteBase(h: 230.0, c: 0.02),
  "gray": PaletteBase(h: 230.0, c: 0.01),
  "zinc": PaletteBase(h: 230.0, c: 0.005),
  "neutral": PaletteBase(h: 0.0, c: 0.0),
  "stone": PaletteBase(h: 50.0, c: 0.01)
}.toTable

# Step mapping (Tailwind 50 -> 950)
# Step: 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950
const steps = [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950]

proc getTailwindL(step: int): float =
    # Map 50 -> 0.97, 500 -> 0.6, 950 -> 0.15 (Roughly)
    case step
    of 50: 0.97
    of 100: 0.93
    of 200: 0.87
    of 300: 0.78
    of 400: 0.68
    of 500: 0.58
    of 600: 0.48
    of 700: 0.38
    of 800: 0.28
    of 900: 0.18
    of 950: 0.12
    else: 0.5

type ColorResolver* = proc(name: string): TuiColor {.gcsafe.}
var resolver*: ColorResolver

proc color*(name: string): TuiColor =
    var cleanName = name.toLowerAscii().strip()

    if resolver != nil:
        let c = resolver(cleanName)
        if c.kind != Default: return c
    
    # 1. Handle raw oklch(...) strings
    if cleanName.startsWith("oklch("):
        try:
            let inner = cleanName[6..^2].replace(",", " ")
            let parts = inner.splitWhitespace()
            if parts.len >= 3:
                let l = parseFloat(parts[0])
                let c = parseFloat(parts[1])
                let h = parseFloat(parts[2])
                return oklch(l, c, h).toRgb()
        except:
            return colorDefault()

    # 2. Handle Tailwind prefixes
    if cleanName.startsWith("bg-"): cleanName = cleanName[3..^1]
    elif cleanName.startsWith("text-"): cleanName = cleanName[5..^1]
    elif cleanName.startsWith("border-"): cleanName = cleanName[7..^1]

    let parts = cleanName.split('-')
    if parts.len == 2:
        let colorName = parts[0]
        try:
            let step = parseInt(parts[1])
            if bases.hasKey(colorName):
                let base = bases[colorName]
                let l = getTailwindL(step)
                # Adjust chroma slightly for very light/dark steps to stay in gamut
                var c = base.c
                if step < 200: c *= 0.5
                elif step > 800: c *= 0.8
                
                return oklch(l, c, base.h).toRgb()
        except:
            discard

    return colorDefault()

# Helper for automatic high-contrast text (Black/White)
proc getContrastColor*(c: TuiColor): TuiColor =
    # In sRGB, we can use a simple luminance formula or just check OKLCH L
    # Since we use OKLCH for the palette, we can estimate contrast easily.
    # For now, let's just do a simple RGB luminance check since it's most robust for all TuiColors
    if c.kind == Rgb:
        let lum = (0.299 * c.r.float + 0.587 * c.g.float + 0.114 * c.b.float) / 255.0
        return if lum > 0.5: colorBlack() else: colorWhite()
    return colorWhite()
