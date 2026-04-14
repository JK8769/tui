import std/[xmltree, xmlparser, strutils, strtabs, tables, streams]
import tui/[component, layout_buju, pane, canvas]

type
  ComponentFactory* = proc(attrs: StringTableRef, children: seq[Component]): Component {.gcsafe.}
  
  ParseError* = object of CatchableError

var tagRegistry {.threadvar.}: Table[string, ComponentFactory]

proc initRegistry() =
  if tagRegistry.len == 0:
    tagRegistry = initTable[string, ComponentFactory]()

proc registerTag*(name: string, factory: ComponentFactory) =
  initRegistry()
  tagRegistry[name] = factory

# --- CSS / Class Parsing Utils ---

proc parseDimension(val: string): float32 =
  # Supports "10", "10%", "auto" (0)
  # For now, just integer or 0
  if val == "auto" or val == "": return 0.0
  try: return parseFloat(val)
  except: return 0.0

# applyClasses was unused and broken. Removed.

# --- TTML Parsing ---

# --- TTML Parsing ---

# Forward declaration
proc parseNode(node: XmlNode, layout: BujuLayout, parentID: NodeID)

proc resolveComponent(node: XmlNode): Component =
    # Recurse to build a Component instance (independent of Buju IDs)
    if node.kind != xnElement: return nil
    # echo "Resolving tag: ", node.tag
    
    initRegistry()
    
    # 1. Handle Nested Layouts (Row/Col/Div/Span inside a Pane/Component)
    if node.tag == "Layout" or node.tag == "Row" or node.tag == "Col" or node.tag == "div" or node.tag == "span":
        # Create a sub-layout
        var bl = newBujuLayout(0, 0, 0, 0) 
        
        # div -> Block -> Column
        # span -> Inline -> Row
        # This is a loose approximation for TUI
        let lType = if node.tag == "Row" or node.tag == "span": LayoutRow 
                    elif node.tag == "Col" or node.tag == "div": LayoutColumn
                    else: LayoutColumn # Default for <Layout>
        
        bl.ctx.setLayout(bl.root, lType)
        
        # Parse Attributes for this BujuLayout component
        if node.attrs != nil:
             let attrs = node.attrs
             if attrs.hasKey("id"): bl.idStr = attrs["id"]
             # Size
             if attrs.hasKey("w"): 
                 try: bl.bounds.w = parseInt(attrs["w"])
                 except: discard
             if attrs.hasKey("h"): 
                 try: bl.bounds.h = parseInt(attrs["h"])
                 except: discard
                 
             if attrs.hasKey("class"):
                 let parts = attrs["class"].splitWhitespace()
                 for p in parts:
                     # Sizing on the component itself? 
                     # BujuLayout needs explicit w/h if it's a root or fixed.
                     # Inside a parent layout, the parent sets the size. 
                     # But we store it in bounds just in case.
                     if p.startsWith("border"): bl.hasBorder = true
                     elif p == "absolute": bl.position = PosAbsolute
                     elif p == "relative": bl.position = PosRelative
                     
                     # Padding
                     elif p.startsWith("p"):
                         try:
                             if p.startsWith("p-"): 
                                 let v = parseInt(p[2..^1])
                                 bl.padding = Spacing(top: v, right: v, bottom: v, left: v)
                             elif p.startsWith("px-"):
                                 let v = parseInt(p[3..^1])
                                 bl.padding.left = v; bl.padding.right = v
                             elif p.startsWith("py-"):
                                 let v = parseInt(p[3..^1])
                                 bl.padding.top = v; bl.padding.bottom = v
                             elif p.startsWith("pl-"): bl.padding.left = parseInt(p[3..^1])
                             elif p.startsWith("pr-"): bl.padding.right = parseInt(p[3..^1])
                             elif p.startsWith("pt-"): bl.padding.top = parseInt(p[3..^1])
                             elif p.startsWith("pb-"): bl.padding.bottom = parseInt(p[3..^1])
                         except: discard
                         
                     # Margin
                     elif p.startsWith("m"):
                         try:
                             if p.startsWith("m-"): 
                                 let v = parseInt(p[2..^1])
                                 bl.margin = Spacing(top: v, right: v, bottom: v, left: v)
                             elif p.startsWith("mx-"):
                                 let v = parseInt(p[3..^1])
                                 bl.margin.left = v; bl.margin.right = v
                             elif p.startsWith("my-"):
                                 let v = parseInt(p[3..^1])
                                 bl.margin.top = v; bl.margin.bottom = v
                             elif p.startsWith("ml-"): bl.margin.left = parseInt(p[3..^1])
                             elif p.startsWith("mr-"): bl.margin.right = parseInt(p[3..^1])
                             elif p.startsWith("mt-"): bl.margin.top = parseInt(p[3..^1])
                             elif p.startsWith("mb-"): bl.margin.bottom = parseInt(p[3..^1])
                         except: discard

                     # Justify/Items? 
                     # BujuLayout uses ctx.root for this.
                     # We need to apply these to bl.ctx.setMainAxisAlign(bl.root, ...)
                     # reuse logic?
                     elif p.startsWith("justify-"):
                         case p
                         of "justify-start": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignStart)
                         of "justify-center": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignMiddle)
                         of "justify-end": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignEnd)
                         of "justify-between": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignSpaceBetween)
                         of "justify-around": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignSpaceAround)
                         of "justify-even": bl.ctx.setMainAxisAlign(bl.root, MainAxisAlignSpaceEvenly)
                         else: discard
                     elif p.startsWith("items-"):
                         case p
                         of "items-start": bl.ctx.setCrossAxisAlign(bl.root, CrossAxisAlignStart)
                         of "items-center": bl.ctx.setCrossAxisAlign(bl.root, CrossAxisAlignMiddle)
                         of "items-end": bl.ctx.setCrossAxisAlign(bl.root, CrossAxisAlignEnd)
                         of "items-stretch": bl.ctx.setCrossAxisAlign(bl.root, CrossAxisAlignStretch)
                         else: discard

        # Walk children and attach to `bl`
        for child in node:
             parseNode(child, bl, bl.root) # Recurse!
             
        return bl
        
    # 2. Check Registry for Standard Components (Pane, Image, etc)
    if tagRegistry.hasKey(node.tag):
        let factory = tagRegistry[node.tag]
        
        # Gather children components
        var children: seq[Component] = @[]
        for child in node:
            let c = resolveComponent(child)
            if c != nil: children.add(c)
            
        var res = factory(node.attrs, children)
        if res != nil and node.attrs != nil and node.attrs.hasKey("id"):
            res.idStr = node.attrs["id"]
        return res
        
    return nil

