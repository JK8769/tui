import tui/buju
import tui/[component, canvas, events, colors, runes, theme]
import std/[tables, unicode, terminal]

export buju

type
  BujuLayout* = ref object of Component
    ctx*: Context
    root*: NodeID
    nodeMap*: Table[NodeID, Component] # Map Buju Node -> Zen Component
    showSeparator*: bool
    toggleIcon*: string 
    onToggle*: proc() {.closure, gcsafe.}       ## Left-click separator dot
    onToggleRight*: proc() {.closure, gcsafe.}  ## Right-click separator dot
    onToggleMiddle*: proc() {.closure, gcsafe.}  ## Middle-click separator dot
    dragNode*: NodeID
    dragAxis*: Layout
    isDragging*: bool
    isHoveringSeparator*: bool
    splitOffset*: int # Optional override for toggle icon X position (-1 to disable)
    minPaneWidth*: int # Minimum pane width during drag (default 30)
    
proc newBujuLayout*(x, y, w, h: int): BujuLayout =
  result = BujuLayout(
    bounds: Rect(x: x, y: y, w: w, h: h),
    visible: true,
    isFocusable: true,
    children: @[],
    nodeMap: initTable[NodeID, Component](),
    showSeparator: true,
    toggleIcon: "",
    onToggle: nil,
    dragNode: NodeID.NIL,
    dragAxis: LayoutFree,
    isDragging: false,
    splitOffset: -1,
    minPaneWidth: 30
  )
  # Initialize Context and Root
  result.ctx = Context()
  result.root = result.ctx.node()
  
  # Default Root to fill the layout bounds
  result.ctx.setLayout(result.root, LayoutColumn) # Default, can be changed
  result.ctx.setSize(result.root, [float32(w), float32(h)])
  
  # Default to Top-Left alignment (Buju defaults to Middle/Center)
  result.ctx.setMainAxisAlign(result.root, MainAxisAlignStart)
  result.ctx.setCrossAxisAlign(result.root, CrossAxisAlignStretch)

proc getLayout*(self: BujuLayout, nid: NodeID): Layout =
  let idx = int32(nid) - 1
  if idx >= 0 and idx < self.ctx.nodes.len:
    return self.ctx.nodes[idx].layout
  return LayoutFree

