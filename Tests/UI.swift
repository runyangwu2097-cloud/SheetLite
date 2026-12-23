import AppKit

func runUI(_ e: Editor) {
  let dir = URL(fileURLWithPath: ".build/test", isDirectory: true)
  func require(_ b: Bool, _ msg: String) {
    if !b {
      print("FAIL", msg)
      exit(1)
    }
  }
  func snap(_ name: String) throws {
    let v = e.root
    e.window.displayIfNeeded()
    v.layoutSubtreeIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(name + ".png"))
  }
  do {
    for ext in ["xlsx", "csv"] {
      let src = dir.appendingPathComponent("sample." + ext)
      let to = dir.appendingPathComponent("ui." + ext)
      try Data(contentsOf: src).write(to: to)
      e.setBook(try Book(url: to))
      let c = ext == "xlsx" ? Cell(1, 4) : Cell(1, 1)
      e.grid.select(c)
      if ext == "xlsx" { try snap("light") }
      let pos = e.grid.convert(NSPoint(x: e.grid.rect(c).midX, y: e.grid.rect(c).midY), to: nil)
      let click = NSEvent.mouseEvent(
        with: .leftMouseDown, location: pos, modifierFlags: [], timestamp: 0,
        windowNumber: e.window.windowNumber, context: nil, eventNumber: 1, clickCount: 2,
        pressure: 1)!
      e.grid.mouseDown(with: click)
      guard let text = e.field.currentEditor() as? NSTextView else {
        print(
          "no editor", pos, e.grid.point, e.grid.visibleRect, e.field.isEditable, e.editing as Any,
          e.field.superview as Any, e.window.firstResponder as Any, e.window.isKeyWindow,
          e.book.warning as Any)
        exit(1)
      }
      let v = ext == "xlsx" ? "10" : "中文,测试"
      text.insertText(
        v, replacementRange: NSRange(location: 0, length: (text.string as NSString).length))
      text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      require(e.sheet[c] == v && e.book.dirty, "edit")
      e.undoAction()
      require(!e.book.dirty, "undo")
      e.redoAction()
      require(e.sheet[c] == v, "redo")
      if ext == "xlsx" { require(e.sheet.display(Cell(1, 5)) == "125", "recalculate") }
      require(e.saveToDisk(false), "save")
      let decoded = try Book(url: to)
      require(decoded.sheets[0][c] == v, "reopen")
      if ext == "xlsx" {
        e.switchTab(e.tabButtons[1])
        require(e.index == 1, "tabs")
        e.switchTab(e.tabButtons[0])
        e.window.appearance = NSAppearance(named: .darkAqua)
        e.window.setContentSize(NSMakeSize(820, 480))
        e.layout()
        try snap("dark")
        require(e.tools.frame.maxX < e.search.frame.minX, "toolbar")
        e.window.appearance = NSAppearance(named: .aqua)
      }
      e.grid.select(Cell(2, 1))
      let key = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: e.window.windowNumber, context: nil, characters: "k",
        charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)!
      e.grid.keyDown(with: key)
      require(e.field.currentEditor()?.string == "k", "direct entry")
      e.finish(true)
      require(!e.book.dirty, "cancel editing")
      e.window.makeFirstResponder(e.formula)
      guard let fx = e.formula.currentEditor() as? NSTextView else { exit(1) }
      fx.insertText(
        "测试公式栏", replacementRange: NSRange(location: 0, length: (fx.string as NSString).length))
      fx.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      require(e.sheet[Cell(2, 1)] == "测试公式栏", "formula bar")
      e.undoAction()
      print(ext, "editor OK")
    }
    try snap("csv")
    e.grid.select(Cell(1, 0))
    e.performTool("上方插入行")
    require(e.sheet[Cell(2, 0)] == "00123", "csv insert")
    e.performTool("删除选中行")
    e.performTool("左侧插入列")
    require(e.sheet[Cell(1, 1)] == "00123", "csv col")
    e.performTool("删除选中列")
    e.performTool("升序")
    require(e.sheet[Cell(1, 0)] == "00007", "csv sort")
    _ = try e.book.save(dir.appendingPathComponent("sorted.csv"))
    e.setBook(try Book(url: dir.appendingPathComponent("sample.xlsx")))
    e.grid.select(Cell(1, 4))
    e.performTool("上方插入行")
    require(e.sheet[Cell(2, 5)] == "=D3*E3", "shift formula")
    e.performTool("删除选中行")
    e.performTool("左侧插入列")
    require(e.sheet[Cell(1, 6)] == "=D2*F2", "col ref")
    e.performTool("删除选中列")
    e.grid.select(Cell(0, 4))
    e.grid.select(Cell(13, 4), extend: true, reveal: false)
    let sortMenu = e.menuFor("排序")
    e.runTool(sortMenu.item(withTitle: "降序")!)
    require(e.sheet[Cell(0, 4)] == "数量", "header preserved")
    require(e.sheet[Cell(1, 4)] == "60" && e.sheet.display(Cell(1, 5)) == "210", "sort formulas")
    e.undoAction()
    require(e.sheet[Cell(1, 4)] == "8", "undo sort")
    e.redoAction()
    e.grid.select(Cell(1, 6))
    e.filter("运输中")
    require(e.grid.rect(Cell(1, 1)).height == 0, "filter")
    let filtered = try e.book.save(dir.appendingPathComponent("filtered.xlsx"))
    require(
      filtered.sheets[0].height == 14 && filtered.sheets[0][Cell(1, 1)] == "中性笔", "filter save")
    e.performTool("清除全部筛选")
    e.grid.select(Cell(1, 1))
    e.grid.select(Cell(2, 2), extend: true)
    for op in ["加粗", "斜体", "居中", "浅黄填充", "绿色文字"] { e.performTool(op) }
    e.grid.select(Cell(1, 4))
    e.performTool("两位小数")
    func drag(_ p: NSPoint, _ dx: CGFloat, _ dy: CGFloat) {
      func event(_ type: NSEvent.EventType, _ pt: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: e.grid.convert(pt, to: nil), modifierFlags: [], timestamp: 0,
          windowNumber: e.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
          pressure: 1)!
      }
      e.grid.mouseDown(with: event(.leftMouseDown, p))
      let q = NSPoint(x: p.x + dx, y: p.y + dy)
      e.grid.mouseDragged(with: event(.leftMouseDragged, q))
      e.grid.mouseUp(with: event(.leftMouseUp, q))
    }
    drag(NSPoint(x: e.grid.xs[2], y: 10), 42, 0)
    drag(NSPoint(x: 12, y: e.grid.ys[2]), 0, 18)
    require(e.sheet.widths[1] == 174 && e.sheet.heights[1] == 48, "resize")
    let saved = try e.book.save(dir.appendingPathComponent("tools.xlsx"))
    e.setBook(saved)
    require(e.sheet.styles[Cell(1, 1)]?.bold == true && e.sheet.heights[1] == 48, "persist")
    e.window.setContentSize(NSMakeSize(1190, 748))
    e.layout()
    e.grid.select(Cell(1, 1))
    try snap("tools")
    e.newFile()
    e.apply([Cell(0, 0): "0.25"])
    e.performTool("百分比")
    _ = try e.book.save(dir.appendingPathComponent("percent.xlsx"))
    print("table tools OK")
    exit(0)
  } catch {
    print(error)
    exit(1)
  }
}
