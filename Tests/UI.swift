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
    exit(0)
  } catch {
    print(error)
    exit(1)
  }
}