method render*(self: BujuLayout, canvas: var Canvas) =
  if not self.visible: return
  
  # Determine Content Area (Apply Margin/Border/Padding conceptually)
  # NOTE: Margin is usually handled by parent layout. 
  # But Border and Padding affect *internal* layout availability.
  
  var bx = self.bounds.x
  var by = self.bounds.y
  var bw = self.bounds.w
  var bh = self.bounds.h
  
  # 1. Draw Border if enabled
  if self.hasBorder:
    canvas.drawBox(bx, by, bw, bh, activeTheme.borderDefault)
    # Shrink content area
    bx += 1; by += 1
    bw -= 2; bh -= 2

  # 2. Apply Padding
  bx += self.padding.left
  by += self.padding.top
  bw -= (self.padding.left + self.padding.right)
  bh -= (self.padding.top + self.padding.bottom)
  
  if bw <= 0 or bh <= 0: return # No space for content
  
  # 3. Update internal layout Engine Size
  self.ctx.setSize(self.root, [float32(bw), float32(bh)])
  
  # 4. Compute Layout
  self.ctx.compute(self.root)
  
  # 5. Recursive render with offset (bx, by)
  proc renderNode(ctx: var Context, nid: NodeID, originX, originY: int, nodeMap: Table[NodeID, Component], canvas: var Canvas) =
    if nid.isNil: return
    
    if nodeMap.hasKey(nid):
      let comp = nodeMap[nid]
      let rect = ctx.computed(nid)
      comp.bounds.x = int(rect[0]) + originX
      comp.bounds.y = int(rect[1]) + originY
      comp.resize(int(rect[2]), int(rect[3]))
      comp.render(canvas)
    
    for cid in ctx.children(nid):
      renderNode(ctx, cid, originX, originY, nodeMap, canvas)
      
  renderNode(self.ctx, self.root, bx, by, self.nodeMap, canvas)

  # 4. Draw Separators and Toggle Icon (On Top)
  if self.showSeparator:
    # Recursively draw separators for containers
    # We pass the CONTENT origin (bx, by) as layoutBounds logic expects local 0,0 to map to origin.
    proc drawSeps(ctx: Context, nid: NodeID, layout: Layout, canvas: var Canvas, originX, originY: int, nodeMap: Table[NodeID, Component]) =
      var first = true
      for cid in ctx.children(nid):
        let rect = ctx.computed(cid)
        if not first:
          if layout == LayoutRow:
            let x = int(rect[0]) + originX - 1
            let startY = int(rect[1]) + originY
            let h = int(rect[3])
            # Draw vertical line on the boundary
            for y in 0 ..< h:
              var sym = "│".toRunes[0]
              if y == h - 1: sym = "┴".toRunes[0]
              # user mentioned ┬ is not needed.
              let color = if self.isDragging: colorCyan() else: activeTheme.borderFocused
              let style = if self.isDragging: {styleBright} else: {styleDim}
              canvas.drawChar(x, startY + y, sym, color, colorDefault(), style)
          elif layout == LayoutColumn:
            let y = int(rect[1]) + originY - 1
            let startX = int(rect[0]) + originX
            let w = int(rect[2])
            # Draw horizontal line
            for x in 0 ..< w:
              var sym = "─".toRunes[0]
              if x == 0: sym = "├".toRunes[0]
              elif x == w - 1: sym = "┤".toRunes[0]
              
              let color = if self.isDragging: colorCyan() else: activeTheme.borderFocused
              let style = if self.isDragging: {styleBright} else: {styleDim}
              canvas.drawChar(startX + x, y, sym, color, colorDefault(), style)
        
        # Check if this child is a container
        let idx = int32(cid) - 1
        if idx >= 0 and idx < ctx.nodes.len:
          let cl = ctx.nodes[idx].layout
          if cl != LayoutFree: 
             drawSeps(ctx, cid, cl, canvas, originX, originY, nodeMap)
        
        first = false
    
    # Start drawing from root
    let rl = self.getLayout(self.root)
    if rl != LayoutFree: 
        drawSeps(self.ctx, self.root, rl, canvas, bx, by, self.nodeMap)

  # 5. Draw Toggle Icon
  if self.toggleIcon != "" and (self.onToggle != nil or self.onToggleRight != nil):
    var x = self.bounds.x + (self.bounds.w div 2)
    
    if self.splitOffset >= 0:
      # Use explicit offset if provided (e.g. for Single View with saved state)
      x = self.bounds.x + self.splitOffset
    else:
      # Track the first separator of the root if it's a row
      let rl = self.getLayout(self.root)
      if rl == LayoutRow:
        var first = true
        for cid in self.ctx.children(self.root):
          if not first:
            let rect = self.ctx.computed(cid)
            x = int(rect[0]) + self.bounds.x - 1
            break
          first = false
        
    discard canvas.drawString(x, self.bounds.y, self.toggleIcon, colorGreen())

# Helper to add a nested component or container node
proc addChild*(self: BujuLayout, parentID: NodeID, child: Component = nil, layout: Layout = LayoutFree): NodeID =
  let nid = self.ctx.node()
  self.ctx.setLayout(nid, layout)
  self.ctx.insertChild(parentID, nid)
  
  if child != nil:
    child.id = int32(nid)
    child.parent = self
    self.nodeMap[nid] = child
    if child notin self.children:
      self.children.add(child)
  return nid

proc setComponent*(self: BujuLayout, nid: NodeID, comp: Component) =
  if nid.isNil: return
  comp.parent = self
  self.nodeMap[nid] = comp
  if comp notin self.children:
    self.children.add(comp)

proc insertChild*(self: BujuLayout, parentID, childID: NodeID) =
  self.ctx.insertChild(parentID, childID)

proc removeChild*(self: BujuLayout, parentID, childID: NodeID) =
  self.ctx.removeChild(parentID, childID)

proc setSize*(self: BujuLayout, node: NodeID, w, h: float32) =
  self.ctx.setSize(node, [w, h])

proc setGap*(self: BujuLayout, node: NodeID, x, y: float32) =
  self.ctx.setGap(node, [x, y])

proc setToggle*(self: BujuLayout, icon: string, cb: proc() {.closure, gcsafe.} = nil) =
  self.toggleIcon = icon
  self.onToggle = cb

