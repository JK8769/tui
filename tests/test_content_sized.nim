## Tests for G1 — content-sized flex children.
##
## Two surfaces:
##   1. The `naturalHeight(w)` / `naturalWidth(h)` base + per-component
##      overrides. Each component declares its intrinsic size at a given
##      cross-axis dimension.
##   2. The Box layout integration: `h="content"` / `w="content"` children
##      get sized via the natural-size method instead of sharing the flex
##      remainder.
##
## Coverage matches the SPEC.md (G1 — Recommended resolution) so the spec
## and tests stay in lockstep.

import std/[unittest, strutils, strtabs]
import tui/runtime
import ttml/[parser, types]
import tui/components/[box, text, markdown, log, rule, spinner]
import mock_runtime

# ── Component-level naturalHeight ───────────────────────────────────

suite "naturalHeight — base default":
  test "base Component returns 1":
    # A component with no override falls through to the base method.
    let c = Component(node: nil, rect: rect(0, 0, 10, 5))
    check c.naturalHeight(10) == 1
    check c.naturalWidth(5) == 1

  test "Text uses base default of 1":
    let reg = newRegistry()
    reg.registerTextComponents()
    let c = reg.build(parseDoc("<Text content=\"hello\"/>"))
    check c.naturalHeight(20) == 1

  test "Rule uses base default of 1":
    let reg = newRegistry()
    reg.registerRuleComponents()
    let c = reg.build(parseDoc("<Rule/>"))
    check c.naturalHeight(20) == 1

  test "Spinner uses base default of 1":
    let reg = newRegistry()
    reg.registerSpinnerComponents()
    let c = reg.build(parseDoc("<Spinner active=\"\"/>"))
    check c.naturalHeight(20) == 1

suite "naturalHeight — Markdown":
  test "single line of plain text → 1":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc("<Markdown content=\"hello world\"/>")))
    check m.naturalHeight(20) == 1

  test "three source lines → 3":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc(
      "<Markdown content=\"a&#10;b&#10;c\"/>")))
    check m.naturalHeight(20) == 3

  test "long line wraps and adds visual rows":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc(
      "<Markdown content=\"abcdefghijklmnopqrstuvwxyz\"/>")))
    # 26 runes wrapped at width 10 → 3 visual rows
    check m.naturalHeight(10) == 3

  test "empty Markdown floors at 1":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc("<Markdown/>")))
    check m.naturalHeight(20) == 1

  test "max cap honored":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc(
      "<Markdown max=\"5\" content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f&#10;g\"/>")))
    # 7 source lines, max=5 → height capped at 5
    check m.naturalHeight(20) == 5

  test "zero width returns 1 (avoids div-by-zero)":
    let reg = newRegistry()
    reg.registerMarkdownComponents()
    let m = Markdown(reg.build(parseDoc("<Markdown content=\"hi\"/>")))
    check m.naturalHeight(0) == 1

suite "naturalHeight — Log":
  test "empty Log floors at 1":
    let reg = newRegistry()
    reg.registerLogComponents()
    let l = Log(reg.build(parseDoc("<Log/>")))
    check l.naturalHeight(20) == 1

  test "Log with N lines → N":
    let reg = newRegistry()
    reg.registerLogComponents()
    let l = Log(reg.build(parseDoc("<Log/>")))
    l.append(@["one", "two", "three"])
    check l.naturalHeight(20) == 3

  test "Log with > max lines caps at max":
    let reg = newRegistry()
    reg.registerLogComponents()
    let l = Log(reg.build(parseDoc("<Log max=\"3\"/>")))
    for s in @["a", "b", "c", "d", "e"]: l.append(s)
    check l.lines.len == 3   # retention enforced
    check l.naturalHeight(20) == 3

# ── Box recursive naturalHeight ─────────────────────────────────────

suite "naturalHeight — Box recursive":
  test "empty Box returns 1 (or 3 with border)":
    let reg = newRegistry()
    reg.registerBoxComponents()
    let b1 = reg.build(parseDoc("<Box class=\"flex-col\"/>"))
    check b1.naturalHeight(20) == 1
    let b2 = reg.build(parseDoc("<Box border=\"\" class=\"flex-col\"/>"))
    check b2.naturalHeight(20) == 3

  test "flex-col Box sums children heights":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    reg.registerMarkdownComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text content=\"a\"/>" &        # 1
      "<Markdown content=\"x&#10;y\"/>" & # 2
      "<Text content=\"b\"/>" &        # 1
      "</Box>"))
    check b.naturalHeight(20) == 4

  test "flex-col Box with explicit h= honors the hint":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"5\" content=\"explicit\"/>" &
      "<Text content=\"natural\"/>" &
      "</Box>"))
    check b.naturalHeight(20) == 6  # 5 + 1

  test "flex-row Box maxes children heights":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    reg.registerMarkdownComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-row\">" &
      "<Text content=\"a\"/>" &          # 1
      "<Markdown content=\"x&#10;y&#10;z\"/>" &  # 3 — but cross axis is whole inner width
      "</Box>"))
    # In flex-row, each child sees innerW (or full w for now); Markdown
    # reports its natural height at that width. The Box reports the MAX
    # of children's natural heights so the tallest fits.
    check b.naturalHeight(20) >= 3

  test "border adds 2 to height":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box border=\"\" class=\"flex-col\">" &
      "<Text content=\"a\"/>" &
      "</Box>"))
    check b.naturalHeight(20) == 3   # 1 (Text) + 2 (border)

  test "nested boxes — Box of Boxes":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "  <Box class=\"flex-col\">" &
      "    <Text content=\"inner1\"/>" &
      "    <Text content=\"inner2\"/>" &
      "  </Box>" &
      "  <Text content=\"outer\"/>" &
      "</Box>"))
    # Inner box: 2. Outer: 2 + 1 = 3.
    check b.naturalHeight(20) == 3

