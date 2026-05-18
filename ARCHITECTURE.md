# tui — the TTML renderer for terminals

## What this package is

`tui` is the **rendering implementation** of the TTML spec for
terminal hosts. It contains:

- The `Component` class + `Registry` + `RuntimeCtx` (the contract
  rendering components implement)
- Every standard-tag renderer: `Box`, `Text`, `Rule`, `Spinner`,
  `Markdown`, `Input`, `InputBox`, `List`, `Table`, `Log`, `Image`,
  `Canvas`, `Icon`, `QR`
- Extension widgets that aren't part of the standard spec but are
  bundled as the default tui extension set: `ContextMenu`,
  `SelectList`, `Launcher`, `Banner`, `Tabs`, etc.
- The terminal-side I/O glue (`terms`, `keys`, `events`, escape-seq
  parsing, ANSI writing)

It's the analog of a browser's rendering engine (Blink / WebKit /
Gecko) plus its built-in custom-elements library.

## The package layout

```
src/tui/
  ── Renderer engine ────────────────────────────────────────
  runtime.nim         Component base class + Registry + RuntimeCtx +
                       Rect + Event + Style + parseColor
  widths.nim          cellWidth — terminal-display measurement
  canvas.nim          in-memory cell buffer (paint target)
  style.nim           Style / Color / Spacing types

  ── Layout + theming ───────────────────────────────────────
  buju.nim            flexbox-like layout primitives
  layout_buju.nim     layout engine
  layout_dsl.nim      layout-DSL helpers
  colors.nim          color palette + 256-color helpers
  theme.nim           theme system
  oklch.nim           OKLCH color space (perceptual)
  palette.nim         palette utilities
  engine.nim          render-loop engine

  ── Standard-tag renderers (moved from ttml in v0.3) ───────
  components/
    box.nim           <Box> — flex layout container with optional
                              border, scroll, title
    text.nim          <Text> — styled span
    rule.nim          <Rule> — horizontal/vertical divider
    spinner.nim       <Spinner> — animated activity glyph
    markdown.nim      <Markdown> — wrapped multi-line text
    input.nim         <Input> — single-line editable
    input_box.nim     <InputBox> — chrome around <Input>
    list.nim          <List> / <ListItem> — keyboard-navigable
    table.nim         <Table> / <Row> / <Cell>
    log.nim           <Log> — line-tail viewer
    image.nim         <Image>
    canvas.nim        <Canvas> — direct cell-draw access
    icon.nim          <Icon> — named glyph library
    qr.nim            <QR> — QR-code rendering
    context_menu.nim  <ContextMenu> — popup picker (extension tag)

  ── Producer-facing spec shims ─────────────────────────────
  spec/
    context_menu.nim  tContextMenu(items, idPrefix, …) → TtmlNode
    (more added as we expose extension tags)

  ── Terminal-side I/O ──────────────────────────────────────
  terms.nim           terminal driver (raw mode, escape-seq parser)
  keys.nim            key code enums + decoding
  events.nim          event types + dispatching
  runes.nim           Unicode width-aware rune ops
  signals.nim         SIGWINCH / SIGTERM handlers
  ansi_text.nim       ANSI-text formatting
  ansi_art.nim        ANSI-art image conversion
  terminal_graphics.nim  sixel / iTerm graphics

  ── Higher-level zen-ish widgets ───────────────────────────
  pane.nim, tabs.nim, split_layout.nim
  launcher.nim, banner.nim, context_menu.nim (legacy),
  select_list.nim, log.nim (top-level — different from
  components/log.nim), text.nim (top-level)
  (these are tui's pre-TTML widgets, used by zen's chrome;
   migration to the components/ pattern is incremental)

  ── Misc ───────────────────────────────────────────────────
  conf.nim, testing.nim, fonts/, images/
```

## The two halves: renderer vs spec

`tui` has **two distinct surfaces** producers and hosts should treat
differently:

### Renderer surface (heavy — host-only)

```
tui/runtime
tui/canvas, tui/style, tui/colors, tui/theme, tui/palette, tui/oklch
tui/buju, tui/layout_buju, tui/layout_dsl
tui/engine
tui/components/* (the actual renderers)
tui/widgets — pane/tabs/launcher/etc. (zen-specific)
tui/hosts/term/* — terms/keys/events/runes/signals
```

These pull in terminal I/O, layout math, drawing primitives. Only
hosts (`zen`, hypothetical future browsers) should import from here.

### Spec surface (light — producer-facing)

```
tui/spec/context_menu  → proc tContextMenu(…): TtmlNode
tui/spec/* (more being added)
```

