import AppKit
import UniformTypeIdentifiers

final class Chrome: Flipped {
  override func draw(_ dirtyRect: NSRect) {
    NSColor.windowBackgroundColor.setFill()
    bounds.fill()
    NSColor.textBackgroundColor.setFill()
    NSMakeRect(0, 49, bounds.width, 33).fill()
    lineColor.setFill()
    for y: CGFloat in [48, 82, bounds.height - 57, bounds.height - 24] {
      NSMakeRect(0, y, bounds.width, 1).fill()
    }
    NSMakeRect(99, 49, 1, 33).fill()
  }
}
struct Change {
  var index: Int
  var values: [Cell: String]
  var location: Cell
  var snapshot: Sheet?
  var workbook: [Sheet]?, structure = false
}
final class Editor: NSObject, NSWindowDelegate, NSTextFieldDelegate {
  let window = NSWindow(
    contentRect: NSMakeRect(0, 0, 1190, 748),
    styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
  let root = Chrome(), scroll = NSScrollView()
  lazy var grid = Grid(self)
  let field = NSTextField(), formula = NSTextField(), address = NSTextField(),
    search = NSSearchField()
  let tabs = NSStackView(), stat = NSTextField(labelWithString: ""),
    meta = NSTextField(labelWithString: "")
  let zoom = NSPopUpButton(), tools = NSStackView(), badge = NSTextField(labelWithString: "")
  let replaceBar = NSStackView(), replacement = NSTextField(),
    findStatus = NSTextField(labelWithString: "")
  weak var autoItem: NSMenuItem?
  var recovery = Recovery()
  var brush: CellStyle?, clip: Block?, clipID = -1
  lazy var plus = NSButton(title: "+", target: self, action: #selector(addSheet))
  var book = Book(), index = 0
  var sheet: Sheet { book.sheets[index] }
  var formulaEnabled: Bool { book.xlsx || book.url == nil }
  var fontSize: CGFloat = 13
  var undo = [Change](), redo = [Change]()
  var finishing = false
  var editing: Cell?
  var tabButtons = [NSButton]()
  let back = NSButton(), forward = NSButton()
  let tabScroll = NSScrollView()
  override init() {
    super.init()
    root.frame = window.contentView!.bounds
    window.contentView = root
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSMakeSize(820, 480)
    window.center()
    window.titleVisibility = .visible
    if let screen = NSScreen.main {
      let f = screen.visibleFrame
      window.setContentSize(NSMakeSize(min(1190, f.width - 32), min(748, f.height - 72)))
      window.center()
    }
    scroll.documentView = grid
    scroll.hasHorizontalScroller = true
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
      object: scroll.contentView)
    for v: NSView in [scroll, formula, address, stat, meta, tabScroll, zoom, tools, search, badge] {
      root.addSubview(v)
    }
    for f in [field, address, formula] {
      f.delegate = self
      f.font = .systemFont(ofSize: 14)
      f.isBordered = false
      f.isBezeled = false
      f.drawsBackground = false
      f.focusRingType = .none
      f.usesSingleLineMode = true
    }
    field.usesSingleLineMode = false
    field.isBordered = true
    field.drawsBackground = true
    field.backgroundColor = .textBackgroundColor
    field.wantsLayer = true
    field.layer?.borderColor = green.cgColor
    field.layer?.borderWidth = 2
    address.alignment = .center
    address.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    address.toolTip = "输入单元格地址并回车"
    let fx = NSTextField(labelWithString: "ƒx")
    fx.font = .systemFont(ofSize: 16, weight: .medium)
    fx.textColor = .secondaryLabelColor
    fx.frame = NSMakeRect(113, 55, 27, 22)
    root.addSubview(fx)
    tools.orientation = .horizontal
    tools.spacing = 5
    tools.alignment = .centerY
    func button(
      _ symbol: String, _ title: String, _ action: Selector, _ button: NSButton = NSButton(),
      text: Bool = false
    ) {
      button.title = text ? " " + title : ""
      button.target = self
      button.action = action
      button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
      button.imagePosition = text ? .imageLeading : .imageOnly
      button.isBordered = false
      button.bezelStyle = .regularSquare
      button.font = .systemFont(ofSize: 13, weight: .medium)
      button.contentTintColor = .labelColor
      button.toolTip = title
      button.setAccessibilityLabel(title)
      button.widthAnchor.constraint(equalToConstant: text ? 60 : 28).isActive = true
      button.heightAnchor.constraint(equalToConstant: 29).isActive = true
      tools.addArrangedSubview(button)
    }
    func divider() {
      let d = NSBox()
      d.boxType = .separator
      d.widthAnchor.constraint(equalToConstant: 1).isActive = true
      d.heightAnchor.constraint(equalToConstant: 19).isActive = true
      tools.addArrangedSubview(d)
    }
    button("doc.badge.plus", "新建", #selector(newFile))
    button("folder", "打开", #selector(openFile), text: true)
    button("square.and.arrow.down", "保存", #selector(save), text: true)
    divider()
    button("arrow.uturn.backward", "撤销", #selector(undoAction), back)
    button("arrow.uturn.forward", "重做", #selector(redoAction), forward)
    divider()
    button("tablecells", "行列", #selector(popup(_:)), text: true)
    button("textformat", "格式", #selector(popup(_:)), text: true)
    divider()
    button("arrow.up.arrow.down", "排序", #selector(popup(_:)), text: true)
    button("line.3.horizontal.decrease.circle", "筛选", #selector(popup(_:)), text: true)
    button("rectangle.split.3x3", "布局", #selector(popup(_:)), text: true)
    button("sum", "求和", #selector(sum))
    button("arrow.left.arrow.right", "替换", #selector(showReplace), text: true)
    setupReplace()
    root.addSubview(plus)
    plus.isBordered = false
    plus.font = .systemFont(ofSize: 21)
    plus.toolTip = "新建工作表"
    tabScroll.drawsBackground = false
    tabScroll.hasHorizontalScroller = true
    tabScroll.scrollerStyle = .overlay
    tabScroll.autohidesScrollers = true
    tabScroll.documentView = tabs
    tabs.orientation = .horizontal
    tabs.spacing = 8
    search.placeholderString = "查找当前表"
    search.target = self
    search.action = #selector(findNext)
    search.sendsWholeSearchString = true
    zoom.addItems(withTitles: ["75%", "90%", "100%", "110%", "125%", "150%"])
    zoom.selectItem(at: 2)
    zoom.target = self
    zoom.action = #selector(scale)
    zoom.isBordered = false
    for f in [stat, meta, badge] {
      f.font = .systemFont(ofSize: 12, weight: .medium)
      f.textColor = .secondaryLabelColor
      f.lineBreakMode = .byTruncatingTail
    }
    badge.textColor = green
    badge.alignment = .right
    stat.alignment = .right
    layout()
    setBook(book)
  }
  @objc func scrolled() {
    grid.needsDisplay = true
    window.invalidateCursorRects(for: grid)
    if let c = editing, field.superview != nil { field.setFrameOrigin(grid.editorRect(c).origin) }
  }
  func windowDidResize(_ notification: Notification) { layout() }
  func layout() {
    let w = root.bounds.width
    let h = root.bounds.height
    tools.frame = NSMakeRect(12, 8, tools.fittingSize.width, 32)
    let sw = min(184, w - tools.frame.maxX - 28)
    search.frame = NSMakeRect(w - sw - 16, 10, sw, 29)
    address.frame = NSMakeRect(4, 55, 90, 21)
    formula.frame = NSMakeRect(142, 55, w - 154, 22)
    let extra: CGFloat = replaceBar.isHidden ? 0 : 40
    replaceBar.frame = NSMakeRect(14, 86, w - 28, 32)
    scroll.frame = NSMakeRect(0, 83 + extra, w, h - 140 - extra)
    tabScroll.frame = NSMakeRect(14, h - 54, w - 150, 28)
    plus.frame = NSMakeRect(min(w - 130, 20 + tabs.fittingSize.width), h - 54, 30, 28)
    tabs.frame = NSMakeRect(0, 0, tabs.fittingSize.width, 28)
    zoom.frame = NSMakeRect(w - 96, h - 54, 82, 28)
    badge.frame = NSMakeRect(w - 111, h - 20, 94, 17)
    stat.frame = NSMakeRect(w - 430, h - 20, 310, 17)
    meta.frame = NSMakeRect(14, h - 20, w - 445, 17)
  }
  func setBook(_ b: Book, at n: Int = 0, cell: Cell = Cell(0, 0)) {
    recovery.cancel()
    recovery.auto = false
    autoItem?.state = .off
    brush = nil
    clip = nil
    book = b
    index = min(n, b.sheets.count - 1)
    if sheet.hidden { index = b.sheets.firstIndex(where: { !$0.hidden }) ?? 0 }
    undo = []
    redo = []
    search.stringValue = ""
    replaceBar.isHidden = true
    replacement.stringValue = ""
    window.title = b.url?.lastPathComponent ?? "未命名表格"
    window.representedURL = b.url
    rebuildTabs()
    activate(cell)
  }
  func rebuildTabs() {
    let b = book
    for v in tabButtons { v.removeFromSuperview() }
    tabButtons = []
    for (i, s) in b.sheets.enumerated() {
      let btn = SheetTab()
      btn.title = s.title
      btn.owner = self
      btn.target = self
      btn.action = #selector(switchTab(_:))
      btn.isHidden = s.hidden
      btn.tag = i
      btn.isBordered = false
      btn.wantsLayer = true
      btn.layer?.cornerRadius = 5
      btn.widthAnchor.constraint(equalToConstant: max(84, btn.fittingSize.width + 24)).isActive =
        true
      btn.heightAnchor.constraint(equalToConstant: 25).isActive = true
      btn.toolTip = s.title
      tabs.addArrangedSubview(btn)
      tabButtons.append(btn)
    }
    layout()
  }
  func activate(_ c: Cell) {
    for b in tabButtons {
      let on = b.tag == index
      b.layer?.backgroundColor =
        (rgb(book.sheets[b.tag].tabColor) ?? green).withAlphaComponent(
          on ? 0.19 : book.sheets[b.tag].tabColor == nil ? 0 : 0.09
        ).cgColor
      b.attributedTitle = NSAttributedString(
        string: book.sheets[b.tag].title,
        attributes: [
          .foregroundColor: rgb(book.sheets[b.tag].tabColor)
            ?? (on ? green : NSColor.secondaryLabelColor),
          .font: NSFont.systemFont(ofSize: 13, weight: on ? .semibold : .regular),
        ])
    }
    tabs.layoutSubtreeIfNeeded()
    tabs.scrollToVisible(tabButtons[index].frame)
    grid.resize()
    grid.select(c)
    window.makeFirstResponder(grid)
  }
  @objc func switchTab(_ sender: NSButton) {
    finish()
    index = sender.tag
    activate(Cell(0, 0))
  }
  func update() {
    let c = grid.point
    if editing == nil {
      address.stringValue = c.name
      formula.stringValue = sheet[c]
    }
    window.isDocumentEdited = book.dirty
    formula.isEditable = book.warning == nil
    badge.stringValue = (book.url?.pathExtension.uppercased() ?? "XLSX")
    back.isEnabled = !undo.isEmpty
    forward.isEnabled = !redo.isEmpty
    meta.stringValue = book.warning ?? "就绪     \(sheet.height) 行  ×  \(sheet.width) 列"
    if !sheet.filters.isEmpty {
      meta.stringValue =
        "筛选中   "
        + sheet.filters.keys.sorted().map { Cell.letter($0) + " 包含 " + sheet.filters[$0]! }.joined(
          separator: "，")
    } else if !book.xlsx && sheet.hasLayout {
      meta.stringValue = "请另存为 XLSX 以保留布局和格式"
    }
    meta.textColor = book.warning == nil ? .secondaryLabelColor : .systemOrange
    meta.toolTip = book.warning
    let (rs, cs) = grid.range
    stat.stringValue = ""
    if grid.point != grid.end {
      let count = rs.count * cs.count
      stat.stringValue = "已选 \(count) 个单元格"
      if count <= 10000 {
        var sum = 0.0
        var n = 0
        for r in rs where grid.rect(Cell(r, 0)).height > 0 {
          for col in cs {
            if let v = Double(sheet.display(Cell(r, col))) {
              sum += v
              n += 1
            }
          }
        }
        if n > 0 {
          stat.stringValue += "     求和 " + format(sum) + "     平均 " + format(sum / Double(n))
        }
      }
    }
  }
  func edit(_ e: NSEvent?) {
    guard book.warning == nil else {
      NSSound.beep()
      return
    }
    let c = grid.point
    editing = c
    var f = grid.editorRect(c)
    f.size.width = max(f.width, min(grid.visibleRect.maxX - f.minX, 280))
    field.frame = f
    field.stringValue = e == nil ? sheet[c] : ""
    grid.addSubview(field)
    window.makeFirstResponder(field)
    field.currentEditor()?.selectAll(nil)
    if let e { field.currentEditor()?.keyDown(with: e) }
  }
  func controlTextDidBeginEditing(_ obj: Notification) {
    if obj.object as? NSTextField === formula { editing = grid.point }
  }
  func controlTextDidChange(_ obj: Notification) {
    if obj.object as? NSTextField === field { formula.stringValue = field.stringValue }
  }
  func controlTextDidEndEditing(_ obj: Notification) {
    guard !finishing else { return }
    if obj.object as? NSTextField === address {
      address.stringValue = grid.point.name
      return
    }
    finish()
  }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    if textView.hasMarkedText() { return false }
    if control === field && NSApp.currentEvent?.modifierFlags.contains(.option) == true
      && NSApp.currentEvent?.keyCode == 36
    {
      lineBreak()
      return true
    }
    let cancel = command == #selector(NSResponder.cancelOperation(_:))
    let tab =
      command == #selector(NSResponder.insertTab(_:))
      || command == #selector(NSResponder.insertBacktab(_:))
    guard cancel || tab || command == #selector(NSResponder.insertNewline(_:)) else { return false }
    if control === address {
      let c = Cell(address.stringValue)
      window.makeFirstResponder(grid)
      if !cancel, let c { grid.select(c) } else { update() }
      return true
    }
    let delta = NSEvent.modifierFlags.contains(.shift) ? -1 : 1
    finish(cancel)
    window.makeFirstResponder(grid)
    if !cancel {
      let c = grid.point
      let last = delta > 0 ? sheet.merges[c] ?? c : c
      grid.select(Cell(tab ? c.row : last.row + delta, tab ? last.col + delta : c.col))
    }
    return true
  }
  func finish(_ cancel: Bool = false) {
    guard !finishing, let c = editing else { return }
    finishing = true
    let input = field.superview == nil ? formula : field
    let value = input.currentEditor()?.string ?? input.stringValue
    editing = nil
    input.abortEditing()
    field.removeFromSuperview()
    if !cancel && value != sheet[c] { apply([c: value]) }
    finishing = false
    update()
  }
  func swap(_ action: Change) -> Change {
    if let pages = action.workbook {
      let prev = Change(
        index: index, values: [:], location: grid.point, workbook: book.sheets,
        structure: book.structure)
      book.sheets = pages
      book.structure = action.structure
      index = action.index
      rebuildTabs()
      return prev
    }
    index = action.index
    if let snapshot = action.snapshot {
      let prev = sheet
      book.sheets[index] = snapshot
      return Change(index: index, values: [:], location: action.location, snapshot: prev)
    }
    var old = [Cell: String]()
    for (c, v) in action.values {
      old[c] = sheet[c]
      sheet[c] = v
    }
    grid.needsDisplay = true
    return Change(index: index, values: old, location: action.location)
  }
  func apply(_ values: [Cell: String]) {
    guard book.warning == nil, !values.isEmpty else {
      NSSound.beep()
      return
    }
    guard !values.keys.contains(where: { sheet.anchor($0) != $0 }) else {
      error(Problem("写入区域包含合并单元格，请先拆分。"))
      return
    }
    undo.append(swap(Change(index: index, values: values, location: grid.point)))
    if undo.count > 100 { undo.removeFirst() }
    redo = []
    changed()
    grid.resize()
    update()
  }
  @objc func undoAction() {
    finish()
    if let a = undo.popLast() {
      redo.append(swap(a))
      activate(a.location)
      changed()
    }
  }
  @objc func redoAction() {
    finish()
    if let a = redo.popLast() {
      undo.append(swap(a))
      activate(a.location)
      changed()
    }
  }
  func erase() {
    let (rs, cs) = grid.range
    guard rs.count * cs.count <= 100000 else {
      error(Problem("一次最多清除 10 万个单元格。"))
      return
    }
    var values = [Cell: String]()
    for r in rs where grid.rect(Cell(r, 0)).height > 0 {
      for col in cs {
        let c = Cell(r, col)
        if !sheet[c].isEmpty { values[c] = "" }
      }
    }
    apply(values)
  }
  @discardableResult func copyRange() -> Bool {
    let (rs, cs) = grid.range
    guard rs.count * cs.count <= 100000 else {
      error(Problem("一次最多复制 10 万个单元格。"))
      return false
    }
    let s = rs.filter { grid.rect(Cell($0, 0)).height > 0 }.map { r in
      Delimited.join(cs.map { sheet[Cell(r, $0)] }, "\t")
    }.joined(
      separator: "\n")
    NSPasteboard.general.clearContents()
    let ok = NSPasteboard.general.setString(s, forType: .string)
    clip = ok && sheet.filters.isEmpty ? Block(sheet, rs, cs, formulaEnabled) : nil
    clipID = NSPasteboard.general.changeCount
    return ok
  }
  func pasteRange() {
    guard sheet.filters.isEmpty else {
      error(Problem("请先清除筛选，避免覆盖隐藏行。"))
      return
    }
    guard let s = NSPasteboard.general.string(forType: .string) else { return }
    do {
      let rows = try Delimited.parse(s, "\t")
      let start = grid.point
      var changes = [Cell: String]()
      for (r, row) in rows.enumerated() {
        for (col, value) in row.enumerated() {
          let c = Cell(start.row + r, start.col + col)
          guard c.row < 200000, c.col < 2048, changes.count < 100000 else {
            throw Problem("粘贴区域超出限制。")
          }
          changes[c] = value
        }
      }
      if changes.count > 1 && changes.keys.contains(where: { !sheet[$0].isEmpty }) {
        let alert = NSAlert()
        alert.messageText = "粘贴区域含已有内容"
        alert.informativeText = "将写入 " + String(changes.count) + " 个单元格。可以使用 ⌘Z 撤销。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "覆盖")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
      }
      apply(changes)
    } catch { self.error(error) }
  }
  @objc func cutCells() {
    finish()
    if copyRange() { erase() }
  }
  @objc func copyCells() {
    finish()
    copyRange()
  }
  @objc func pasteCells() {
    finish()
    pasteRange()
  }
  @objc func sum() {
    finish()
    guard formulaEnabled else {
      error(Problem("CSV / TSV 仅保存文本。请另存为 XLSX 再使用公式。"))
      return
    }
    let (rs, cs) = grid.range
    guard rs.upperBound < 199999 else { return }
    let dest = Cell(rs.upperBound + 1, cs.lowerBound)
    guard sheet[dest].isEmpty else {
      error(Problem("选区下方已有数据，请先留出空白单元格。"))
      return
    }
    grid.select(dest)
    apply([
      dest:
        "=SUM(\(Cell(rs.lowerBound,cs.lowerBound).name):\(Cell(rs.upperBound,cs.upperBound).name))"
    ])
  }
  @objc func narrow() {
    grid.cw = max(76, grid.cw - 12)
    grid.resize()
    grid.select(grid.point)
  }
  @objc func widen() {
    grid.cw = min(400, grid.cw + 12)
    grid.resize()
    grid.select(grid.point)
  }
  @objc func scale() {
    let n = CGFloat([75, 90, 100, 110, 125, 150][zoom.indexOfSelectedItem]) / 100
    fontSize = 13 * n
    grid.rh = 30 * n
    grid.cw = 132 * n
    grid.resize()
    grid.select(grid.point)
  }
  @objc func find() {
    finish()
    window.makeFirstResponder(search)
    search.selectText(nil)
  }
  @objc func findNext() {
    finish()
    let q = search.stringValue
    guard !q.isEmpty else { return }
    let start = grid.point
    var first: Cell?
    guard let rows = try? sheet.materialized() else { return }
    for (i, row) in rows.enumerated() where grid.rect(Cell(i, 0)).height > 0 {
      for col in row.indices {
        let c = Cell(i, col)
        if sheet[c].localizedCaseInsensitiveContains(q) {
          if i > start.row || (i == start.row && col > start.col) {
            grid.select(c)
            findStatus.stringValue = c.name
            return
          }
          if first == nil { first = c }
        }
      }
    }
    if let first {
      grid.select(first)
      findStatus.stringValue = first.name
    } else {
      findStatus.stringValue = "未找到"
      NSSound.beep()
    }
  }
}
