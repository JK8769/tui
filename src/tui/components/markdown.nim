## <Markdown> — streaming markdown with inline styling.
##
##   <Markdown max="1000"/>
##   <Markdown content="# hello\n\n**bold** and *italic* and `code`"/>
##
## Attrs:
##   content="..."      initial markdown source; can be mutated at runtime
##   max="N"            max *source lines* retained; older ones drop off (default 1000)
##   fg/bg/bold/...     default style applied where markdown doesn't override
##
## Runtime:
##   m.append("more text")    # concatenate to buffer, parse new lines
##   m.setContent("fresh")    # replace buffer entirely, reparse
##   m.clear()                # empty the buffer
##
## Supports a deliberately small subset that covers chat-style output:
##   # heading            -> bold+cyan full-line
##   ```language          -> toggles code-block fencing (yellow+dim lines)
##   **bold**             -> bold runs within prose lines
##   *italic*             -> italic runs within prose lines
##   `inline code`        -> dim run within prose lines
##
## Rendering is bottom-aligned like <Log> (show the tail that fits). Lines
## longer than `rect.w` are soft-wrapped at the rune boundary — no word-
## aware breaking yet. The visible rows are recomputed every render, so
## changing `rect.w` through a resize Just Works without explicit reflow.

import std/[strutils, unicode, tables]
import ttml/types, ../runtime

const DefaultMaxLines* = 1000

type
  StyledRun* = object
    text*: string
    style*: Style

  MarkdownLine* = seq[StyledRun]

  Markdown* = ref object of Component
    buffer*: string               ## raw source, mutated via append/setContent
    lines*: seq[MarkdownLine]     ## parsed styled runs, one entry per source line
    defaultStyle*: Style
    maxLines*: int
    inCodeBlock*: bool            ## parser state carried across append() calls

# ── Style presets (rebuilt from defaultStyle on each call so fg/bg defaults
# propagate) ────────────────────────────────────────────────────────────────

proc headingStyle(base: Style): Style =
  result = base
  result.fg = parseColor("cyan")
  result.bold = true

proc codeBlockStyle(base: Style): Style =
  result = base
  result.fg = parseColor("yellow")

proc inlineCodeStyle(base: Style): Style =
  result = base
  result.fg = parseColor("yellow")

proc boldStyle(base: Style): Style =
  result = base
  result.bold = true

proc italicStyle(base: Style): Style =
  result = base
  result.italic = true

# ── Parser ──────────────────────────────────────────────────────────────────

proc parseInline(text: string, base: Style): MarkdownLine =
  ## Walk a single logical line, splitting into styled runs on `**`, `*`, ` ` `.
  ## Toggle flags don't nest — a second `*` closes italic even if inside bold,
  ## matching the zen/ui/markdown_component behavior this file supersedes.
  var acc = ""
  var bold = false
  var italic = false
  var inCode = false
  var i = 0

  proc flushRun(dst: var MarkdownLine, text: string, base: Style,
                bold, italic, inCode: bool) =
    if text.len == 0: return
    var s = base
    if bold:   s = boldStyle(s)
    if italic: s = italicStyle(s)
    if inCode: s = inlineCodeStyle(s)
    dst.add StyledRun(text: text, style: s)

  while i < text.len:
    # ** toggles bold (must check before single *)
    if i + 1 < text.len and text[i] == '*' and text[i+1] == '*':
      flushRun(result, acc, base, bold, italic, inCode)
      acc = ""
      bold = not bold
      i += 2
    elif text[i] == '*':
      flushRun(result, acc, base, bold, italic, inCode)
      acc = ""
      italic = not italic
      i += 1
    elif text[i] == '`':
      flushRun(result, acc, base, bold, italic, inCode)
      acc = ""
      inCode = not inCode
      i += 1
    else:
      acc.add text[i]
      i += 1

  flushRun(result, acc, base, bold, italic, inCode)

proc parseLine(md: Markdown, line: string): MarkdownLine =
  ## Parse a single source line into styled runs, honoring block state.
  ## Mutates `md.inCodeBlock` when a fence is crossed.
  if line.startsWith("```"):
    md.inCodeBlock = not md.inCodeBlock
    return @[StyledRun(text: line, style: codeBlockStyle(md.defaultStyle))]
  if md.inCodeBlock:
    return @[StyledRun(text: line, style: codeBlockStyle(md.defaultStyle))]
  if line.startsWith("# "):
    return @[StyledRun(text: line, style: headingStyle(md.defaultStyle))]
  return parseInline(line, md.defaultStyle)

# ── Factory ─────────────────────────────────────────────────────────────────

proc newMarkdown*(node: TtmlNode): Component =
  var maxL = DefaultMaxLines
  if node.attrs.hasKey("max"):
    try: maxL = max(1, parseInt(node.attrs["max"].strip))
    except CatchableError: maxL = DefaultMaxLines
  let md = Markdown(
    buffer: "",
    lines: @[],
    defaultStyle: styleFromAttrs(node),
    maxLines: maxL,
    inCodeBlock: false,
  )
  if node.attrs.hasKey("content"):
    md.buffer = node.attrs["content"]
    for raw in md.buffer.split('\n'):
      md.lines.add md.parseLine(raw)
  result = md

# ── Runtime API ─────────────────────────────────────────────────────────────

proc trimToMax(md: Markdown) =
  if md.lines.len > md.maxLines:
    let drop = md.lines.len - md.maxLines
    md.lines = md.lines[drop .. ^1]

