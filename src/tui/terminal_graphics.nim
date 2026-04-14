import strutils, base64, os, terminal

# Protocol Detection
type
  GraphicsProtocol* = enum
    None,
    Kitty,
    Sixel,
    Iterm2 # iTerm2 has its own protocol too

proc detectGraphicsProtocol*(): GraphicsProtocol =
  # 1. Environment Heuristics
  let term = getEnv("TERM", "")
  let termProg = getEnv("TERM_PROGRAM", "")
  
  if term.contains("kitty"): return Kitty
  if termProg.contains("WezTerm"): return Kitty
  # Foot is a Wayland terminal with Sixel support
  if term.contains("foot"): return Sixel
  # mlterm
  if term.contains("mlterm"): return Sixel
  
  if termProg.contains("iTerm"): 
      # iTerm2 supports Inline Images (custom) and Sixel (sometimes)
      return Iterm2 
  
  return None

# Kitty Graphics Protocol
proc encodeKitty*(pngData: string, cols: int = 0, rows: int = 0, 
                  srcX: int = 0, srcY: int = 0, srcW: int = 0, srcH: int = 0,
                  z: int = 0): string =
  let b64 = encode(pngData)
  
  # Clean implementation
  result = ""
  var offset = 0
  while offset < b64.len:
      let chunk = b64.substr(offset, min(offset + 4096 - 1, b64.len - 1))
      let more = if offset + 4096 < b64.len: 1 else: 0
      
      result.add("\e_G")
      if offset == 0:
          result.add("f=100,a=T,") # f=100 (PNG), a=T (Transmit)
          if cols > 0: result.add("c=" & $cols & ",")
          if rows > 0: result.add("r=" & $rows & ",")
          # Source Rect (Cropping)
          if srcW > 0: result.add("w=" & $srcW & ",")
          if srcH > 0: result.add("h=" & $srcH & ",")
          if srcX > 0: result.add("x=" & $srcX & ",")
          if srcY > 0: result.add("y=" & $srcY & ",")
          # Z-Index (Default 0 is erased by text. Use !=0 to match persistence rules)
          if z != 0: result.add("z=" & $z & ",")
          # C=1: Do not move cursor (Critical for TUI to maintain layout control)
          result.add("C=1,")
      
      result.add("m=" & $more & ";")
      result.add(chunk)
      result.add("\e\\")
      offset += 4096
  return result

# Sixel Stub (Real Sixel encoding from PNG is complex)
# For now we will return empty or throw, but the detection is there.
proc encodeSixel*(pngData: string): string =
    # Placeholder: Real Sixels require pixel quantization and specific encoding.
    # We'd need a library or complex logic.
    return "" 

proc pathToString*(path: string): string =
  return readFile(path)

