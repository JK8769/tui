import ./colors

type
  # We move Spacing from component.nim mostly to here, or replicate it
  # Since Style is a property of Component, we can define Style properties
  
  Spacing* = object
    top*, right*, bottom*, left*: int

  Style* = ref object
    # Foreground / Text Color
    fg*: TuiColor
    # Background Color (if any)
    bg*: TuiColor
    # Border Color
    border*: TuiColor
    
    # Dimensions (Overrides)
    padding*: Spacing
    margin*: Spacing
    
proc newStyle*(): Style =
    result = Style(
        fg: colorWhite(),
        bg: colorDefault(), 
        border: colorWhite() # Default
    )
    
proc merge*(base: Style, override: Style): Style =
    # CSS cascading logic
    result = newStyle()
    result.fg = if override.fg != colorDefault(): override.fg else: base.fg
    result.bg = if override.bg != colorDefault(): override.bg else: base.bg
    result.border = if override.border != colorDefault(): override.border else: base.border
