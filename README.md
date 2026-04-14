# tui

A terminal UI framework for Nim. Components, layout, theming, and diff-based rendering.

## Features

- **Component system** — Base class with render/tick/handleEvent/resize lifecycle. Build your own components or use built-in ones (Pane, InputWidget, BujuLayout).
- **Canvas rendering** — Grid-based cell buffer with Unicode rune support, colors (ANSI, 256, RGB), and styles. Double-buffered diff engine only redraws changed cells.
- **Event handling** — Keyboard, mouse, paste, resize, escape sequences. Raw terminal mode with proper cleanup.
- **Layout** — Flex-like layout via [buju](https://github.com/nicholasgasior/buju.nim) integration. Row/column containers, alignment, gap, sizing.
- **TTML markup** — XML-based UI description language with a tag registry for custom components.
- **Theming** — DaisyUI-inspired semantic color roles. OKLCH color space with Tailwind 4.0 palette.
- **Input widget** — Multi-line text input with undo/redo, selection, clipboard, word movement, and hints.
- **Text rendering** — FIGlet font rendering, pixel art (5x7 bitmask font), ANSI art.
- **Graphics protocol** — Kitty, Sixel, and iTerm2 inline image detection.

## Install

```bash
nimble install tui
```

Or from source:

```bash
git clone https://github.com/user/tui.git
cd tui
nimble develop
```

## Quick Start

```nim
import tui/[canvas, colors, engine, component, events, terms, keys]

# Create a canvas and draw
var canvas = newCanvas(80, 24)
discard canvas.drawString(2, 1, "Hello, TUI!", colorGreen())

# Create the rendering engine
var eng = newTuiEngine(80, 24)

# Enter raw mode, render, restore
enterRawMode()
defer: exitRawMode()
eng.render(myRootComponent)
```

## Modules

| Module | Purpose |
|--------|---------|
| `canvas` | Grid-based cell buffer, drawString, drawChar, blit |
| `colors` | TuiColor type (Default, Standard, 256, RGB) |
| `component` | Base Component class (hierarchy, render, events) |
| `engine` | Double-buffered rendering with diff reconciliation |
| `events` | TuiEvent discriminated union (Key, Mouse, Paste, Resize, ...) |
| `keys` | Key constants (CTRL_*, ESC, ENTER, arrows) |
| `terms` | Raw mode, mouse tracking, escape sequence parsing |
| `input` | InputWidget — full text editor in a component |
| `text` | Text buffer with visual line wrapping |
| `pane` | Pane component — titled border container |
| `ttml` | XML markup parser with tag registry |
| `layout_buju` | Flex layout wrapper (requires buju) |
| `layout_dsl` | DSL macros for declarative layout |
| `style` | Style object (fg, bg, padding, margin) |
| `theme` | DaisyUI semantic theme with OKLCH colors |
| `palette` | Tailwind 4.0 OKLCH color palette |
| `oklch` | OKLCH to RGB color conversion |
| `signals` | Signal/listener pattern for reactive updates |
| `runes` | Unicode rune handling and width calculation |
| `ansi_art` | Pixel/block font rendering |
| `ansi_text` | FIGlet text rendering |
| `terminal_graphics` | Graphics protocol detection (Kitty, Sixel, iTerm2) |

## Component Lifecycle

```
render(canvas)     — draw to canvas
handleEvent(ev)    — process input, return true if consumed
tick(dt)           — update state (called each frame)
resize(w, h)       — adapt to new dimensions
```

## TTML Example

```nim
import tui/ttml

registerStandardComponents()

let layout = parseTtml("""
  <Layout>
    <Pane split="vertical">
      <Pane title="Left">
        <!-- your component here -->
      </Pane>
      <Pane title="Right">
        <!-- your component here -->
      </Pane>
    </Pane>
  </Layout>
""")
```

## Requirements

- Nim >= 2.0
- POSIX terminal (macOS, Linux)

## License

MIT