proc setAlign*(self: BujuLayout, node: NodeID, align: set[Align]) =
  self.ctx.setAlign(node, align)

proc setMainAlign*(self: BujuLayout, node: NodeID, align: MainAxisAlign) =
  self.ctx.setMainAxisAlign(node, align)

proc setCrossAlign*(self: BujuLayout, node: NodeID, align: CrossAxisAlign) =
  self.ctx.setCrossAxisAlign(node, align)

proc getAlign*(self: BujuLayout, nid: NodeID): set[Align] =
  let idx = int32(nid) - 1
  if idx >= 0 and idx < self.ctx.nodes.len:
    return self.ctx.nodes[idx].align
  return {}

proc setNodeSize*(self: BujuLayout, node: Component or NodeID or int32, w, h: float or float32 or int) =
  let nid = when node is Component: cast[NodeID](node.id)
            elif node is int32: cast[NodeID](node)
            else: node
  
  let fw = float32(w)
  let fh = float32(h)
  self.ctx.setSize(nid, [fw, fh])
  
  # Sync Alignment bits based on flex vs fixed
  # Note: 0.0 in Buju means 'auto/flex' which requires AlignStretch bits to work in our system
  var align: set[Align] = self.getAlign(nid)
  
  if fw == 0.0: align.incl {AlignLeft, AlignRight}
  else: align.excl {AlignLeft, AlignRight}
  
  if fh == 0.0: align.incl {AlignTop, AlignBottom}
  else: align.excl {AlignTop, AlignBottom}
  
  self.ctx.setAlign(nid, align)

proc setSize*(self: BujuLayout, node: Component or NodeID or int32, w, h: float or float32 or int) =
  self.setNodeSize(node, w, h)

method resize*(self: BujuLayout, w, h: int) =
  procCall component.Component(self).resize(w, h)
  # Recompute layout and propagate to children immediately
  var bx = self.bounds.x
  var by = self.bounds.y
  var bw = w
  var bh = h
  if self.hasBorder:
    bx += 1; by += 1; bw -= 2; bh -= 2
  bx += self.padding.left
  by += self.padding.top
  bw -= (self.padding.left + self.padding.right)
  bh -= (self.padding.top + self.padding.bottom)
  if bw <= 0 or bh <= 0: return
  self.ctx.setSize(self.root, [float32(bw), float32(bh)])
  self.ctx.compute(self.root)
  for nid, comp in self.nodeMap:
    let rect = self.ctx.computed(nid)
    comp.bounds.x = int(rect[0]) + bx
    comp.bounds.y = int(rect[1]) + by
    comp.resize(int(rect[2]), int(rect[3]))

