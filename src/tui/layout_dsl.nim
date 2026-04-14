import macros
import ./component
import ./layout_buju
import ./pane

# Helper Templates strictly for syntax inside macro
template Row*(args: varargs[untyped]): untyped = discard
template Col*(args: varargs[untyped]): untyped = discard
template Pane*(title: string, args: varargs[untyped]): untyped = discard
template Component*(c: Component, args: varargs[untyped]): untyped = discard

macro layout*(rootVar: untyped, body: untyped): untyped =
  ## Transforms nested DSL syntax into Buju-backed imperative code.
  var stmts = newStmtList()
  
  # Ensure rootVar is declared as BujuLayout if it's the top level
  stmts.add quote do:
    `rootVar` = newBujuLayout(0, 0, 0, 0)
    `rootVar`.id = int32(`rootVar`.root)
  
  # Recursive function to process nodes
  proc processNode(n: NimNode, bujuVar: NimNode, parentNid: NimNode, stmts: var NimNode): NimNode =
    if n.kind == nnkStmtList:
      for child in n:
        discard processNode(child, bujuVar, parentNid, stmts)
      return nil

    if n.kind in {nnkCall, nnkCommand}:
      let label = n[0]
      var nameStr = ""
      if label.kind == nnkIdent: nameStr = label.strVal
      
      var layoutType = LayoutFree
      var isContainer = false
      
      if nameStr == "Row" or nameStr == "SplitLayout": 
        layoutType = LayoutRow
        isContainer = true
      elif nameStr == "Col": 
        layoutType = LayoutColumn
        isContainer = true
      
      if isContainer or nameStr == "Pane" or nameStr == "Component":
        var idIdent: NimNode = nil
        var widthVal = newLit(0.0)
        var heightVal = newLit(0.0)
        var compExpr: NimNode = newNilLit()
        var titleExpr: NimNode = newLit("")
        
        # Parse Args
        for i in 1 ..< n.len:
          let arg = n[i]
          if arg.kind == nnkExprEqExpr:
            let key = arg[0].strVal
            if key == "id": idIdent = arg[1]
            elif key == "width": widthVal = arg[1]
            elif key == "height": heightVal = arg[1]
            elif key == "title": titleExpr = arg[1]
          elif nameStr == "Pane" and i == 1 and arg.kind == nnkStrLit:
            titleExpr = arg
          elif (nameStr == "Component" or nameStr == "Pane") and i == 1 and arg.kind != nnkExprEqExpr and arg.kind != nnkStmtList:
            compExpr = arg

        # 1. Create Component Instance (for Pane)
        if nameStr == "Pane":
           # Find StmtList in children
           var bodyNode: NimNode = nil
           for child in n:
             if child.kind == nnkStmtList:
               bodyNode = child
               break
           
           var innerComp: NimNode = compExpr 
           if bodyNode != nil and bodyNode.len > 0:
              if bodyNode[0].kind in {nnkCall, nnkCommand} and bodyNode[0][0].strVal == "Component":
                 innerComp = bodyNode[0][1]
           
           if idIdent != nil:
              stmts.add quote do:
                 `idIdent` = newPane(0, 0, 0, 0, `titleExpr`, `innerComp`)
              compExpr = idIdent
           else:
              let paneVar = genSym(nskVar, "pane")
              stmts.add quote do:
                 var `paneVar` = newPane(0, 0, 0, 0, `titleExpr`, `innerComp`)
              compExpr = paneVar
        
        if nameStr == "Component" and idIdent != nil:
           compExpr = idIdent

        # 2. Add to Buju context
        let nid = genSym(nskVar, "nid")
        stmts.add quote do:
           var `nid` = `bujuVar`.addChild(`parentNid`, `compExpr`, `layoutType`)
        
        if `isContainer` and idIdent != nil:
            stmts.add quote do:
                `idIdent` = `nid`
        
        if not isContainer and compExpr.kind != nnkNilLit:
            stmts.add quote do:
                `compExpr`.id = int32(`nid`)

        # 4. Set size and stretching
        stmts.add quote do:
           `bujuVar`.setSize(`nid`, float32(`widthVal`), float32(`heightVal`))
           
           var align: set[Align] = {}
           if float32(`widthVal`) == 0.0: align = align + {AlignLeft, AlignRight}
           if float32(`heightVal`) == 0.0: align = align + {AlignTop, AlignBottom}
           `bujuVar`.ctx.setAlign(`nid`, align)
           
           if `isContainer`:
               `bujuVar`.ctx.setMainAxisAlign(`nid`, MainAxisAlignStart)
               `bujuVar`.ctx.setCrossAxisAlign(`nid`, CrossAxisAlignStretch)
        
        # 5. Process Children recursively
        var bodyNode: NimNode = nil
        for child in n:
          if child.kind == nnkStmtList:
            bodyNode = child
            break
            
        if bodyNode != nil:
          if isContainer:
            discard processNode(bodyNode, bujuVar, nid, stmts)
        
        return nid

  # Start Traversal
  if body.kind == nnkStmtList:
    for node in body:
      discard processNode(node, rootVar, quote do: `rootVar`.root, stmts)
  
  return stmts