# ── Box layout with h="content" children ────────────────────────────

suite "Box layout — h=content sizes child to natural":
  test "single h=content Text gets 1 row":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"content\" content=\"hi\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    # Trigger layout
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.h == 1

  test "h=content Markdown gets wrapped-line count":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerMarkdownComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Markdown h=\"content\" content=\"a&#10;b&#10;c\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.h == 3

  test "mixed: explicit + h=content + flex":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    reg.registerMarkdownComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"3\" content=\"top\"/>" &              # explicit 3
      "<Markdown h=\"content\" content=\"a&#10;b\"/>" &  # content 2
      "<Text content=\"fill\"/>" &                       # flex
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.h == 3   # explicit
    check b.children[1].rect.h == 2   # content
    check b.children[2].rect.h == 5   # remainder (10 - 3 - 2)

  test "h=content child gets correct y offset":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerMarkdownComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Markdown h=\"content\" content=\"a&#10;b\"/>" &  # 2 rows
      "<Text content=\"after\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.y == 0
    check b.children[1].rect.y == 2     # follows the content-sized child
    check b.children[1].rect.h == 8     # remainder

  test "content children measured at inner width (border-aware)":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerMarkdownComponents()
    # Bordered box: outer width 12 → inner width 10
    # Markdown content 26 chars / inner width 10 → 3 wrapped rows
    let b = reg.build(parseDoc(
      "<Box border=\"\" class=\"flex-col\">" &
      "<Markdown h=\"content\" content=\"abcdefghijklmnopqrstuvwxyz\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 12, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.h == 3

  test "all-content children, no flex pool":
    # When every child is content-sized, the flex pool is whatever remains
    # and goes to... nothing. Children just fill from the top.
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"content\" content=\"a\"/>" &
      "<Text h=\"content\" content=\"b\"/>" &
      "<Text h=\"content\" content=\"c\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    for ch in b.children:
      check ch.rect.h == 1
    check b.children[0].rect.y == 0
    check b.children[1].rect.y == 1
    check b.children[2].rect.y == 2

  test "content child overrun — claims more than parent has":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerMarkdownComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Markdown h=\"content\" content=\"a&#10;b&#10;c&#10;d&#10;e&#10;f\"/>" &  # 6 rows
      "</Box>"))
    b.rect = rect(0, 0, 20, 3)   # parent only has 3 rows
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    # The content child is honored as-is (gets its natural 6 rows even
    # though parent only has 3). Same overflow semantics as explicit
    # over-budget — caller's problem.
    check b.children[0].rect.h == 6

# ── Box layout with w="content" children ────────────────────────────

suite "Box layout — w=content sizes child to natural":
  test "flex-row with w=content Text":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-row\">" &
      "<Text w=\"content\" content=\"x\"/>" &
      "<Text content=\"fill\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 5)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    # Text's default naturalWidth is 1; flex absorbs the rest.
    check b.children[0].rect.w == 1
    check b.children[1].rect.w == 19

# ── Malformed input ─────────────────────────────────────────────────

suite "Box layout — malformed h= values":
  test "h=garbage falls back to flex (preserves old behavior)":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"oops\" content=\"a\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    # `oops` is not parsable; falls back to flex (gets full inner height).
    check b.children[0].rect.h == 10

  test "h=CONTENT (mixed case) accepted":
    let reg = newRegistry()
    reg.registerBoxComponents()
    reg.registerTextComponents()
    let b = reg.build(parseDoc(
      "<Box class=\"flex-col\">" &
      "<Text h=\"CONTENT\" content=\"a\"/>" &
      "<Text content=\"fill\"/>" &
      "</Box>"))
    b.rect = rect(0, 0, 20, 10)
    var rec = newRecorder()
    var ctx = newMockCtx(rec)
    render(b, ctx)
    check b.children[0].rect.h == 1
    check b.children[1].rect.h == 9