proc parseNode(node: XmlNode, layout: BujuLayout, parentID: NodeID) =
    if node.kind != xnElement: return
    
    let tag = node.tag
    let attrs = node.attrs
    
    
    # 1. Structure Tags (Row / Col) -> Buju Nodes
    # Left div/span to be handled as Components (resolveComponent) so they support padding/border
    if tag == "Row" or tag == "Col":
        let lType = if tag == "Row": LayoutRow else: LayoutColumn
        let nid = layout.addChild(parentID, nil, lType)
        
        # Parse Sizing (w/h)
        var w: float32 = 0.0
        var h: float32 = 0.0
        if attrs != nil:
             # Basic attributes
             if attrs.hasKey("width"): 
                 try: w = parseDimension(attrs["width"]) 
                 except: discard
             if attrs.hasKey("w"): 
                 try: w = parseDimension(attrs["w"]) 
                 except: discard
             if attrs.hasKey("height"): 
                 try: h = parseDimension(attrs["height"]) 
                 except: discard
             if attrs.hasKey("h"): 
                 try: h = parseDimension(attrs["h"]) 
                 except: discard
             
             # Class parsing
             if attrs.hasKey("class"):
                 let parts = attrs["class"].splitWhitespace()
                 for p in parts:
                     if p.startsWith("w-"): 
                         try: w = parseFloat(p[2..^1]) 
                         except: discard
                     elif p.startsWith("w"): 
                         try: w = parseFloat(p[1..^1]) 
                         except: discard
                     elif p.startsWith("h-"): 
                         try: h = parseFloat(p[2..^1]) 
                         except: discard
                     elif p.startsWith("h"): 
                         try: h = parseFloat(p[1..^1]) 
                         except: discard
                     
                     # Flex / Alignment for Buju
                     # justify-* -> MainAxisAlign
                     elif p.startsWith("justify-"):
                         case p
                         of "justify-start": layout.setMainAlign(nid, MainAxisAlignStart)
                         of "justify-center": layout.setMainAlign(nid, MainAxisAlignMiddle)
                         of "justify-end": layout.setMainAlign(nid, MainAxisAlignEnd)
                         of "justify-between": layout.setMainAlign(nid, MainAxisAlignSpaceBetween)
                         of "justify-around": layout.setMainAlign(nid, MainAxisAlignSpaceAround)
                         of "justify-even": layout.setMainAlign(nid, MainAxisAlignSpaceEvenly)
                         else: discard
                     
                     # items-* -> CrossAxisAlign
                     elif p.startsWith("items-"):
                         case p
                         of "items-start": layout.setCrossAlign(nid, CrossAxisAlignStart)
                         of "items-center": layout.setCrossAlign(nid, CrossAxisAlignMiddle)
                         of "items-end": layout.setCrossAlign(nid, CrossAxisAlignEnd)
                         of "items-stretch": layout.setCrossAlign(nid, CrossAxisAlignStretch)
                         else: discard

        layout.setSize(nid, w, h)
        
        # Recurse
        for child in node:
            parseNode(child, layout, nid)
            
    else:
        # 2. Leaf/Component Tags (Pane, Image, etc) -> Component Item
        # We use `resolveComponent` to build the component instance (and its sub-tree if any)
        # Then attach it to the current layout.
        
        let comp = resolveComponent(node)
        if comp != nil:
            let nid = layout.addChild(parentID, comp)
            
            # Sizing logic for the Buju Node wrapping this component
            # Should match the component's requested size or 0 (auto)
            # If attrs has w/h, apply it to the Buju Node too.
            var w: float32 = 0.0
            var h: float32 = 0.0
            if attrs != nil:
                 if attrs.hasKey("w"): 
                     try: w = parseDimension(attrs["w"]) 
                     except: discard
                 if attrs.hasKey("h"): 
                     try: h = parseDimension(attrs["h"]) 
                     except: discard
                 if attrs.hasKey("class"):
                     let parts = attrs["class"].splitWhitespace()
                     for p in parts:
                         if p.startsWith("w-"): 
                             try: w = parseFloat(p[2..^1]) 
                             except: discard
                         elif p.startsWith("w"): 
                             try: w = parseFloat(p[1..^1]) 
                             except: discard
                         elif p.startsWith("h-"): 
                             try: h = parseFloat(p[2..^1]) 
                             except: discard
                         elif p.startsWith("h"): 
                             try: h = parseFloat(p[1..^1]) 
                             except: discard
                         
                         # Position
                         elif p == "absolute": comp.position = PosAbsolute
                         elif p == "relative": comp.position = PosRelative
                         
                         # Border
                         elif p.startsWith("border"): comp.hasBorder = true
                         
                         # Padding (p-1, px-2, py-2, pl-1 etc)
                         elif p.startsWith("p"):
                             try:
                                 if p.startsWith("p-"): 
                                     let v = parseInt(p[2..^1])
                                     comp.padding = Spacing(top: v, right: v, bottom: v, left: v)
                                 elif p.startsWith("px-"):
                                     let v = parseInt(p[3..^1])
                                     comp.padding.left = v; comp.padding.right = v
                                 elif p.startsWith("py-"):
                                     let v = parseInt(p[3..^1])
                                     comp.padding.top = v; comp.padding.bottom = v
                                 elif p.startsWith("pl-"): comp.padding.left = parseInt(p[3..^1])
                                 elif p.startsWith("pr-"): comp.padding.right = parseInt(p[3..^1])
                                 elif p.startsWith("pt-"): comp.padding.top = parseInt(p[3..^1])
                                 elif p.startsWith("pb-"): comp.padding.bottom = parseInt(p[3..^1])
                             except: discard

                         # Margin (m-1, mx-2, my-2, ml-1 etc)
                         elif p.startsWith("m"):
                             try:
                                 if p.startsWith("m-"): 
                                     let v = parseInt(p[2..^1])
                                     comp.margin = Spacing(top: v, right: v, bottom: v, left: v)
                                 elif p.startsWith("mx-"):
                                     let v = parseInt(p[3..^1])
                                     comp.margin.left = v; comp.margin.right = v
                                 elif p.startsWith("my-"):
                                     let v = parseInt(p[3..^1])
                                     comp.margin.top = v; comp.margin.bottom = v
                                 elif p.startsWith("ml-"): comp.margin.left = parseInt(p[3..^1])
                                 elif p.startsWith("mr-"): comp.margin.right = parseInt(p[3..^1])
                                 elif p.startsWith("mt-"): comp.margin.top = parseInt(p[3..^1])
                                 elif p.startsWith("mb-"): comp.margin.bottom = parseInt(p[3..^1])
                             except: discard

                         # Flex / Alignment for Buju
                         # justify-* -> MainAxisAlign
                         elif p.startsWith("justify-"):
                             case p
                             of "justify-start": layout.setMainAlign(nid, MainAxisAlignStart)
                             of "justify-center": layout.setMainAlign(nid, MainAxisAlignMiddle)
                             of "justify-end": layout.setMainAlign(nid, MainAxisAlignEnd)
                             of "justify-between": layout.setMainAlign(nid, MainAxisAlignSpaceBetween)
                             of "justify-around": layout.setMainAlign(nid, MainAxisAlignSpaceAround)
                             of "justify-even": layout.setMainAlign(nid, MainAxisAlignSpaceEvenly)
                             else: discard
                         
                         # items-* -> CrossAxisAlign
                         elif p.startsWith("items-"):
                             case p
                             of "items-start": layout.setCrossAlign(nid, CrossAxisAlignStart)
                             of "items-center": layout.setCrossAlign(nid, CrossAxisAlignMiddle)
                             of "items-end": layout.setCrossAlign(nid, CrossAxisAlignEnd)
                             of "items-stretch": layout.setCrossAlign(nid, CrossAxisAlignStretch)
                             else: discard
             
            layout.setSize(nid, w, h)

