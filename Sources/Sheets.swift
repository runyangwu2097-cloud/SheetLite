import AppKit

final class SheetTab: NSButton {
  weak var owner: Editor?
  var origin: CGFloat?
  override func mouseDown(with e: NSEvent) {
    guard let owner else { return }
    owner.switchTab(self)
    if e.clickCount == 2 {
      owner.renameSheet()
      return
    }
    origin = e.locationInWindow.x
  }
  override func mouseDragged(with e: NSEvent) {
    if let origin, abs(e.locationInWindow.x - origin) > 5 {
      alphaValue = 0.5
      NSCursor.closedHand.set()
    }
  }
  override func mouseUp(with e: NSEvent) {
    defer {
      alphaValue = 1
      origin = nil
      NSCursor.arrow.set()
    }
    guard let owner, let origin, abs(e.locationInWindow.x - origin) > 5 else { return }
    let p = owner.tabs.convert(e.locationInWindow, from: nil)
    if let tab = owner.tabButtons.filter({ !$0.isHidden }).min(by: {
      abs($0.frame.midX - p.x) < abs($1.frame.midX - p.x)
    }), tab.tag != tag {
      owner.reorder(tab.tag)
    }
  }
  override func rightMouseDown(with e: NSEvent) {
    guard let owner else { return }
    owner.switchTab(self)
    NSMenu.popUpContextMenu(owner.sheetMenu(), with: e, for: self)
  }
}

extension Editor {
  func changeTabs(_ action: (inout [Sheet], inout Int) throws -> Void) {
    finish()
    guard book.warning == nil else {
      NSSound.beep()
      return
    }
    if book.parts.keys.contains(where: { $0.hasPrefix("xl/worksheets/_rels/") }) {
      error(Problem("此文件含附属对象，不支持调整工作表。"))
      return
    }
    var next = book.sheets.map { $0.copySheet() }
    var pos = index
    do {
      try action(&next, &pos)
      guard next.indices.contains(pos), !next[pos].hidden else { throw Problem("至少保留一张可见工作表。") }
      var names = Set<String>()
      for s in next {
        guard !s.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          s.title.utf16.count <= 31,
          !s.title.hasPrefix("'"), !s.title.hasSuffix("'"),
          s.title.rangeOfCharacter(
            from: CharacterSet(charactersIn: "[]:*?/\\").union(.controlCharacters)) == nil,
          names.insert(s.title.lowercased()).inserted
        else { throw Problem("工作表名称重复或无效，最多 31 个字符。") }
      }
      undo.append(
        Change(
          index: index, values: [:], location: grid.point, workbook: book.sheets,
          structure: book.structure))
      if undo.count > 100 { undo.removeFirst() }
      redo = []
      book.sheets = next
      book.structure = true
      index = pos
      rebuildTabs()
      activate(Cell(0, 0))
      changed()
    } catch { self.error(error) }
  }
  @objc func addSheet() { insertSheet(copy: false) }
  func insertSheet(copy: Bool) {
    changeTabs { list, i in
      var n = 1
      while list.contains(where: { $0.title.lowercased() == "sheet" + String(n) }) { n += 1 }
      let s = copy ? list[i].copySheet() : Sheet()
      s.title = "Sheet" + String(n)
      i += 1
      list.insert(s, at: i)
    }
  }
  func reorder(_ dst: Int) {
    changeTabs { list, i in
      let s = list.remove(at: i)
      list.insert(s, at: dst)
      i = dst
    }
  }
  func renameSheet() {
    let a = NSAlert()
    let f = NSTextField(frame: NSMakeRect(0, 0, 270, 26))
    a.messageText = "重命名工作表"
    f.stringValue = sheet.title
    a.accessoryView = f
    a.window.initialFirstResponder = f
    a.addButton(withTitle: "确定")
    a.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    if a.runModal() == .alertFirstButtonReturn {
      changeTabs { list, i in list[i].title = f.stringValue }
    }
  }
  func removeSheet(hide: Bool) {
    changeTabs { list, i in
      if hide { list[i].hidden = true } else { list.remove(at: i) }
      i = list.firstIndex(where: { !$0.hidden }) ?? -1
    }
  }
  func sheetMenu() -> NSMenu {
    let m = NSMenu()
    for title in ["新建工作表", "重命名…", "复制工作表", "隐藏工作表", "删除工作表…", "标签蓝色", "标签橙色", "标签绿色", "移除标签颜色"] {
      let item = m.addItem(withTitle: title, action: #selector(tabCommand(_:)), keyEquivalent: "")
      item.target = self
      item.tag = -1
    }
    for (i, s) in book.sheets.enumerated() where s.hidden {
      let item = m.addItem(
        withTitle: "取消隐藏 · " + s.title, action: #selector(tabCommand(_:)), keyEquivalent: "")
      item.target = self
      item.tag = i
    }
    return m
  }
  @objc func tabCommand(_ item: NSMenuItem) {
    if item.tag >= 0 {
      changeTabs { list, i in
        i = item.tag
        list[i].hidden = false
      }
      return
    }
    switch item.title {
    case "新建工作表": addSheet()
    case "重命名…": renameSheet()
    case "复制工作表": insertSheet(copy: true)
    case "隐藏工作表": removeSheet(hide: true)
    case "删除工作表…":
      let a = NSAlert()
      a.messageText = "删除“" + sheet.title + "”及其全部内容？"
      a.addButton(withTitle: "取消")
      a.addButton(withTitle: "删除")
      if a.runModal() == .alertSecondButtonReturn { removeSheet(hide: false) }
    default:
      changeTabs { list, i in
        list[i].tabColor = ["标签蓝色": "FF2675D8", "标签橙色": "FFDA7411", "标签绿色": "FF12875E"][item.title]
      }
    }
  }
}
