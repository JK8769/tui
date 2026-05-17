## tui/banner — Animated FIGlet BigText banner component.
##
## Usage:
##   var b = newBannerComponent(0, 0, 80, 10, "HELLO")
##   b.emoji = "🦞"
##   # in tick loop: b.tick(dt)
##   # in render: b.render(canvas)

import ./[component, canvas, runes, colors, ansi_text, theme, palette, ansi_art]
import unicode, math, terminal

type
  BannerComponent* = ref object of Component
    text*: string
    timer*: float
    emoji*: string
    emojiX*: float
    showDemo*: bool  # Show styled text demo line

proc newBannerComponent*(x, y, w, h: int, text: string): BannerComponent =
  result = BannerComponent(
    bounds: Rect(x: x, y: y, w: w, h: h),
    text: text,
    timer: 0.0,
    emoji: "",
    emojiX: 0.0,
    visible: true,
    isFocusable: false,
    showDemo: false
  )

method tick*(self: BannerComponent, dt: float) =
  self.timer += dt
  if self.emoji.len > 0:
    self.emojiX = (sin(self.timer * 2.0) + 1.0) / 2.0 * max(0, self.bounds.w - 4).float
  self.markDirty()

method render*(self: BannerComponent, canvas: var Canvas) =
  if not self.visible: return

  canvas.pushClip(self.bounds.x, self.bounds.y, self.bounds.w, self.bounds.h)

  # 1. Draw Big Text with color cycling
  let colorIdx = (int(self.timer * 5.0) mod 3)
  let fg = if colorIdx == 0: activeTheme.primary
           elif colorIdx == 1: activeTheme.secondary
           else: activeTheme.accent

  let bigTextX = (self.bounds.w - getPixelTextWidth(self.text)) div 2
  canvas.drawPixelGaussianText(self.bounds.x + bigTextX, self.bounds.y + 1, self.text, fg, activeTheme.primaryContent)

  # 2. Draw Animated Emoji
  if self.emoji.len > 0:
    let ex = self.bounds.x + int(self.emojiX)
    let ey = self.bounds.y + self.bounds.h - 2
    discard canvas.drawString(ex, ey, self.emoji)

  # 3. Draw Styled Text Demo (optional)
  if self.showDemo:
    let demoY = self.bounds.y + self.bounds.h - 1
    var curX = self.bounds.x + 2
    curX += canvas.drawString(curX, demoY, "Bold", activeTheme.success, colorDefault(), {styleBright})
    curX += canvas.drawString(curX, demoY, " Dim", activeTheme.neutral, colorDefault(), {styleDim})
    curX += canvas.drawString(curX, demoY, " Italic", activeTheme.info, colorDefault(), {styleItalic})
    curX += canvas.drawString(curX, demoY, " Under", activeTheme.warning, colorDefault(), {styleUnderscore})
    curX += canvas.drawString(curX, demoY, " Strike", activeTheme.error, colorDefault(), {styleStrikethrough})
    curX += canvas.drawString(curX, demoY, " Invert", activeTheme.primary, colorDefault(), {styleReverse})

  canvas.popClip()
