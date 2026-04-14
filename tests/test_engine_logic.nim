import tui/[engine, canvas, component, colors]
import strutils, terminal, unicode

# Helper to capture stdout might be hard in pure Nim tests without redirecting.
# For now, we will test the logic by manually exercising the engine
# and observing if it crashes or produces unexpected internal state.

import std/unittest

suite "TuiEngine Tests":
  test "Engine initialization":
    let engine = newTuiEngine(80, 24)
    check engine.width == 80
    check engine.height == 24
    check engine.current.grid.len == 24
    check engine.current.grid[0].len == 80

  test "Reconcile grouping logic":
    # We want to verify that reconcile only writes what's needed.
    # Since reconcile writes directly to stdout, we can't easily capture it
    # without os-level redirection. 
    # But we can verify that current becomes previous after reconcile.
    
    let engine = newTuiEngine(10, 2)
    discard engine.current.drawString(0, 0, "Hello", colorRed())
    discard engine.current.drawString(0, 1, "World", colorBlue())
    
    # Run reconcile (will write to stdout, which is fine for a test run)
    engine.reconcile()
    
    # Check that previous matches what we drew
    # Since buffers swapped, previous now holds the "Hello"/"World" frame.
    check engine.previous.grid[0][0].c == Rune('H')
    check engine.previous.grid[1][0].c == Rune('W')
        
  test "Reconcile partial update":
    let engine = newTuiEngine(10, 1)
    discard engine.current.drawString(0, 0, "ABCDEFGHIJ")
    engine.reconcile()
    
    # Change only one char
    # Since engine swaps buffers and expects full redraw (or we must manually restore),
    # we redraw the base string to simulate the next frame.
    discard engine.current.drawString(0, 0, "ABCDEFGHIJ")
    engine.current.grid[0][5].c = Rune('X')
    engine.reconcile()
    
    check engine.previous.grid[0][5].c == Rune('X')
    check engine.previous.grid[0][4].c == Rune('E')

  test "Wide character handling":
    let engine = newTuiEngine(10, 1)
    # ☯ (U+262F) is often width 2 in many terminals, but width(Rune) will tell us.
    let r = Rune(0x1F600) # 😀 (Grinning Face), definitely width 2
    engine.current.drawChar(0, 0, r)
    # drawChar doesn't clear the next cell currently.
    
    engine.reconcile()
    check engine.previous.grid[0][0].c == r
    
    # Verify what happens at x=1
    # Currently it's a space. Reconcile will write it.
    check engine.previous.grid[0][1].c == Rune(32)
