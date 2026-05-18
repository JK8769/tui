# Package
version       = "0.1.0"
author        = "JK"
description   = "A terminal UI framework for Nim — components, layout, theming, and rendering"
license       = "MIT"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"
requires "unicodedb >= 0.12.0"
# QRgen for the <QR> component (one of the standard tags moved here
# from ttml as part of the rendering / spec split).
requires "QRgen >= 3.0.0"
# ttml is the markup spec. tui implements the renderer FOR that spec —
# it imports ttml's types (TtmlNode, Action, Trigger, etc.) but ttml
# never imports tui. One-way dependency: spec ← renderer.
requires "https://github.com/JK8769/ttml.git >= 0.2.0"

# Tasks
task test, "Run all tests":
  # Original tui tests. `test_arrow_keys` is interactive (needs a real
  # TTY) — excluded from the default task; run it manually when
  # validating keyboard input handling.
  exec "nim c -r --path:src tests/test_utf8.nim"
  exec "nim c -r --path:src tests/test_render.nim"
  exec "nim c -r --path:src tests/test_paste.nim"
  exec "nim c -r --path:src tests/test_components.nim"
  # Moved from ttml as part of the rendering-out-of-spec split.
  # runtime + widths + all standard-tag component impls now live in tui;
  # their tests follow.
  exec "nim c -r --path:src --path:tests tests/test_widths.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_text.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_rule.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_box.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_icon.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_qr.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_canvas.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_input.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_input_box.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_list.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_table.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_log.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_image.nim"
  exec "nim c -r --path:src --path:tests tests/test_component_markdown.nim"
  exec "nim c -r --path:src --path:tests tests/test_content_sized.nim"
  exec "nim c -r --path:src --path:tests tests/test_scrollable_box.nim"
  exec "nim c -r --path:src --path:tests tests/test_input_box_slots.nim"
