import colors, palette, oklch

type
  Theme* = object
    # Standard roles (Internal engine)
    borderFocused*: TuiColor
    borderDefault*: TuiColor
    dividerHighlight*: TuiColor

    # DaisyUI Core
    primary*: TuiColor
    primaryContent*: TuiColor
    secondary*: TuiColor
    secondaryContent*: TuiColor
    accent*: TuiColor
    accentContent*: TuiColor
    neutral*: TuiColor
    neutralContent*: TuiColor

    # Base Colors
    base100*: TuiColor
    base200*: TuiColor
    base300*: TuiColor
    baseContent*: TuiColor

    # Feedback Colors
    info*: TuiColor
    infoContent*: TuiColor
    success*: TuiColor
    successContent*: TuiColor
    warning*: TuiColor
    warningContent*: TuiColor
    error*: TuiColor
    errorContent*: TuiColor

    # Internal aliases
    active*: TuiColor
    inactive*: TuiColor

# Default Theme (Synthesized from requested DaisyUI roles)
proc defaultTheme*(): Theme =
    let b1 = oklch(0.30857, 0.023, 264.149).toRgb()
    let b2 = oklch(0.28036, 0.019, 264.182).toRgb()
    let b3 = oklch(0.26346, 0.018, 262.177).toRgb()
    let bc = oklch(0.82901, 0.031, 222.959).toRgb()

    let p = oklch(0.86133, 0.141, 139.549).toRgb()
    let pc = oklch(0.17226, 0.028, 139.549).toRgb()
    let s = oklch(0.73375, 0.165, 35.353).toRgb()
    let sc = oklch(0.14675, 0.033, 35.353).toRgb()
    let a = oklch(0.74229, 0.133, 311.379).toRgb()
    let ac = oklch(0.14845, 0.026, 311.379).toRgb()

    let n = oklch(0.24731, 0.02, 264.094).toRgb()
    let nc = oklch(0.82901, 0.031, 222.959).toRgb()

    let info = oklch(0.86078, 0.142, 206.182).toRgb()
    let infoC = oklch(0.17215, 0.028, 206.182).toRgb()
    let success = oklch(0.86171, 0.142, 166.534).toRgb()
    let successC = oklch(0.17234, 0.028, 166.534).toRgb()
    let warning = oklch(0.86163, 0.142, 94.818).toRgb()
    let warningC = oklch(0.17232, 0.028, 94.818).toRgb()
    let error = oklch(0.82418, 0.099, 33.756).toRgb()
    let errorC = oklch(0.16483, 0.019, 33.756).toRgb()

    result = Theme(
        borderFocused: p,
        borderDefault: pc,
        dividerHighlight: a,

        primary: p,
        primaryContent: pc,
        secondary: s,
        secondaryContent: sc,
        accent: a,
        accentContent: ac,
        neutral: n,
        neutralContent: nc,

        base100: b1,
        base200: b2,
        base300: b3,
        baseContent: bc,

        info: info,
        infoContent: infoC,
        success: success,
        successContent: successC,
        warning: warning,
        warningContent: warningC,
        error: error,
        errorContent: errorC,

        active: info,
        inactive: b3
    )

proc modernDarkTheme*(): Theme =
    let b1 = oklch(0.2533, 0.016, 252.42).toRgb()
    let b2 = oklch(0.2326, 0.014, 253.1).toRgb()
    let b3 = oklch(0.2115, 0.012, 254.09).toRgb()
    let bc = oklch(0.97807, 0.029, 256.847).toRgb()

    #let p = oklch(0.58, 0.233, 277.117).toRgb()
    let p = oklch(0.86133, 0.141, 139.549).toRgb()
    let pc = oklch(0.96, 0.018, 272.314).toRgb()
    let s = oklch(0.65, 0.241, 354.308).toRgb()
    let sc = oklch(0.94, 0.028, 342.258).toRgb()
    let a = oklch(0.77, 0.152, 181.912).toRgb()
    let ac = oklch(0.38, 0.063, 188.416).toRgb()

    let n = oklch(0.14, 0.005, 285.823).toRgb()
    let nc = oklch(0.92, 0.004, 286.32).toRgb()

    let info = oklch(0.74, 0.16, 232.661).toRgb()
    let infoC = oklch(0.29, 0.066, 243.157).toRgb()
    let success = oklch(0.76, 0.177, 163.223).toRgb()
    let successC = oklch(0.37, 0.077, 168.94).toRgb()
    let warning = oklch(0.82, 0.189, 84.429).toRgb()
    let warningC = oklch(0.41, 0.112, 45.904).toRgb()
    let error = oklch(0.71, 0.194, 13.428).toRgb()
    let errorC = oklch(0.27, 0.105, 12.094).toRgb()

    result = Theme(
        borderFocused: p,
        borderDefault: pc,
        dividerHighlight: a,

        primary: p,
        primaryContent: pc,
        secondary: s,
        secondaryContent: sc,
        accent: a,
        accentContent: ac,
        neutral: n,
        neutralContent: nc,

        base100: b1,
        base200: b2,
        base300: b3,
        baseContent: bc,

        info: info,
        infoContent: infoC,
        success: success,
        successContent: successC,
        warning: warning,
        warningContent: warningC,
        error: error,
        errorContent: errorC,

        active: info,
        inactive: b3
    )

var activeTheme* = modernDarkTheme()

proc setTheme*(theme: Theme) =
  activeTheme = theme

# Resolve color by name (DaisyUI semantic -> activeTheme property)
proc resolve*(name: string): TuiColor =
    case name
    of "primary": activeTheme.primary
    of "primary-content": activeTheme.primaryContent
    of "secondary": activeTheme.secondary
    of "secondary-content": activeTheme.secondaryContent
    of "accent": activeTheme.accent
    of "accent-content": activeTheme.accentContent
    of "neutral": activeTheme.neutral
    of "neutral-content": activeTheme.neutralContent
    of "base-100": activeTheme.base100
    of "base-200": activeTheme.base200
    of "base-300": activeTheme.base300
    of "base-content": activeTheme.baseContent
    of "info": activeTheme.info
    of "info-content": activeTheme.infoContent
    of "success": activeTheme.success
    of "success-content": activeTheme.successContent
    of "warning": activeTheme.warning
    of "warning-content": activeTheme.warningContent
    of "error": activeTheme.error
    of "error-content": activeTheme.errorContent
    else: colorDefault()

# Register resolver in palette
palette.resolver = proc(name: string): TuiColor {.gcsafe.} =
    return resolve(name)
