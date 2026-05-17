# Package
version       = "0.1.0"
author        = "JK"
description   = "A terminal UI framework for Nim — components, layout, theming, and rendering"
license       = "MIT"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"
requires "unicodedb >= 0.12.0"

# Tasks
task test, "Run all tests":
  exec "nim c -r --path:src tests/test_utf8.nim"
  exec "nim c -r --path:src tests/test_render.nim"
  exec "nim c -r --path:src tests/test_arrow_keys.nim"
  exec "nim c -r --path:src tests/test_paste.nim"
  exec "nim c -r --path:src tests/test_components.nim"
