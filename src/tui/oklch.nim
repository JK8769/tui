import math, colors

# OKLCH to sRGB conversion
# Reference: https://bottosson.github.io/posts/oklab/

type
    Oklch* = object
        l*, c*, h*: float # L [0, 1], C [0, 0.4], H [0, 360]
        a*: float # Alpha [0, 1]

proc oklch*(l, c, h: float, a: float = 1.0): Oklch =
    Oklch(l: l, c: c, h: h, a: a)

proc toRgb*(color: Oklch): TuiColor =
    let lVal = color.l
    let cVal = color.c
    let hVal = color.h * (PI / 180.0)

    let labA = lVal + cVal * 0.3963377774 * cos(hVal) + cVal * 0.2158037573 * sin(hVal)
    let labB = lVal + cVal * -0.1055613458 * cos(hVal) + cVal * -0.0638541728 * sin(hVal)
    let labC = lVal + cVal * -0.0894841775 * cos(hVal) + cVal * -1.2914855480 * sin(hVal)

    let lmsL = labA * labA * labA
    let lmsM = labB * labB * labB
    let lmsS = labC * labC * labC

    # LMS to Linear sRGB
    let rLin = +4.0767416621 * lmsL - 3.3077115913 * lmsM + 0.2309699292 * lmsS
    let gLin = -1.2684380046 * lmsL + 2.6097574011 * lmsM - 0.3413193965 * lmsS
    let bLin = -0.0041960863 * lmsL - 0.7034186147 * lmsM + 1.7076147010 * lmsS

    # Linear to sRGB (Gamma correction)
    proc gamma(v: float): uint8 =
        let clamped = max(0.0, min(1.0, v))
        let res = if clamped <= 0.0031308:
            12.92 * clamped
        else:
            1.055 * pow(clamped, 1.0 / 2.4) - 0.055
        return uint8(res * 255.0 + 0.5)

    return colorRgb(gamma(rLin), gamma(gLin), gamma(bLin))
