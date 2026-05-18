import std/unittest
import tui/runtime
import ttml/parser
import tui/components/markdown
import mock_runtime

proc buildMarkdown(xml: string): Markdown =
  let reg = newRegistry()
  reg.registerMarkdownComponents()
  let root = parseDoc(xml)
  Markdown(reg.build(root))

suite "<Markdown> — parsing":
  test "default max":
    let m = buildMarkdown("""<Markdown/>""")
    check m.maxLines == DefaultMaxLines
    check m.lineCount == 0

  test "max attr":
    let m = buildMarkdown("""<Markdown max="50"/>""")
    check m.maxLines == 50

  test "max clamped to 1":
    let m = buildMarkdown("""<Markdown max="0"/>""")
    check m.maxLines == 1

  test "content attr populates buffer and parses":
    let m = buildMarkdown("""<Markdown content="hello"/>""")
    check m.buffer == "hello"
    check m.lineCount == 1

  test "heading parse":
    let m = buildMarkdown("""<Markdown content="# h1"/>""")
    check m.lines[0].len == 1
    check m.lines[0][0].style.bold == true

  test "bold inline parse":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("a **b** c")
    # "a ", "b" (bold), " c"
    check m.lines[0].len == 3
    check m.lines[0][0].text == "a "
    check m.lines[0][1].text == "b"
    check m.lines[0][1].style.bold == true
    check m.lines[0][2].text == " c"
    check m.lines[0][2].style.bold == false

  test "italic inline parse":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("a *b* c")
    check m.lines[0].len == 3
    check m.lines[0][1].text == "b"
    check m.lines[0][1].style.italic == true

  test "inline code parse":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("a `b` c")
    check m.lines[0].len == 3
    check m.lines[0][1].text == "b"
    check m.lines[0][1].style.fg == parseColor("yellow")

  test "code block fencing carries across lines":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("```\nraw **not bold**\n```")
    # line 0: fence open, line 1: raw content, line 2: fence close
    check m.lines.len == 3
    # line 1 is a single code-block run, no inline parsing
    check m.lines[1].len == 1
    check m.lines[1][0].text == "raw **not bold**"

suite "<Markdown> — runtime mutation":
  test "setContent replaces buffer":
    let m = buildMarkdown("""<Markdown content="old"/>""")
    m.setContent("new\nlines")
    check m.buffer == "new\nlines"
    check m.lineCount == 2

  test "append parses completed lines":
    let m = buildMarkdown("""<Markdown/>""")
    m.append("first line\nsecond")
    # "first line\n" completes one line; "second" is held back (no newline)
    check m.lineCount == 1
    check m.lines[0][0].text == "first line"

  test "append across calls completes partial lines":
    let m = buildMarkdown("""<Markdown/>""")
    m.append("hel")
    check m.lineCount == 0
    m.append("lo\n")
    check m.lineCount == 1
    check m.lines[0][0].text == "hello"

  test "append past maxLines drops oldest":
    let m = buildMarkdown("""<Markdown max="3"/>""")
    m.append("a\nb\nc\nd\ne\n")
    check m.lineCount == 3
    check m.lines[0][0].text == "c"
    check m.lines[2][0].text == "e"

  test "clear":
    let m = buildMarkdown("""<Markdown content="x"/>""")
    m.clear()
    check m.lineCount == 0
    check m.buffer == ""

  test "push keeps partial line visible":
    let m = buildMarkdown("""<Markdown/>""")
    m.push("hel")
    check m.lineCount == 1
    check m.lines[0][0].text == "hel"
    m.push("lo")
    check m.lineCount == 1
    check m.lines[0][0].text == "hello"

  test "push handles embedded newlines":
    let m = buildMarkdown("""<Markdown/>""")
    m.push("one\ntw")
    check m.lineCount == 2
    check m.lines[0][0].text == "one"
    check m.lines[1][0].text == "tw"
    m.push("o\nthree")
    check m.lineCount == 3
    check m.lines[1][0].text == "two"
    check m.lines[2][0].text == "three"

  test "push preserves code-fence state across tokens":
    let m = buildMarkdown("""<Markdown/>""")
    m.push("```\n")
    m.push("raw ")
    m.push("**text**\n")
    m.push("```")
    # 4 lines: fence, code line, fence close (+ any trailing empty)
    check m.lines.len >= 3
    # the middle "raw **text**" line must be code-styled as one run — no
    # inline bold parsing inside a fenced block.
    check m.lines[1].len == 1
    check m.lines[1][0].text == "raw **text**"

  test "push on buffer that had content":
    let m = buildMarkdown("""<Markdown content="start"/>""")
    m.push(" more")
    check m.lineCount == 1
    check m.lines[0][0].text == "start more"

suite "<Markdown> — wrapping":
  test "long line wraps at rect.w":
    let m = buildMarkdown("""<Markdown content="abcdefghijklmnop"/>""")
    let visual = m.allVisualLines(5)
    check visual.len == 4   # 16 runes / 5 wide = 4 wraps
    var joined = ""
    for line in visual:
      for run in line: joined.add run.text
    check joined == "abcdefghijklmnop"

  test "wrap preserves run boundaries":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("aa**bb**cc")  # 3 runs: "aa", "bb"(bold), "cc"
    let visual = m.allVisualLines(3)
    # width 3 on "aabbcc" (6 cells) -> 2 rows
    check visual.len == 2
    # first row has "aa" + "b" (bold); second row has "b"(bold) + "cc"
    check visual[0][0].text == "aa"
    check visual[0][1].text == "b"
    check visual[0][1].style.bold == true
    check visual[1][0].text == "b"
    check visual[1][0].style.bold == true
    check visual[1][1].text == "cc"

suite "<Markdown> — render":
  test "bottom-aligned when underfull":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("one\ntwo")
    m.rect = rect(0, 0, 10, 5)
    let rec = newRecorder()
    let ctx = newMockCtx(rec)
    render(m, ctx)
    check rec.calls.len == 2
    # bottom-aligned: two lines of text occupy rows 3 and 4 of a 5-high rect
    check rec.calls[0].y == 3
    check rec.calls[1].y == 4

  test "top-truncated when overfull":
    let m = buildMarkdown("""<Markdown/>""")
    m.setContent("a\nb\nc\nd\ne")
    m.rect = rect(0, 0, 10, 2)
    let rec = newRecorder()
    let ctx = newMockCtx(rec)
    render(m, ctx)
    # Only bottom 2 lines shown; earlier ones dropped
    check rec.calls.len == 2
    check rec.calls[0].text == "d"
    check rec.calls[1].text == "e"
