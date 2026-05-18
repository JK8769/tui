## tui/runtime — the contract stdlib components render against.
##
## Deliberately minimal. Grows as concrete components demand new operations.
## The host (Zen, NimClaw, a test harness) provides a `RuntimeCtx` with the
## procs filled in; components call those procs to draw, claim cells, capture
## input, or emit raw bytes.
##
## Colors are encoded as `int32`:
##   -1                 = host default
##   0..15              = 16-color ANSI palette
##   0x0100_0000 | rgb  = 24-bit RGB (low 24 bits)
## Hosts decode this however their backend wants. Components never decode.
##
## Originally lived under `ttml/runtime`. Moved into tui as part of the
## ttml-is-spec / tui-is-renderer split: the markup spec (in ttml) stays
## pure data, and everything about producing pixels — including Component,
## Registry, Canvas-bound rendering, layout — lives in tui.

import std/[tables, unicode, strutils]
import ttml/types

# ── Style & geometry ────────────────────────────────────────────────

type
  Color* = int32

  Style* = object
    fg*, bg*: Color
    bold*, italic*, underline*, reverse*: bool

  Rect* = object
    x*, y*, w*, h*: int

const
  DefaultColor* = Color(-1)

proc initStyle*(fg = DefaultColor, bg = DefaultColor,
                bold = false, italic = false,
                underline = false, reverse = false): Style =
  Style(fg: fg, bg: bg, bold: bold, italic: italic,
        underline: underline, reverse: reverse)

proc rgb*(r, g, b: int): Color =
  Color(0x0100_0000 or ((r and 0xFF) shl 16) or ((g and 0xFF) shl 8) or (b and 0xFF))

proc parseColor*(s: string): Color =
  ## Parse a color attribute: named ANSI, "default", or "#rrggbb".
  ## Unrecognized input returns `DefaultColor`.
  let t = s.strip.toLowerAscii
  if t.len == 0: return DefaultColor
  case t
  of "default": DefaultColor
  of "black": Color(0)
  of "red": Color(1)
  of "green": Color(2)
  of "yellow": Color(3)
  of "blue": Color(4)
  of "magenta": Color(5)
  of "cyan": Color(6)
  of "white": Color(7)
  of "gray", "grey": Color(8)
  of "bright-red": Color(9)
  of "bright-green": Color(10)
  of "bright-yellow": Color(11)
  of "bright-blue": Color(12)
  of "bright-magenta": Color(13)
  of "bright-cyan": Color(14)
  of "bright-white": Color(15)
  else:
    if t.startsWith("#") and t.len == 7:
      try:
        rgb(parseHexInt(t[1..2]), parseHexInt(t[3..4]), parseHexInt(t[5..6]))
      except CatchableError:
        DefaultColor
    else:
      DefaultColor

proc styleFromAttrs*(node: TtmlNode): Style =
  ## Read `fg`, `bg`, `bold`, `italic`, `underline`, `reverse` attrs into a Style.
  ## Presence of a boolean attr (any value) = true; absence = default false.
  result = initStyle()
  if node.attrs.hasKey("fg"):        result.fg = parseColor(node.attrs["fg"])
  if node.attrs.hasKey("bg"):        result.bg = parseColor(node.attrs["bg"])
  if node.attrs.hasKey("bold"):      result.bold = true
  if node.attrs.hasKey("italic"):    result.italic = true
  if node.attrs.hasKey("underline"): result.underline = true
  if node.attrs.hasKey("reverse"):   result.reverse = true

proc rect*(x, y, w, h: int): Rect = Rect(x: x, y: y, w: w, h: h)

proc contains*(r: Rect, x, y: int): bool =
  x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h

# ── Events ──────────────────────────────────────────────────────────

type
  KeyCode* = enum
    kcNone
    kcChar         # printable rune in KeyEvent.rune
    kcEnter, kcTab, kcBackTab, kcEscape
    kcBackspace, kcDelete
    kcLeft, kcRight, kcUp, kcDown
    kcHome, kcEnd, kcPageUp, kcPageDown
    kcInsert
    kcF1, kcF2, kcF3, kcF4, kcF5, kcF6
    kcF7, kcF8, kcF9, kcF10, kcF11, kcF12

  KeyModifier* = enum
    kmShift, kmCtrl, kmAlt, kmSuper

  KeyEvent* = object
    code*: KeyCode
    rune*: Rune                  # populated when code == kcChar
    mods*: set[KeyModifier]

  MouseButton* = enum
    mbNone, mbLeft, mbRight, mbMiddle, mbWheelUp, mbWheelDown

  MouseAction* = enum
    maPress, maRelease, maMotion, maDrag

  MouseEvent* = object
    x*, y*: int                  # cell coordinates
    button*: MouseButton
    action*: MouseAction
    mods*: set[KeyModifier]

  PasteEvent* = object
    text*: string

  EventKind* = enum
    evKey, evMouse, evPaste, evFocus, evResize, evTick

  Event* = object
    case kind*: EventKind
    of evKey:    key*: KeyEvent
    of evMouse:  mouse*: MouseEvent
    of evPaste:  paste*: PasteEvent
    of evFocus:  focused*: bool
    of evResize: discard
    of evTick:   dt*: float      # seconds since last tick