proc append*(md: Markdown, text: string) =
  ## Concatenate text to the buffer and parse any newly-complete lines.
  ## Trailing content without a newline is held back until the next append.
  ## Use this for batch-style writes where each call delivers whole lines.
  ## For char-level streaming where tokens arrive mid-line, use `push`.
  if text.len == 0: return
  md.buffer.add text
  # Walk the buffer forward, parsing each full line we haven't parsed yet.
  # A simple strategy: re-split the buffer and diff against existing lines.
  # For streaming workloads the buffer grows monotonically so this is cheap
  # in practice; swap for a true incremental parser later if needed.
  let rawLines = md.buffer.split('\n')
  let fullyParsed = max(0, md.lines.len)
  for i in fullyParsed ..< rawLines.len - 1:
    md.lines.add md.parseLine(rawLines[i])
    md.trimToMax()

proc push*(md: Markdown, text: string) =
  ## Stream-friendly write: appends `text` to the buffer and keeps `md.lines`
  ## in sync even when the arriving fragment doesn't end in `\n`. The current
  ## "open" last line is reparsed in place on each call; embedded newlines
  ## finalise prior lines and start fresh ones. O(|text| + |open line|) per
  ## call — cheap for normal prose, and unlike `append` nothing is held back
  ## invisibly. Use this for LLM token streaming.
  if text.len == 0: return
  # Locate the start of the currently-open line in the existing buffer (the
  # span after the last '\n', or 0 if the buffer has none / is empty).
  var openStart = md.buffer.len
  while openStart > 0 and md.buffer[openStart - 1] != '\n': dec openStart
  # Count finalised lines that precede it — these stay put.
  var stableLines = 0
  for i in 0 ..< openStart:
    if md.buffer[i] == '\n': inc stableLines
  # If we previously parsed the open line, undo its effect on `inCodeBlock`
  # so the reparse below starts from the right state. The only line kind
  # that mutates the flag is a ```-prefixed fence (toggle).
  if md.lines.len > stableLines:
    let openText = md.buffer.substr(openStart)
    if openText.startsWith("```"):
      md.inCodeBlock = not md.inCodeBlock
  md.lines.setLen(stableLines)
  md.buffer.add text
  # Reparse the new tail — the old open line extended with `text`, plus any
  # lines that split out of it.
  let tail = md.buffer.substr(openStart)
  for raw in tail.split('\n'):
    md.lines.add md.parseLine(raw)
  md.trimToMax()

proc setContent*(md: Markdown, text: string) =
  ## Replace the buffer outright and re-parse from scratch.
  md.buffer = text
  md.lines = @[]
  md.inCodeBlock = false
  for raw in md.buffer.split('\n'):
    md.lines.add md.parseLine(raw)
  md.trimToMax()

proc clear*(md: Markdown) =
  md.buffer = ""
  md.lines = @[]
  md.inCodeBlock = false

proc lineCount*(md: Markdown): int = md.lines.len

# ── Render helpers ──────────────────────────────────────────────────────────

proc runeLen(s: string): int =
  for _ in s.runes: inc result

proc wrapLine(line: MarkdownLine, width: int): seq[MarkdownLine] =
  ## Break a single styled line into visual rows of at most `width` runes,
  ## preserving the styled-run boundaries.
  if width <= 0: return @[line]
  var current: MarkdownLine
  var used = 0
  for run in line:
    var pending = ""
    for r in run.text.runes:
      if used >= width:
        if pending.len > 0:
          current.add StyledRun(text: pending, style: run.style)
          pending = ""
        result.add current
        current = @[]
        used = 0
      pending.add $r
      used += 1
    if pending.len > 0:
      current.add StyledRun(text: pending, style: run.style)
  if current.len > 0:
    result.add current

proc allVisualLines*(md: Markdown, width: int): seq[MarkdownLine] =
  ## Wrap every source line into visual rows. Exposed for tests.
  for line in md.lines:
    if line.len == 0:
      result.add @[]
    else:
      for wrapped in wrapLine(line, width):
        result.add wrapped

# ── Render ──────────────────────────────────────────────────────────────────

method render*(c: Markdown, ctx: RuntimeCtx) {.gcsafe.} =
  if c.lines.len == 0 or c.rect.w <= 0 or c.rect.h <= 0: return
  if ctx.drawString == nil: return
  let visual = c.allVisualLines(c.rect.w)
  if visual.len == 0: return
  let startIdx = max(0, visual.len - c.rect.h)
  let shown = visual.len - startIdx
  var y = c.rect.y + max(0, c.rect.h - shown)
  for i in startIdx ..< visual.len:
    if y >= c.rect.y + c.rect.h: break
    var x = c.rect.x
    for run in visual[i]:
      if run.text.len == 0: continue
      ctx.drawString(x, y, run.text, run.style)
      x += run.text.runeLen
    inc y

method naturalHeight*(c: Markdown, w: int): int {.gcsafe.} =
  ## Wrapped visual-line count at the given width, capped at maxLines (the
  ## same retention bound the runtime API enforces). Floors at 1 so an empty
  ## block still claims a row when content-sized.
  if w <= 0: return 1
  let visual = c.allVisualLines(w)
  max(1, min(visual.len, c.maxLines))

proc registerMarkdownComponents*(r: Registry) =
  r.registerTag("Markdown", newMarkdown)
