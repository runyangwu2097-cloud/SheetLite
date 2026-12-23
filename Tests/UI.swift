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
    if CommandLine.arguments.contains("--draft") {
      e.recovery.clear()
      e.setBook(try Book(url: dir.appendingPathComponent("sample.xlsx")))
      e.addSheet()
      e.apply([Cell(1, 2): "恢复内容", Cell(2, 2): "=1+2"])
      e.performTool("加粗")
      return
    }
    if CommandLine.arguments.contains("--resume") {
      let draft = try e.recovery.read()
      let restored = try draft.restore()
      require(
        restored.sheets.count == 3 && restored.sheets[1][Cell(1, 2)] == "恢复内容"
          && restored.sheets[1].display(Cell(2, 2)) == "3", "recovery")
      _ = try restored.save(dir.appendingPathComponent("restored.xlsx"))
      e.recovery.clear()
      print("crash recovery OK")
      exit(0)
    }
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
      if e.book.dirty {
        print(
          ext, e.sheet.changes, e.sheet.modified, e.sheet.paneChanged, e.sheet.mergeChanged,
          e.undo.count, e.redo.count)
      }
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
    e.setBook(try Book(url: dir.appendingPathComponent("layout-base.xlsx")))
    func tool(_ name: String) {
      let menu = e.menuFor("布局")
      e.runTool(menu.item(withTitle: name)!)
    }
    func choose(_ a: String, _ b: String? = nil) {
      e.grid.select(Cell(a)!)
      if let b { e.grid.select(Cell(b)!, extend: true, reveal: false) }
    }
    tool("冻结首行")
    require(e.sheet.frozenRow && !e.sheet.frozenCol, "row")
    tool("冻结首列")
    require(!e.sheet.frozenRow && e.sheet.frozenCol, "col")
    tool("取消冻结")
    require(!e.sheet.frozenRow && !e.sheet.frozenCol, "unfreeze")
    tool("冻结首行和首列")
    choose("B51", "H51")
    tool("合并居中")
    choose("G51")
    require(e.grid.point == Cell("B51")!, "merge anchor")
    tool("拆分单元格")
    require(e.sheet.merges.isEmpty, "split")
    e.undoAction()
    require(e.sheet.merges.count == 1, "undo split")
    choose("H2", "H49")
    tool("自动换行")
    require(e.grid.rect(Cell(1, 7)).height > 30, "auto height")
    choose("D2", "F4")
    tool("全部边框")
    choose("G2", "G4")
    tool("外侧边框")
    choose("B51")
    tool("下边框")
    choose("G2")
    e.showReplace()
    e.search.stringValue = "待发货"
    e.replacement.stringValue = "待出库"
    e.replaceOne()
    require(e.sheet[Cell(1, 6)] == "待出库", "replace")
    e.replaceAll()
    require(e.sheet[Cell(4, 6)] == "待出库", "all")
    e.undoAction()
    require(e.sheet[Cell(4, 6)] == "待发货", "undo all")
    e.redoAction()
    e.search.stringValue = "D2"
    e.replacement.stringValue = "ZZ"
    e.replaceAll()
    require(e.sheet[Cell(1, 5)] == "=D2*E2", "formula safe")
    e.closeReplace()
    let result = try e.book.save(dir.appendingPathComponent("layout.xlsx"))
    e.setBook(result)
    require(e.sheet.merges.count == 1 && e.sheet.frozenCol && e.sheet.frozenRow, "reopen")
    choose("B2")
    e.performTool("上方插入行")
    require(e.sheet.merges[Cell("B52")!] == Cell("H52")!, "move merge")
    e.undoAction()
    choose("H2")
    try snap("layout")
    e.window.setContentSize(NSMakeSize(820, 480))
    e.layout()
    e.window.appearance = NSAppearance(named: .darkAqua)
    e.showReplace()
    e.search.stringValue = "待出库"
    e.replacement.stringValue = "已发货"
    e.grid.scroll(NSPoint(x: 265, y: 320))
    let v = e.grid.visibleRect
    require(v.origin.x > 0 && v.origin.y > 0, "scroll")
    let pos = NSPoint(x: v.minX + 84, y: v.minY + 40)
    require(e.grid.at(pos) == Cell(0, 0), "pinned corner")
    require(e.grid.at(NSPoint(x: v.minX + 250, y: pos.y)).row == 0, "pinned top")
    require(e.grid.at(NSPoint(x: pos.x, y: v.minY + 160)).col == 0, "pinned left")
    try snap("pinned")
    e.closeReplace()
    choose("B51")
    try snap("merged")
    tool("拆分单元格")
    tool("取消冻结")
    choose("D2", "F4")
    tool("无边框")
    choose("H2")
    tool("自动换行")
    _ = try e.book.save(dir.appendingPathComponent("split.xlsx"))
    e.setBook(try Book(url: dir.appendingPathComponent("sample.csv")))
    e.search.stringValue = "测试"
    e.replacement.stringValue = "测试完成"
    e.replaceAll()
    require(e.sheet[Cell(2, 1)] == "测试完成", "csv replace")
    e.undoAction()
    require(!e.book.dirty, "csv replace undo")
    print("layout, frozen hit tests, replace OK")
    e.setBook(try Book(url: dir.appendingPathComponent("sample.xlsx")))
    e.window.appearance = NSAppearance(named: .aqua)
    e.window.setContentSize(NSMakeSize(1190, 748))
    e.layout()
    e.insertSheet(copy: true)
    e.changeTabs { list, i in
      list[i].title = "采购备份"
      list[i].tabColor = "FF2675D8"
    }
    e.reorder(2)
    e.removeSheet(hide: true)
    e.undoAction()
    require(e.sheet.title == "采购备份", "undo hide")
    e.redoAction()
    e.addSheet()
    e.changeTabs { list, i in
      list[i].title = "发货计划"
      list[i].tabColor = "FF12875E"
    }
    e.reorder(0)
    e.apply([
      Cell(0, 0): "批次", Cell(0, 1): "日期", Cell(0, 2): "星期", Cell(0, 3): "单价", Cell(0, 4): "数量",
      Cell(0, 5): "金额", Cell(0, 6): "发货状态",
      Cell(1, 0): "1", Cell(1, 1): "2026-12-21", Cell(1, 2): "星期一", Cell(1, 3): "15",
      Cell(1, 4): "3", Cell(1, 5): "=D2*E2", Cell(1, 6): "待出库",
    ])
    choose("A1", "G1")
    e.performTool("加粗")
    e.performTool("浅绿填充")
    choose("A2", "G2")
    let box = e.grid.rect(Cell(1, 6))
    drag(NSPoint(x: box.maxX - 1, y: box.maxY - 1), 0, 300)
    require(
      e.sheet[Cell(11, 0)] == "11" && e.sheet[Cell(11, 1)] == "2026-12-31"
        && e.sheet[Cell(11, 2)] == "星期四", "drag series")
    require(e.sheet[Cell(11, 5)] == "=D12*E12", "formula fill")
    choose("F2", "F12")
    e.performTool("两位小数")
    choose("A1")
    e.performTool("下划线")
    choose("G3", "G12")
    e.erase()
    choose("G2")
    e.fillAdjacent()
    require(e.sheet[Cell(11, 6)] == "待出库", "adjacent")
    e.autoFit(row: false, index: 0)
    e.autoFit(row: true, index: 2)
    choose("A2")
    e.jump(1, 0, extend: false)
    require(e.grid.point == Cell(11, 0), "jump")
    let copied = Block(e.sheet, 1...1, 5...5, true)
    e.transfer(copied, Cell(1, 7), 1, 1, "values")
    require(e.sheet[Cell(1, 7)] == "45", "values")
    e.transfer(copied, Cell(1, 7), 1, 1, "styles")
    require(e.sheet.styles[Cell(1, 7)]?.decimals == true, "style")
    e.transfer(copied, Cell(1, 7), 1, 1, "formulas")
    require(e.sheet[Cell(1, 7)] == "=F2*G2", "relative columns")
    e.undoAction()
    e.undoAction()
    e.undoAction()
    choose("A2")
    e.dragBlock(Cell(13, 0), fill: false, copy: true)
    choose("A14")
    e.dragBlock(Cell(13, 1), fill: false, copy: false)
    require(e.sheet[Cell(13, 0)] == "" && e.sheet[Cell(13, 1)] == "1", "move")
    e.undoAction()
    e.undoAction()
    let multi = try e.book.save(dir.appendingPathComponent("daily.xlsx"))
    require(
      multi.sheets.count == 4 && multi.sheets[3].hidden && multi.sheets[3][Cell(1, 5)] == "=D2*E2",
      "multi")
    e.setBook(multi)
    choose("F12")
    try snap("daily")
    e.addSheet()
    e.removeSheet(hide: false)
    e.changeTabs { list, i in list[3].hidden = false }
    _ = try e.book.save(dir.appendingPathComponent("unhidden.xlsx"))
    e.setBook(Book())
    e.plus.performClick(nil)
    require(e.book.sheets.count == 2, "plus button")
    e.apply([Cell(0, 0): "未命名"])
    _ = try e.book.save(dir.appendingPathComponent("blank-multi.xlsx"))
    e.setBook(Book())
    e.apply([Cell(0, 0): "5", Cell(0, 1): "=$A1+A$1"])
    choose("B1", "C1")
    e.fillSelection(false)
    require(e.sheet[Cell(0, 2)] == "=$A1+B$1", "mixed horizontal refs")
    choose("B1", "B2")
    e.fillSelection(true)
    require(e.sheet[Cell(1, 1)] == "=$A2+A$1", "mixed vertical refs")
    choose("A1")
    e.performTool("加粗")
    let paintStyle = e.sheet.styles[Cell(0, 0)]!
    choose("C4", "D5")
    e.formatRange(paintStyle)
    require(e.sheet.styles[Cell(4, 3)]?.bold == true, "brush")
    e.formatRange(CellStyle(), erase: true)
    require(e.sheet.styles[Cell(4, 3)]?.bold == false, "clear")
    choose("A1")
    e.edit(nil)
    e.lineBreak()
    require(e.field.currentEditor()?.string == "5\n", "option return")
    e.finish(true)
    let original = dir.appendingPathComponent("auto.csv")
    try Data("one,two".utf8).write(to: original)
    e.setBook(try Book(url: original))
    e.recovery.auto = true
    e.apply([Cell(0, 1): "saved"])
    e.writeOriginal()
    let reread = try Book(url: original)
    require(reread.sheets[0][Cell(0, 1)] == "saved", "auto save")
    e.apply([Cell(0, 1): "changed"])
    try Data("external".utf8).write(to: original)
    e.writeOriginal()
    let external = try String(contentsOf: original, encoding: .utf8)
    require(external == "external" && !e.recovery.auto && e.book.dirty, "conflict")
    e.recovery.clear()
    print("daily editing and autosave OK")
    exit(0)
  } catch {
    print(error)
    exit(1)
  }
}
