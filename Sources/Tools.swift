import AppKit

extension Editor {
  func mutate(_ work: (Sheet) throws -> Void) {
    finish()
    guard book.warning == nil else {
      NSSound.beep()
      return
    }
    let next = sheet.copySheet()
    do {
      try work(next)
      undo.append(Change(index: index, values: [:], location: grid.point, snapshot: sheet))
      if undo.count > 100 { undo.removeFirst() }
      while undo.lazy.filter({ $0.snapshot != nil }).count > 12 { undo.removeFirst() }
      redo = []
      book.sheets[index] = next
      changed()
      grid.resize()
      update()
      window.makeFirstResponder(grid)
    } catch { self.error(error) }
  }
  func dimension(_ row: Bool, _ i: Int, _ value: CGFloat) {
    mutate { s in
      if row { s.heights[i] = value } else { s.widths[i] = value }
      s.sized = true
    }
  }
  func filter(_ text: String) {
    finish()
    let col = grid.point.col
    sheet.filters[col] = text.isEmpty ? nil : text
    grid.resize()
    grid.select(Cell(0, col))
    window.makeFirstResponder(grid)
  }
  var partialRows: Bool {
    let r = grid.range.0
    return r.count > 1 && (r.lowerBound > 0 || r.upperBound < sheet.height - 1)
  }
  func menuFor(_ group: String) -> NSMenu {
    let menu = NSMenu(title: group)
    menu.autoenablesItems = false
    let col = grid.point.col
    let groups = [
      ("行列", ["上方插入行", "下方插入行", "左侧插入列", "右侧插入列", "-", "删除选中行", "删除选中列"]),
      (
        "布局",
        [
          "冻结首行", "冻结首列", "冻结首行和首列", "取消冻结", "-", "合并单元格", "合并居中", "拆分单元格", "-", "自动换行", "全部边框",
          "外侧边框", "下边框", "无边框",
        ]
      ),
      ("排序", ["升序", "降序", "-", "升序（含首行）", "降序（含首行）"]),
      ("筛选", ["按内容筛选…", "仅显示包含当前值的行", "清除此列筛选", "清除全部筛选"]),
      (
        "格式",
        [
          "加粗", "斜体", "下划线", "-", "左对齐", "居中", "右对齐", "-", "常规", "两位小数", "百分比", "-", "浅黄填充", "浅绿填充",
          "浅蓝填充", "无填充", "-", "红色文字", "绿色文字", "黑色文字",
        ]
      ),
    ]
    for (name, actions) in groups where group == name || group == "全部" {
      if group == "全部" && name != "行列" {
        menu.addItem(.separator())
        menu.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = menuFor(name)
        continue
      }
      if name == "排序" || name == "筛选" {
        let label = Cell.letter(col) + " 列   " + String(sheet[Cell(0, col)].prefix(18))
        menu.addItem(withTitle: label, action: nil, keyEquivalent: "").isEnabled = false
        if name == "排序" {
          menu.addItem(
            withTitle: partialRows ? "按选区行整行排序" : "默认保留表头和末尾汇总行", action: nil, keyEquivalent: ""
          ).isEnabled = false
        }
      }
      for title in actions {
        if title == "-" {
          menu.addItem(.separator())
          continue
        }
        let item = menu.addItem(withTitle: title, action: #selector(runTool(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = book.warning == nil || name == "筛选"
        if title == "清除全部筛选" { item.isEnabled = !sheet.filters.isEmpty }
        if title == "清除此列筛选" { item.isEnabled = sheet.filters[col] != nil }
        if title == "仅显示包含当前值的行" { item.isEnabled = !sheet[grid.point].isEmpty }
        let st = sheet.styles[grid.point]
        if (title == "自动换行" && st?.wrap == true)
          || (title == "冻结首行" && sheet.frozenRow && !sheet.frozenCol)
          || (title == "冻结首列" && sheet.frozenCol && !sheet.frozenRow)
          || (title == "冻结首行和首列" && sheet.frozenCol && sheet.frozenRow)
          || (title == "加粗" && st?.bold == true) || (title == "斜体" && st?.italic == true)
          || (title == "居中" && st?.align == "center") || (title == "两位小数" && st?.decimals == true)
          || (title == "百分比" && st?.percent == true)
        {
          item.state = .on
        }
      }
    }
    if group == "全部" || group == "格式" {
      menu.addItem(.separator())
      for name in ["格式刷", "选择性粘贴…", "清除内容", "清除格式", "全部清除"] {
        menu.addItem(withTitle: name, action: #selector(dailyAction(_:)), keyEquivalent: "")
          .target = self
      }
    }
    return menu
  }
  @objc func popup(_ button: NSButton) {
    finish()
    menuFor(button.title.trimmingCharacters(in: .whitespaces)).popUp(
      positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.height : 0),
      in: button)
  }
  @objc func runTool(_ item: NSMenuItem) { performTool(item.title) }
  func performTool(_ title: String) {
    finish()
    let (rs, cs) = grid.range
    let c = grid.point
    switch title {
    case "冻结首行", "冻结首列", "冻结首行和首列", "取消冻结":
      mutate { s in
        s.frozenRow = title.contains("首行")
        s.frozenCol = title.contains("首列")
        s.paneChanged = true
      }
      grid.select(c)
    case "合并单元格", "合并居中":
      let first = Cell(rs.lowerBound, cs.lowerBound)
      let last = Cell(rs.upperBound, cs.upperBound)
      mutate { s in
        guard s.filters.isEmpty else { throw Problem("请先清除筛选。") }
        try s.register(first, last)
        for r in rs {
          for k in cs {
            let key = Cell(r, k)
            if key != first && !s[key].isEmpty {
              throw Problem("合并会丢失 " + key.name + " 的内容。请先移走左上角以外的数据。")
            }
          }
        }
        if title == "合并居中" {
          s.styles[first, default: CellStyle()].align = "center"
          s.styled.insert(first)
        }
        s.mergeChanged = true
      }
      if sheet.merges[first] == last { grid.select(first) }
    case "拆分单元格":
      let targets = sheet.owners.filter { rs.contains($0.key.row) && cs.contains($0.key.col) }
        .values
      let keys = Set(targets)
      guard !keys.isEmpty else {
        NSSound.beep()
        return
      }
      mutate { s in
        s.owners = s.owners.filter { !keys.contains($0.value) }
        for key in keys { s.merges[key] = nil }
        s.mergeChanged = true
      }
    case "按内容筛选…":
      let a = NSAlert()
      let f = NSTextField(frame: NSMakeRect(0, 0, 300, 26))
      a.messageText = "筛选 " + Cell.letter(c.col) + " 列"
      a.informativeText = "保留表头和末尾汇总行。筛选仅影响显示，保存时保留所有行。"
      f.placeholderString = "输入包含的文字，留空清除此列筛选"
      f.stringValue = sheet.filters[c.col] ?? ""
      a.accessoryView = f
      a.addButton(withTitle: "应用")
      a.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
      a.window.initialFirstResponder = f
      if a.runModal() == .alertFirstButtonReturn { filter(f.stringValue) }
    case "仅显示包含当前值的行": filter(sheet.display(c))
    case "清除此列筛选": filter("")
    case "清除全部筛选":
      sheet.filters = [:]
      filter("")
    case "上方插入行", "下方插入行", "左侧插入列", "右侧插入列", "删除选中行", "删除选中列":
      let row = title.hasSuffix("行")
      let span = row ? rs : cs
      let start =
        title.hasPrefix("下") || title.hasPrefix("右") ? span.upperBound + 1 : span.lowerBound
      let a = AxisEdit(
        row: row, start: start, delta: title.hasPrefix("删除") ? -span.count : span.count)
      mutate { s in try s.transform(a, formulasEnabled: formulaEnabled) }
      grid.select(row ? Cell(start, c.col) : Cell(c.row, start))
    case "升序", "降序", "升序（含首行）", "降序（含首行）":
      let first = partialRows ? rs.lowerBound : title.contains("含首行") ? 0 : 1
      let last = partialRows ? min(sheet.height, rs.upperBound + 1) : sheet.dataEnd
      guard last > first else { return }
      guard sheet.filters.isEmpty else {
        error(Problem("请先清除筛选。"))
        return
      }
      let a = sheet.sortedEdit(c.col, title.hasPrefix("升"), range: first..<last)
      mutate { s in try s.transform(a, formulasEnabled: formulaEnabled) }
    default:
      guard rs.count * cs.count <= 100000 else {
        error(Problem("一次最多设置 10 万个单元格。"))
        return
      }
      let base = sheet.styles[c] ?? CellStyle()
      mutate { s in
        for r in rs where grid.rect(Cell(r, 0)).height > 0 {
          for col in cs {
            let k = Cell(r, col)
            if s.anchor(k) != k { continue }
            var st = s.styles[k] ?? CellStyle()
            switch title {
            case "自动换行": st.wrap = !base.wrap
            case "全部边框", "外侧边框", "下边框", "无边框":
              st.borderChanged = true
              st.edges = []
              let last = s.merges[k] ?? k
              if title == "全部边框" { st.edges = ["top", "bottom", "left", "right"] }
              if title == "下边框" { st.edges = ["bottom"] }
              if title == "外侧边框" {
                if r == rs.lowerBound { st.edges.insert("top") }
                if last.row >= rs.upperBound { st.edges.insert("bottom") }
                if col == cs.lowerBound { st.edges.insert("left") }
                if last.col >= cs.upperBound { st.edges.insert("right") }
              }
            case "加粗": st.bold = !base.bold
            case "下划线": st.underline = !base.underline
            case "斜体": st.italic = !base.italic
            case "左对齐", "居中", "右对齐":
              st.align = title == "居中" ? "center" : title == "左对齐" ? "left" : "right"
            case "常规", "两位小数", "百分比":
              st.decimals = title == "两位小数"
              st.percent = title == "百分比"
              st.numberChanged = true
            case "浅黄填充", "浅绿填充", "浅蓝填充", "无填充":
              st.fill = ["浅黄填充": "FFFFE7A3", "浅绿填充": "FFBDEBD7", "浅蓝填充": "FFCEE6FF"][title]
              st.clearFill = st.fill == nil
            case "红色文字", "绿色文字", "黑色文字":
              st.ink = ["红色文字": "FFCE3434", "绿色文字": "FF118359", "黑色文字": "FF151515"][title]
            default: return
            }
            s.styles[k] = st
            s.styled.insert(k)
          }
        }
      }
    }
  }
}