method handleEvent*(self: BujuLayout, ev: TuiEvent): bool =
  var wasHovering = false
  if ev.kind == Mouse:
    wasHovering = self.isHoveringSeparator
    let mx = ev.x - 1
    let my = ev.y - 1
    
    # 1. Update Hover State for Separators
    if self.showSeparator:
      proc checkSeps(ctx: Context, nid: NodeID, layout: Layout, self: BujuLayout, mx, my: int, updateDrag: bool): bool =
        var first = true
        for cid in ctx.children(nid):
          let rect = ctx.computed(cid)
          if not first:
            if layout == LayoutRow:
              let sx = int(rect[0]) + self.bounds.x - 1
              if mx == sx:
                if updateDrag:
                  var prev = NodeID.NIL
                  for sid in ctx.children(nid):
                    if sid == cid: break
                    prev = sid
                  if not prev.isNil:
                    self.dragNode = prev
                    self.dragAxis = LayoutRow
                    self.isDragging = true
                return true
            elif layout == LayoutColumn:
              let sy = int(rect[1]) + self.bounds.y - 1
              if my == sy:
                if updateDrag:
                  var prev = NodeID.NIL
                  for sid in ctx.children(nid):
                    if sid == cid: break
                    prev = sid
                  if not prev.isNil:
                    self.dragNode = prev
                    self.dragAxis = LayoutColumn
                    self.isDragging = true
                return true
          
          let cl = self.getLayout(cid)
          if cl != LayoutFree and checkSeps(ctx, cid, cl, self, mx, my, updateDrag): return true
          first = false
        return false

      let rl = self.getLayout(self.root)
      self.isHoveringSeparator = if rl != LayoutFree: checkSeps(self.ctx, self.root, rl, self, mx, my, ev.down and not self.isDragging) else: false
    
    if ev.down:
      # 2. Check Toggle Icon (Prioritize over dragging)
      if self.toggleIcon != "" and (self.onToggle != nil or self.onToggleRight != nil):
        if my == self.bounds.y:
          var tx = self.bounds.x + (self.bounds.w div 2)
          
          if self.splitOffset >= 0:
               tx = self.bounds.x + self.splitOffset
          else:
              let rl = self.getLayout(self.root)
              if rl == LayoutRow:
                var first = true
                for cid in self.ctx.children(self.root):
                  if not first:
                    let rect = self.ctx.computed(cid)
                    tx = int(rect[0]) + self.bounds.x - 1
                    break
                  first = false
          
          if abs(mx - tx) <= 1:
            self.isDragging = false  # Toggle, not drag
            if ev.button == 1 and self.onToggleMiddle != nil:
              self.onToggleMiddle()
            elif ev.button == 2 and self.onToggleRight != nil:
              self.onToggleRight()
            elif ev.button == 0 and self.onToggle != nil:
              self.onToggle()
            return true

      if not self.isDragging:
        # Check start drag
        # Separators already checked in hover logic (which sets isDragging if ev.down)
        if self.isDragging: return true
      
      else:
        # Handle Active Mouse Drag
        if self.dragAxis == LayoutRow:
          let rect = self.ctx.computed(self.dragNode)
          let newW = mx - self.bounds.x - int(rect[0])
          let minW = max(5, self.minPaneWidth)
          let rightW = self.bounds.w - (int(rect[0]) + newW)
          if newW >= minW and rightW >= minW:
            self.setNodeSize(self.dragNode, newW, 0) # 0 means flex height/keep current
            return true
        elif self.dragAxis == LayoutColumn:
          let rect = self.ctx.computed(self.dragNode)
          let newH = my - self.bounds.y - int(rect[1])
          if newH > 2:
            self.setNodeSize(self.dragNode, 0, newH)
            return true
            
    else:
       # Mouse Up
       self.isDragging = false

  # Standard propagation - Only to active children in layout
  proc propagateEvent(ctx: var Context, nid: NodeID, nodeMap: Table[NodeID, Component], ev: TuiEvent): bool =
    if nid.isNil: return false
    if nodeMap.hasKey(nid):
      let comp = nodeMap[nid]
      # --- DEBUG ---
      # try:
      #   let f = open("/tmp/zen_debug.log", fmAppend)
      #   f.writeLine("propagateEvent visiting node: id=" & $int(nid) & " focused=" & $comp.isFocused)
      #   f.close()
      # except: discard
      
      if comp.handleEvent(ev): return true
      
      # If this component handles its own children (like a Pane or another BujuLayout),
      # we should NOT recurse into its Buju-children here, as that would cause double-handling.
      # However, if it's a container that DOES NOT handle children itself, we recurse.
      # For now, let's assume if it has a nodeMap entry, it's a leaf/atomic component OR a Pane.
      # If it's a Pane, it will handle its child itself.
      # If it's 0.0 size (flex), it's likely a container.
      
      # Decision: If a node has a component associated with it, we assume that component
      # is responsible for its own subtree if it has one.
      return false

    for cid in ctx.children(nid):
      if propagateEvent(ctx, cid, nodeMap, ev): return true
    return false

  if wasHovering != self.isHoveringSeparator: return true
  return propagateEvent(self.ctx, self.root, self.nodeMap, ev)

method tick*(self: BujuLayout, dt: float) =
  for child in self.children:
    child.tick(dt)

method getCursor*(self: BujuLayout): (int, int) =
  ## Propagate cursor position from focused children
  proc findCursor(ctx: var Context, nid: NodeID, nodeMap: Table[NodeID, Component]): (int, int) =
    if nid.isNil: return (-1, -1)
    if nodeMap.hasKey(nid):
      let (cx, cy) = nodeMap[nid].getCursor()
      if cx >= 0 and cy >= 0: return (cx, cy)
    
    for cid in ctx.children(nid):
      let (cx, cy) = findCursor(ctx, cid, nodeMap)
      if cx >= 0 and cy >= 0: return (cx, cy)
    return (-1, -1)

  return findCursor(self.ctx, self.root, self.nodeMap)
