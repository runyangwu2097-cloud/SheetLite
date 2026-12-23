import AppKit

struct Block {
  struct Entry {
    let key: Cell, raw: String, value: String, style: CellStyle, formula: Bool, text: Bool
  }
  let items: [[Entry]]
  var height: Int { items.count }
  var width: Int { items[0].count }
  init(_ s: Sheet, _ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ formulas: Bool) {
    items = rs.map { r in
      cs.map { k in
        let c = Cell(r, k)
        return Entry(
          key: c, raw: s[c], value: formulas ? s.display(c) : s[c],
          style: s.styles[c] ?? CellStyle(), formula: formulas && s.isFormula(c),
          text: s.texts.contains(c))
      }
    }
  }
  static func sequence(_ first: String, _ second: String?, _ step: Int) -> String? {
    if let x = Double(first), numeric(first) {
      let diff = second.flatMap(Double.init).map { $0 - x } ?? 1
      return format(x + Double(step) * diff)
    }
    for prefix in ["星期", "周"] {
      let days = Array("一二三四五六日")
      if first.count == prefix.count + 1 && first.hasPrefix(prefix), let last = first.last,
        let n = days.firstIndex(of: last)
      {
        return prefix + String(days[(n + step) % 7])
      }
    }
    if first.count == 10 && (first.contains("-") || first.contains("/")) {
      let f = DateFormatter()
      f.locale = Locale(identifier: "en_US_POSIX")
      f.timeZone = TimeZone(secondsFromGMT: 0)
      f.dateFormat = first.contains("-") ? "yyyy-MM-dd" : "yyyy/MM/dd"
      if let date = f.date(from: first) {
        let delta = second.flatMap { f.date(from: $0) }?.timeIntervalSince(date) ?? 86400
        return f.string(from: date.addingTimeInterval(delta * Double(step)))
      }
    }
    return nil
  }
  func write(to s: Sheet, start: Cell, rows: Int, cols: Int, mode: String, vertical: Bool = true)
    throws
  {
    guard start.row >= 0, start.col >= 0, start.row + rows <= 200000, start.col + cols <= 2048,
      rows * cols <= 100000, s.filters.isEmpty
    else { throw Problem("请先清除筛选，单次操作最多 10 万格。") }
    let translate = AxisEdit(row: true, start: 0, delta: 0, order: [0: 0])
    for r in 0..<rows {
      for k in 0..<cols {
        let dest = Cell(start.row + r, start.col + k)
        let item = items[r % height][k % width]
        if mode == "series" && r < height && k < width { continue }
        guard s.owners[dest] == nil else { throw Problem("请先拆分选区内的合并单元格。") }
        if mode != "values" && mode != "formulas"
          && (item.style != CellStyle() || s.styles[dest] != nil || mode == "styles")
        {
          s.styles[dest] = item.style
          s.styled.insert(dest)
        }
        if mode == "styles" { continue }
        var raw = mode == "values" ? item.value : item.raw
        if item.formula && mode != "values" && mode != "move" {
          raw = try translate.rewrite(
            raw, offset: dest.row - item.key.row, columnOffset: dest.col - item.key.col)
        } else if mode == "series" {
          let first = vertical ? items[0][k] : items[r][0]
          let second =
            vertical ? (height > 1 ? items[1][k].raw : nil) : (width > 1 ? items[r][1].raw : nil)
          if !first.formula, let value = Self.sequence(first.raw, second, vertical ? r : k) {
            raw = value
          }
        }
        s[dest] = raw
        if item.text || (!item.formula && raw.hasPrefix("=")) {
          s.texts.insert(dest)
        } else {
          s.texts.remove(dest)
        }
        if item.formula && mode != "values" {
          s.formulas.insert(dest)
        } else {
          s.formulas.remove(dest)
        }
        s.changes[dest] = raw
      }
    }
  }
}