proc keyEvent*(code: KeyCode, rune = Rune(0),
               mods: set[KeyModifier] = {}): Event =
  Event(kind: evKey, key: KeyEvent(code: code, rune: rune, mods: mods))

proc charEvent*(rune: Rune, mods: set[KeyModifier] = {}): Event =
  Event(kind: evKey, key: KeyEvent(code: kcChar, rune: rune, mods: mods))

proc mouseEvent*(x, y: int, button: MouseButton, action: MouseAction,
                 mods: set[KeyModifier] = {}): Event =
  Event(kind: evMouse,
        mouse: MouseEvent(x: x, y: y, button: button, action: action, mods: mods))

proc pasteEvent*(text: string): Event =
  Event(kind: evPaste, paste: PasteEvent(text: text))

proc focusEvent*(focused: bool): Event =
  Event(kind: evFocus, focused: focused)

proc tickEvent*(dt: float): Event =
  Event(kind: evTick, dt: dt)

proc resizeEvent*(): Event =
  Event(kind: evResize)

# ── Runtime contract ────────────────────────────────────────────────

type
  Layer* = enum
    lBackground, lContent, lOverlay, lModal

  EventPriority* = enum
    epLow, epNormal, epHigh, epCapture

  RuntimeCtx* = ref object
    ## Function table the host fills in. Components call these; the host
    ## routes to its actual backend (tui engine, test recorder, etc.).
    drawRune*:   proc(x, y: int, r: Rune, s: Style) {.closure, gcsafe.}
    drawString*: proc(x, y: int, text: string, s: Style) {.closure, gcsafe.}
    emitBytes*:  proc(data: openArray[byte]) {.closure, gcsafe.}

# ── Component base ──────────────────────────────────────────────────

type
  Component* = ref object of RootObj
    ## Base class for all TTML components. Subclasses hold component-specific
    ## state; override `render`/`mount`/`unmount`/`handleEvent` via method
    ## dispatch.
    node*: TtmlNode         ## the parsed node this component was built from
    rect*: Rect             ## cell rectangle assigned by the parent/layout engine
    children*: seq[Component]  ## visual tree; populated by Registry.build
    mounted*: bool
    focused*: bool          ## host sets this; components read it during render / event handling

method mount*(c: Component, ctx: RuntimeCtx) {.base, gcsafe.} = discard
method render*(c: Component, ctx: RuntimeCtx) {.base, gcsafe.} = discard
method unmount*(c: Component, ctx: RuntimeCtx) {.base, gcsafe.} = discard
method handleEvent*(c: Component, ev: Event): bool {.base, gcsafe.} = false
  ## Return true if the event was consumed. Default: ignore everything.

method naturalHeight*(c: Component, w: int): int {.base, gcsafe.} = 1
  ## Intrinsic (content-driven) height in cells for the given available width.
  ## Used by `<Box>` to size children declared with `h="content"`. The default
  ## of 1 fits Text-like components; container and multiline components must
  ## override to report their actual height at the given width.
  ##
  ## Contract:
  ##   - MUST be deterministic for the same `(c.state, w)` pair
  ##   - MAY be expensive (Box recurses; Markdown re-wraps) — callers cache
  ##   - SHOULD return >= 1 even for empty content so layout doesn't collapse

method naturalWidth*(c: Component, h: int): int {.base, gcsafe.} = 1
  ## Intrinsic width for the given available height. Used by `<Box>` flex-row
  ## children declared with `w="content"`. Default 1 matches the single-cell
  ## components (Icon, Spinner). Multiline components rarely need this; the
  ## common use case is short single-row labels.

# ── Registry ────────────────────────────────────────────────────────

type
  ComponentFactory* = proc(node: TtmlNode): Component {.closure, gcsafe.}

  Registry* = ref object
    byTag: Table[string, ComponentFactory]
    fallback: ComponentFactory   ## used when an unknown tag is encountered

proc newRegistry*(): Registry =
  Registry(byTag: initTable[string, ComponentFactory]())

proc registerTag*(r: Registry, tag: string, factory: ComponentFactory) =
  r.byTag[tag] = factory

proc registerFallback*(r: Registry, factory: ComponentFactory) =
  r.fallback = factory

proc lookup*(r: Registry, tag: string): ComponentFactory =
  if r.byTag.hasKey(tag): r.byTag[tag]
  else: r.fallback

proc build*(r: Registry, node: TtmlNode): Component {.gcsafe.} =
  ## Walk the node tree and materialize a Component graph. Unknown tags fall
  ## through to the fallback factory; if there's no fallback, they produce nil
  ## and are skipped. Children of skipped nodes are also skipped.
  let f = r.lookup(node.tag)
  if f == nil: return nil
  result = f(node)
  if result == nil: return nil
  result.node = node
  for child in node.children:
    let c = r.build(child)
    if c != nil:
      result.children.add c