# --- Unified API ---

proc parseTtml*(ttml: string): BujuLayout =
  ## Parses a TTML string and returns a BujuLayout containing the component tree.
  ## Expected root tag: <Layout>
  let xml = parseXml(newStringStream(ttml))
  if xml.kind != xnElement or xml.tag != "Layout":
      raise newException(ParseError, "Root element must be <Layout>")

  # Create Root Layout
  # Parse attrs for bounds? For now x=0, y=0, w=80, h=25 (default)
  var x=0; var y=0; var w=80; var h=25
  if xml.attrs != nil:
      if xml.attrs.hasKey("w"): 
          try: w = parseInt(xml.attrs["w"])
          except: discard
      if xml.attrs.hasKey("h"): 
          try: h = parseInt(xml.attrs["h"])
          except: discard
      
  result = newBujuLayout(x, y, w, h)
  
  # Traverse children
  # We reuse the `parseNode` logic which attaches to `result`
  for child in xml:
      parseNode(child, result, result.root)

  return result

# Standard Component Factories
proc registerStandardComponents*() =
    # <Pane title="..."> ... </Pane>
    registerTag("Pane", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var title = ""
        var split = ""
        
        if attrs != nil:
            if attrs.hasKey("title"): title = attrs["title"]
            if attrs.hasKey("split"): split = attrs["split"]
            
        # Case 1: Split Container (Abstract or Group Box)
        if split == "vertical" or split == "horizontal":
            let isRow = (split == "vertical") # vertical split = Row (side-by-side)
            var gapX: float32 = if isRow: 1.0 else: 0.0
            var gapY: float32 = if isRow: 0.0 else: 1.0
            
            # Create the inner layout container (BujuLayout)
            var bl = newBujuLayout(0, 0, 0, 0)
            let lType = if isRow: LayoutRow else: LayoutColumn
            bl.ctx.setLayout(bl.root, lType)
            bl.ctx.setGap(bl.root, [gapX, gapY])
            
            # Handle Toggle Button
            if attrs.hasKey("toggle") and children.len > 0:
                let icon = attrs["toggle"]
                let target = children[0]
                bl.setToggle(icon, proc() = 
                    target.visible = not target.visible
                )
            
            # Add all children to this layout and apply Smart Borders
            for i, child in children:
                let nid = bl.addChild(bl.root, child)
                # Sync component size (0 = flex) to Buju Node
                bl.setNodeSize(nid, child.bounds.w, child.bounds.h)
                
                # Smart Borders: Hide borders adjacent to the divider
                if child of Pane:
                    var p = Pane(child)
                    if isRow:
                        # Row: [Left] | [Right]
                        # Hide Right border of Left items
                        if i < children.len - 1: p.showRight = false
                        # Hide Left border of Right items
                        if i > 0: p.showLeft = false
                    else:
                        # Column: [Top] / [Bottom]
                        # Hide Bottom border of Top items
                        if i < children.len - 1: p.showBottom = false
                        # Hide Top border of Bottom items
                        if i > 0: p.showTop = false
                
            # Parse attributes for the LAYOUT (e.g. padding/border on the group itself)
                
            # Parse attributes for the LAYOUT (e.g. padding/border on the group itself)
            # We should probably apply parsing logic here similar to resolveComponent?
            # For now, let's just minimal setup.
            
            # If NO title, return this Abstract Layout directly
            if title.len == 0:
                # Apply standard component props from attrs (like w/h/class) manually?
                # resolveComponent usually does this AFTER factory returns.
                # So we just return the component.
                return bl
            else:
                # If Title exists, wrap it in a Pane
                return newPane(0, 0, 0, 0, title, bl)
        
        # Case 2: Standard Pane (Single Child)
        let child = if children.len > 0: children[0] else: nil 
        return newPane(0, 0, 0, 0, title, child)
    )

# --- Utilities ---

proc findComponent*(root: Component, id: string): Component =
  if root == nil: return nil
  if root.idStr == id: return root
  
  for child in root.children:
    let found = findComponent(child, id)
    if found != nil: return found
    
  return nil