Each file is a thin smart-constructor that produces a `TtmlNode` for
an extension tag. Imports `ttml/types` and `ttml/build` only; never
imports anything from the renderer surface. **Producers (claw,
agents emitting dashboards) MAY import these.**

### Why split?

A producer like claw daemon never paints pixels. It emits TTML strings
to a host. To use an extension tag like `<ContextMenu>`, claw needs:

1. To know the tag's name + attr schema (so it can construct valid TTML)
2. Optionally, a typed builder so typos / wrong attr types are caught
   at compile time

claw does NOT need:

1. The Component subclass that paints the menu
2. The Canvas + RuntimeCtx
3. Terminal I/O
4. Layout math

The `spec/` layer gives producers #1 and #2 (~50 LOC per widget) and
nothing else. Nim's per-module dead-code elimination keeps the
renderer out of the binary unless explicitly imported. We verify this
with `nm`:

```sh
# claw's binary after importing tui/spec/context_menu:
$ nm ./claw | grep -ic 'tui_components'   # → 0  (no renderer)
$ nm ./claw | grep -ic 'tui_runtime'      # → 0  (no engine)
$ nm ./claw | grep -c  'tContextMenu'     # → 1  (the spec helper)
```

## Authoring a new extension tag

To add `<MyWidget>` to tui's extension set:

1. **Write the renderer** in `src/tui/components/my_widget.nim`:
   - Subclass `Component` (from `tui/runtime`) OR compose existing
     components in your factory (the cleaner option — see
     `context_menu.nim` for an example)
   - Override `render` and (if interactive) `handleEvent`
   - Export `registerMyWidgetComponents(r: Registry)`

2. **Write the spec shim** in `src/tui/spec/my_widget.nim`:
   - Define `proc tMyWidget*(attr1, attr2, …): TtmlNode` that
     constructs a `TtmlNode` with the right tag and attrs
   - Import `ttml/types` and `ttml/build` (NOT `../runtime` or
     `../components/*`)
   - Keep it under ~100 LOC; mostly just attribute setting

3. **Register the factory** in zen (or any host):
   - Import `tui/components/my_widget` in the host
   - Call `registerMyWidgetComponents(reg)` during host startup
   - Both the production registry (`zen/ui/ttml_widget.nim`'s
     `newDefaultRegistry`) and the headless test registry
     (`zen/mcp/headless.nim`'s `newFullRegistry`) need the call

4. **Document the wire format** in the spec file's doc comment.
   That's the producer-facing contract.

5. **Add a test** in `tests/test_component_my_widget.nim` that
   exercises the renderer via `mock_runtime`.

## Dependencies

tui depends on:

- **`ttml`** — the spec. Components import `ttml/types` for the
  `TtmlNode` type they're parameterized over.
- `unicodedb` — for width-aware Unicode rendering.
- `QRgen` — for the `<QR>` component.
- Nim stdlib only beyond those.

tui does NOT depend on:

- `nimsync`, `mummy`, `curly`, `taskpools`, or any other concurrency /
  network library. The renderer is single-threaded and synchronous
  from the host's perspective.
- `zen` or any specific host. tui is a library; zen is one consumer.

## Versioning + status

Currently a **local-only** repository (no remote yet). zen consumes
tui via a sibling-directory path override in its `nim.cfg`:

```
--path:"../nim-pkgs/tui/src"
```

When pushing to a git remote, downstream consumers (zen, claw) will
shift to `requires "https://github.com/.../tui.git >= 0.x"` and the
overrides become dev-only.

## Legacy `ttml.nim` inside tui

There is still a `src/tui/ttml.nim` file (~440 LOC) that is a
**legacy second TTML parser**, completely separate from the
standalone `ttml` package. It's used only by `zen.nim` at startup to
parse zen's own chrome layout (the outer pane split). Slated for
removal once zen's chrome layout migrates to direct-construction (no
parser involved).

Do NOT add new code that uses `tui/ttml.parseTtml`,
`registerStandardComponents`, or `tui/ttml.findComponent`. Use the
standalone `ttml` package's `parseDoc` + a `tui/runtime.Registry`
instead.

## Roadmap

- [x] Move `runtime` + `components/` from ttml — pure spec / renderer split
- [x] Add `tui/spec/context_menu` — first extension tag exposed
- [ ] Add more `tui/spec/` shims (Launcher, Banner, SelectList, Tabs)
- [ ] Retire `tui/ttml.nim` legacy parser
- [ ] Push to a git remote
- [ ] Eventually: unify the legacy tui.Component widgets onto the
      `tui/runtime.Component` model so `pane`, `tabs`, etc. become
      first-class TTML tags