extension Editor {
  func transfer(
    _ block: Block, _ start: Cell, _ rows: Int, _ cols: Int, _ mode: String, vertical: Bool = true
  ) {
    mutate { s in
      if mode == "move" {
        for row in block.items {
          for v in row {
            guard s.owners[v.key] == nil else { throw Problem("请先拆分合并区域。") }
            s[v.key] = ""
            s.styles[v.key] = CellStyle()
            s.styled.insert(v.key)
          }
        }
      }
      try block.write(to: s, start: start, rows: rows, cols: cols, mode: mode, vertical: vertical)
    }
  }
  func fillSelection(_ vertical: Bool) {
    let (rs, cs) = grid.range
    guard rs.count * cs.count <= 100000, (vertical ? rs.count : cs.count) > 1 else { return }
    let origin = Cell(rs.lowerBound, cs.lowerBound)
    let block = Block(
      sheet, vertical ? origin.row...origin.row : rs, vertical ? cs : origin.col...origin.col,
      formulaEnabled)
    transfer(block, origin, rs.count, cs.count, "copy", vertical: vertical)
  }
  func dragBlock(_ target: Cell, fill: Bool, copy: Bool) {
    let (rs, cs) = grid.range
    guard rs.count * cs.count <= 100000, sheet.filters.isEmpty else {
      NSSound.beep()
      return
    }
    let first = Cell(rs.lowerBound, cs.lowerBound)
    guard !sheet.owners.keys.contains(where: { rs.contains($0.row) && cs.contains($0.col) }) else {
      error(Problem("请先拆分选区内的合并单元格。"))
      return
    }
    let vertical = target.row - rs.upperBound >= target.col - cs.upperBound
    let start = fill ? first : target
    let h = fill && vertical ? target.row - start.row + 1 : rs.count
    let w = fill && !vertical ? target.col - start.col + 1 : cs.count
    guard h >= rs.count, w >= cs.count, h * w <= 100000, start.row >= 0, start.col >= 0,
      start.row + h <= 200000, start.col + w <= 2048
    else { return }
    if fill && h == rs.count && w == cs.count { return }
    var occupied = false
    for r in start.row..<(start.row + h) {
      for k in start.col..<(start.col + w) where !(rs.contains(r) && cs.contains(k)) {
        if !sheet[Cell(r, k)].isEmpty { occupied = true }
      }
    }
    if occupied {
      let a = NSAlert()
      a.messageText = "目标区域已有数据，是否覆盖？"
      a.addButton(withTitle: "取消")
      a.addButton(withTitle: "覆盖")
      guard a.runModal() == .alertSecondButtonReturn else { return }
    }
    transfer(
      Block(sheet, rs, cs, formulaEnabled), start, h, w, fill ? "series" : copy ? "copy" : "move",
      vertical: vertical)
    grid.select(start, reveal: false)
    grid.select(Cell(start.row + h - 1, start.col + w - 1), extend: true)
  }
  func fillAdjacent() {
    let (rs, cs) = grid.range
    var last = rs.upperBound
    guard last + 1 < sheet.height else { return }
    let adj = [cs.lowerBound - 1, cs.upperBound + 1].first {
      $0 >= 0 && !sheet[Cell(last + 1, $0)].isEmpty
    }
    guard let adj else { return }
    let limit = sheet.height
    while last + 1 < limit && !sheet[Cell(last + 1, adj)].isEmpty { last += 1 }
    dragBlock(Cell(last, cs.upperBound), fill: true, copy: false)
  }
  func autoFit(row: Bool, index: Int) {
    let font = NSFont.systemFont(ofSize: 13)
    var size: CGFloat = row ? 30 : 44
    for i in 0..<(row ? sheet.width : sheet.height) {
      let c = row ? Cell(index, i) : Cell(i, index)
      if sheet[c].isEmpty { continue }
      let value = String(sheet.display(c).prefix(1024)) as NSString
      let width = row ? max(10, grid.rect(c).width / grid.scale - 14) : 1800
      let box = value.boundingRect(
        with: NSSize(width: width, height: 540),
        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
      size = max(size, ceil(row ? box.height + 10 : box.width + 22))
    }
    dimension(row, index, min(row ? 540 : 1800, size))
  }
  func jump(_ dr: Int, _ dc: Int, extend: Bool) {
    var at = extend ? grid.end : grid.point
    let maxR = min(199999, max(sheet.height, at.row))
    let maxC = min(2047, max(sheet.width, at.col))
    func next(_ c: Cell) -> Cell { Cell(c.row + dr, c.col + dc) }
    func valid(_ c: Cell) -> Bool { c.row >= 0 && c.col >= 0 && c.row <= maxR && c.col <= maxC }
    let n = next(at)
    let continuous = valid(n) && !sheet[n].isEmpty && !sheet[at].isEmpty
    while valid(next(at)) {
      let p = next(at)
      if continuous && sheet[p].isEmpty { break }
      at = p
      if !continuous && !sheet[p].isEmpty { break }
    }
    grid.select(at, extend: extend)
  }
}

extension Editor {
  func lineBreak() {
    guard let tv = field.currentEditor() as? NSTextView else { return }
    tv.setSelectedRange(NSRange(location: tv.selectedRange().upperBound, length: 0))
    tv.insertText("\n", replacementRange: tv.selectedRange())
    field.frame.size.height += 20
  }
  func formatRange(_ style: CellStyle, erase: Bool = false) {
    let (rs, cs) = grid.range
    guard rs.count * cs.count <= 100000 else { return }
    mutate { s in
      for r in rs where grid.rect(Cell(r, 0)).height > 0 {
        for k in cs {
          let c = Cell(r, k)
          s.styles[c] = style
          s.styled.insert(c)
          if erase { s[c] = "" }
        }
      }
    }
  }
  @objc func dailyAction(_ sender: NSMenuItem) {
    finish()
    let (rs, cs) = grid.range
    switch sender.title {
    case "向下填充": fillSelection(true)
    case "向右填充": fillSelection(false)
    case "设置单元格格式…": menuFor("格式").popUp(positioning: nil, at: NSPoint(x: 260, y: 46), in: root)
    case "格式刷":
      brush = sheet.styles[grid.point] ?? CellStyle()
      meta.stringValue = "格式刷 · 拖选目标区域，Esc 取消"
    case "清除内容": erase()
    case "清除格式", "全部清除": formatRange(CellStyle(), erase: sender.title == "全部清除")
    case "插入当前日期":
      let f = DateFormatter()
      f.locale = Locale(identifier: "en_US_POSIX")
      f.dateFormat = "yyyy-MM-dd"
      apply([grid.point: f.string(from: Date())])
    case "选择性粘贴…":
      guard let clip, clipID == NSPasteboard.general.changeCount else {
        pasteRange()
        return
      }
      let a = NSAlert()
      a.messageText = "选择性粘贴"
      a.informativeText = "从 " + grid.point.name + " 开始覆盖目标区域，可按 ⌘Z 撤销。"
      for title in ["仅值", "公式和常量", "仅格式", "取消"] { a.addButton(withTitle: title) }
      let mode = a.runModal().rawValue - 1000
      if (0...2).contains(mode) {
        transfer(
          clip, Cell(rs.lowerBound, cs.lowerBound), max(clip.height, rs.count),
          max(clip.width, cs.count), ["values", "formulas", "styles"][mode])
      }
    default: performTool(sender.title)
    }
  }
}
