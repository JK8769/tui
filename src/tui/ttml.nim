import std/[xmltree, xmlparser, strutils, strtabs, tables, streams, sequtils]
import tui/[component, layout_buju, pane, table, log, split_layout, banner, select_list, input, launcher, terms]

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
  if val == "auto" or val == "": return 0.0
  try: return parseFloat(val)
  except: return 0.0

proc applySpacingClasses*(comp: Component, classes: string) =
  ## Parse Tailwind-like spacing, border, and position classes onto a Component.
  let parts = classes.splitWhitespace()
  for p in parts:
    if p.startsWith("border"): comp.hasBorder = true
    elif p == "absolute": comp.position = PosAbsolute
    elif p == "relative": comp.position = PosRelative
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

proc applyLayoutClasses*(layout: BujuLayout, nid: NodeID, classes: string) =
  ## Parse justify-* and items-* classes onto a Buju node.
  let parts = classes.splitWhitespace()
  for p in parts:
    if p.startsWith("justify-"):
      case p
      of "justify-start": layout.setMainAlign(nid, MainAxisAlignStart)
      of "justify-center": layout.setMainAlign(nid, MainAxisAlignMiddle)
      of "justify-end": layout.setMainAlign(nid, MainAxisAlignEnd)
      of "justify-between": layout.setMainAlign(nid, MainAxisAlignSpaceBetween)
      of "justify-around": layout.setMainAlign(nid, MainAxisAlignSpaceAround)
      of "justify-even": layout.setMainAlign(nid, MainAxisAlignSpaceEvenly)
      else: discard
    elif p.startsWith("items-"):
      case p
      of "items-start": layout.setCrossAlign(nid, CrossAxisAlignStart)
      of "items-center": layout.setCrossAlign(nid, CrossAxisAlignMiddle)
      of "items-end": layout.setCrossAlign(nid, CrossAxisAlignEnd)
      of "items-stretch": layout.setCrossAlign(nid, CrossAxisAlignStretch)
      else: discard

proc parseSizeClasses*(classes: string): (float32, float32) =
  ## Parse w-/h- size classes. Returns (width, height) where 0 = auto/flex.
  var w: float32 = 0.0
  var h: float32 = 0.0
  let parts = classes.splitWhitespace()
  for p in parts:
    if p.startsWith("w-"):
      try: w = parseFloat(p[2..^1])
      except: discard
    elif p.startsWith("w") and p.len > 1 and p[1].isDigit:
      try: w = parseFloat(p[1..^1])
      except: discard
    elif p.startsWith("h-"):
      try: h = parseFloat(p[2..^1])
      except: discard
    elif p.startsWith("h") and p.len > 1 and p[1].isDigit:
      try: h = parseFloat(p[1..^1])
      except: discard
  return (w, h)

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
             if attrs.hasKey("w"):
                 try: bl.bounds.w = parseInt(attrs["w"])
                 except: discard
             if attrs.hasKey("h"):
                 try: bl.bounds.h = parseInt(attrs["h"])
                 except: discard

             if attrs.hasKey("class"):
                 let cls = attrs["class"]
                 applySpacingClasses(bl, cls)
                 applyLayoutClasses(bl, bl.root, cls)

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
        
        # Parse Sizing
        var w: float32 = 0.0
        var h: float32 = 0.0
        if attrs != nil:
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

             if attrs.hasKey("class"):
                 let cls = attrs["class"]
                 let (cw, ch) = parseSizeClasses(cls)
                 if cw != 0.0: w = cw
                 if ch != 0.0: h = ch
                 applyLayoutClasses(layout, nid, cls)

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
            
            # Sizing and style for the Buju Node wrapping this component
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
                     let cls = attrs["class"]
                     let (cw, ch) = parseSizeClasses(cls)
                     if cw != 0.0: w = cw
                     if ch != 0.0: h = ch
                     applySpacingClasses(comp, cls)
                     applyLayoutClasses(layout, nid, cls)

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

    # <Table columns="Name,Status,Ops" />
    registerTag("Table", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var columns: seq[string] = @[]
        if attrs != nil and attrs.hasKey("columns"):
            columns = attrs["columns"].split(",").mapIt(it.strip())
        return newTableComponent(columns)
    )

    # <Log maxLines="200" />
    registerTag("Log", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var maxLines = 200
        if attrs != nil and attrs.hasKey("maxLines"):
            try: maxLines = parseInt(attrs["maxLines"])
            except: discard
        return newLogComponent(maxLines)
    )

    # <Banner text="HELLO" emoji="🚀" />
    registerTag("Banner", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var text = ""; var emoji = ""
        if attrs != nil:
            if attrs.hasKey("text"): text = attrs["text"]
            if attrs.hasKey("emoji"): emoji = attrs["emoji"]
        let b = newBannerComponent(0, 0, 0, 0, text)
        if emoji.len > 0: b.emoji = emoji
        if attrs != nil and attrs.hasKey("showDemo"):
            b.showDemo = attrs["showDemo"] == "true"
        return b
    )

    # <SelectList items="shell,settings,code" label="Recently Used" orientation="horizontal" />
    registerTag("SelectList", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var items: seq[string] = @[]
        var orient = ListHorizontal
        var label = ""
        if attrs != nil:
            if attrs.hasKey("items"):
                items = attrs["items"].split(",").mapIt(it.strip())
            if attrs.hasKey("label"): label = attrs["label"]
            if attrs.hasKey("orientation"):
                if attrs["orientation"] == "vertical": orient = ListVertical
        let sl = newSelectList(items, orient)
        sl.label = label
        if attrs != nil and attrs.hasKey("centered"):
            sl.centered = attrs["centered"] == "true"
        return sl
    )

    # <Launcher label="Recently Used" items="shell,settings,code" />
    registerTag("Launcher", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var items: seq[string] = @[]
        var label = ""
        if attrs != nil:
            if attrs.hasKey("items"):
                items = attrs["items"].split(",").mapIt(it.strip())
            if attrs.hasKey("label"): label = attrs["label"]
        let ps = (tag: ">", pmpt: "", icons: newSeq[string]())
        let footer = (sl: newSeq[TString](), ml: newSeq[TString](), ac: newSeq[TString]())
        let iw = newInputWidget(@[], footer, ps, noBorders = true)
        let l = newLauncher(iw, items, label)
        # If a Banner child was provided, use it as header
        for child in children:
            if child of BannerComponent:
                l.header = child
                break
        return l
    )

    # <Split orientation="horizontal" ratio="0.5"> ... </Split>
    registerTag("Split", proc(attrs: StringTableRef, children: seq[Component]): Component =
        var orient = Horizontal
        var ratio = 0.5
        if attrs != nil:
            if attrs.hasKey("orientation"):
                if attrs["orientation"] == "vertical": orient = Vertical
            if attrs.hasKey("ratio"):
                try: ratio = parseFloat(attrs["ratio"])
                except: discard
        let sl = newSplitLayout(0, 0, 0, 0, orient, ratio)
        if children.len > 0: sl.childA = children[0]
        if children.len > 1: sl.childB = children[1]
        return sl
    )

# --- Utilities ---

proc findComponent*(root: Component, id: string): Component =
  if root == nil: return nil
  if root.idStr == id: return root
  
  for child in root.children:
    let found = findComponent(child, id)
    if found != nil: return found
    
  return nil
