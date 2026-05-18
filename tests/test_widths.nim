import std/[unittest, unicode]
import tui/widths

suite "cellWidth — single rune":
  test "ASCII is 1":
    check cellWidth(Rune('a')) == 1
    check cellWidth(Rune(' ')) == 1
    check cellWidth(Rune('~')) == 1

  test "CJK ideographs are 2":
    check cellWidth(Rune(0x4F60)) == 2   # 你
    check cellWidth(Rune(0x597D)) == 2   # 好
    check cellWidth(Rune(0x6F22)) == 2   # 漢

  test "Hangul syllables are 2":
    check cellWidth(Rune(0xAC00)) == 2   # 가

  test "variation selectors are 0":
    check cellWidth(Rune(0xFE00)) == 0
    check cellWidth(Rune(0xFE0F)) == 0

  test "ZWJ is 0":
    check cellWidth(Rune(0x200D)) == 0

  test "supplementary-plane emoji are 2":
    check cellWidth(Rune(0x1F600)) == 2  # 😀
    check cellWidth(Rune(0x1F4A9)) == 2  # 💩

suite "cellWidth — sequence":
  test "pure ASCII sums":
    check cellWidth(@[Rune('a'), Rune('b'), Rune('c')].toOpenArray(0, 2)) == 3

  test "CJK mixed with ASCII":
    let s = @[Rune('a'), Rune(0x4F60), Rune('b')]  # a你b
    check cellWidth(s.toOpenArray(0, s.high)) == 4

  test "FE0F promotes neutral base to 2 cells":
    # ❤ (U+2764, neutral=1) + FE0F → presentation emoji, 2 cells
    let s = @[Rune(0x2764), Rune(0xFE0F)]
    check cellWidth(s.toOpenArray(0, s.high)) == 2

  test "FE0F after wide rune stays 2":
    let s = @[Rune(0x4F60), Rune(0xFE0F)]   # 你+FE0F
    check cellWidth(s.toOpenArray(0, s.high)) == 2

  test "ZWJ contributes 0 but doesn't cancel neighbors":
    # 👨 ZWJ 👩 ZWJ 👧  — 3 emoji + 2 ZWJs = 6 cells (not grapheme-aware;
    # the terminal composes them into one visual glyph but cell count
    # still reflects individual base widths, which is what we want for
    # layout math.)
    let s = @[Rune(0x1F468), Rune(0x200D),
              Rune(0x1F469), Rune(0x200D),
              Rune(0x1F467)]
    check cellWidth(s.toOpenArray(0, s.high)) == 6
