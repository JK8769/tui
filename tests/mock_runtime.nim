## Shared mock RuntimeCtx for component tests.
## Records every draw/emit call so tests can assert on what a component did.

import std/unicode
import tui/runtime

type
  DrawOp* = enum
    doRune, doString, doBytes

  DrawCall* = object
    op*: DrawOp
    x*, y*: int
    rune*: Rune
    text*: string
    style*: Style
    bytes*: seq[byte]

  Recorder* = ref object
    calls*: seq[DrawCall]

proc newRecorder*(): Recorder = Recorder(calls: @[])

proc newMockCtx*(rec: Recorder): RuntimeCtx =
  result = RuntimeCtx()
  result.drawRune = proc(x, y: int, r: Rune, s: Style) =
    rec.calls.add DrawCall(op: doRune, x: x, y: y, rune: r, style: s)
  result.drawString = proc(x, y: int, text: string, s: Style) =
    rec.calls.add DrawCall(op: doString, x: x, y: y, text: text, style: s)
  result.emitBytes = proc(data: openArray[byte]) =
    rec.calls.add DrawCall(op: doBytes, bytes: @data)
