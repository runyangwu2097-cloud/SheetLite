import Foundation

struct AxisEdit: Codable {
  var row: Bool, start: Int, delta: Int
  var order: [Int: Int] = [:]
  func map(_ n: Int) -> Int? {
    if let v = order[n] { return v }
    if n < start { return n }
    if n + delta < start { return nil }
    return n + delta
  }
  func move(_ c: Cell) -> Cell? {
    guard let n = map(row ? c.row : c.col) else { return nil }
    return row ? Cell(n, c.col) : Cell(c.row, n)
  }
  static let refs = try! NSRegularExpression(
    pattern: #"(?<![.A-Za-z0-9_])(\$?)([A-Za-z]+)(\$?)([1-9][0-9]*)"#)
  func rewrite(_ s: String, offset: Int, columnOffset: Int = 0) throws -> String {
    let t = NSMutableString(string: s)
    let matches = Self.refs.matches(in: s, range: NSRange(location: 0, length: t.length))
    for (i, m) in matches.enumerated().reversed() {
      let x = t.substring(with: m.range(at: 1))
      let y = t.substring(with: m.range(at: 3))
      guard var c = Cell(t.substring(with: m.range(at: 2)) + t.substring(with: m.range(at: 4)))
      else { throw Problem("引用超出范围。") }
      if !order.isEmpty {
        if x.isEmpty { c.col += columnOffset }
        if y.isEmpty { c.row += offset }
      } else if let next = move(c) {
        c = next
      } else {
        let before =
          i > 0
          && (s as NSString).substring(
            with: NSRange(
              location: NSMaxRange(matches[i - 1].range),
              length: m.range.location - NSMaxRange(matches[i - 1].range))
          ).trimmingCharacters(in: .whitespaces) == ":"
        let after =
          i + 1 < matches.count
          && (s as NSString).substring(
            with: NSRange(
              location: NSMaxRange(m.range),
              length: matches[i + 1].range.location - NSMaxRange(m.range))
          ).trimmingCharacters(in: .whitespaces) == ":"
        guard before || after else { throw Problem("删除会使公式 \(s) 失去引用，请先修改公式。") }
        let n = start - (before ? 1 : 0)
        if row { c.row = n } else { c.col = n }
      }
      guard c.row >= 0, c.col >= 0, c.row < 1_048_576, c.col < 16384 else {
        throw Problem("操作会产生无效引用。")
      }
      t.replaceCharacters(in: m.range, with: x + Cell.letter(c.col) + y + String(c.row + 1))
    }
    return t as String
  }
}

extension Sheet {
  func copySheet() -> Sheet {
    let s = Sheet(title, rows)
    s.path = path
    s.hidden = hidden
    s.tabColor = tabColor
    s.styles = styles
    s.changes = changes
    s.formulas = formulas
    s.texts = texts
    s.cached = cached
    s.axes = axes
    s.widths = widths
    s.heights = heights
    s.styled = styled
    s.frozenRow = frozenRow
    s.frozenCol = frozenCol
    s.paneChanged = paneChanged
    s.merges = merges
    s.owners = owners
    s.mergeChanged = mergeChanged
    s.sized = sized
    s.filters = filters
    return s
  }
  var modified: Bool { !axes.isEmpty || hasLayout }
  var dataEnd: Int {
    var n = height
    let summaries = Set(
      formulas.union(changes.keys).filter { isFormula($0) && self[$0].contains(":") }.map(\.row))
    while n > 1
      && (["合计", "总计", "total"].contains(self[Cell(n - 1, 0)].lowercased())
        || summaries.contains(n - 1))
    { n -= 1 }
    return n
  }
  func sortedEdit(_ col: Int, _ ascending: Bool, range: Range<Int>) -> AxisEdit {
    let keys = range.map { r in (r, display(Cell(r, col))) }
    let sorted = keys.sorted { a, b in
      if a.1.isEmpty || b.1.isEmpty { return !a.1.isEmpty && b.1.isEmpty }
      let x = Double(a.1)
      let y = Double(b.1)
      if let x, let y, x.isFinite, y.isFinite { return ascending ? x < y : x > y }
      if (x?.isFinite == true) != (y?.isFinite == true) {
        return ascending ? x?.isFinite == true : y?.isFinite == true
      }
      let cmp = a.1.localizedStandardCompare(b.1)
      return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
    }
    return AxisEdit(
      row: true, start: 0, delta: 0,
      order: Dictionary(uniqueKeysWithValues: zip(sorted.map { $0.0 }, range)))
  }
  func transform(_ a: AxisEdit, formulasEnabled: Bool) throws {
    guard filters.isEmpty else { throw Problem("请先清除筛选，避免修改隐藏行。") }
    let limit = a.row ? 200000 : 2048
    let size =
      a.row
      ? max(height, (heights.keys.max() ?? -1) + 1) : max(width, (widths.keys.max() ?? -1) + 1)
    guard a.start + max(0, a.delta) <= limit, size + max(0, a.delta) <= limit, a.start >= 0,
      a.start < limit
    else { throw Problem("行列超出范围。") }
    if !merges.isEmpty {
      let original = merges
      merges = [:]
      owners = [:]
      for (first, last) in original {
        let overlap = !a.order.isEmpty && (first.row...last.row).contains { a.order[$0] != nil }
        guard !overlap, let start = a.move(first), let end = a.move(last),
          end.row - start.row == last.row - first.row, end.col - start.col == last.col - first.col
        else {
          throw Problem("操作涉及合并区域 " + first.name + ":" + last.name + "，请先拆分该区域。")
        }
        try register(start, end)
      }
      if original != merges { mergeChanged = true }
    }
    if a.delta < 0 && a.start >= size { return }
    var result = rows
    if a.row {
      if !a.order.isEmpty {
        let count = height
        while result.count < count { result.append([""]) }
        let original = result
        for (src, dst) in a.order { result[dst] = original[src] }
      } else if a.delta > 0 {
        result.insert(
          contentsOf: Array(repeating: [""], count: a.delta), at: min(result.count, a.start))
      } else if a.start < result.count {
        result.removeSubrange(a.start..<min(result.count, a.start - a.delta))
      }
    } else {
      guard rows.reduce(0, { $0 + $1.count }) + rows.count * max(0, a.delta) <= 3_000_000 else {
        throw Problem("工作表过大。")
      }
      for i in result.indices {
        if a.delta > 0 && a.start <= result[i].count {
          result[i].insert(contentsOf: Array(repeating: "", count: a.delta), at: a.start)
        } else if a.delta < 0 && a.start < result[i].count {
          result[i].removeSubrange(a.start..<min(result[i].count, a.start - a.delta))
          if result[i].isEmpty { result[i] = [""] }
        }
      }
    }
    func remap<T>(_ dict: [Cell: T]) -> [Cell: T] {
      var out = [Cell: T]()
      for (k, v) in dict { if let c = a.move(k) { out[c] = v } }
      return out
    }
    var updates = remap(changes)
    if formulasEnabled {
      for c in formulas.union(changes.keys) where isFormula(c) {
        if let dest = a.move(c) {
          let value = try a.rewrite(self[c], offset: dest.row - c.row)
          if value != self[c] { updates[dest] = value }
        }
      }
    }
    changes = updates
    rows = result
    initialWidth = result.map(\.count).max() ?? 0
    styles = remap(styles)
    styled = Set(styled.compactMap(a.move))
    texts = Set(texts.compactMap(a.move))
    formulas = Set(formulas.compactMap(a.move))
    cached = [:]
    calculations = [:]
    var dims = [Int: CGFloat]()
    for (i, n) in (a.row ? heights : widths) { if let j = a.map(i) { dims[j] = n } }
    if a.row { heights = dims } else { widths = dims }
    axes.append(a)
    if formulasEnabled {
      for c in formulas.union(changes.keys) where isFormula(c) {
        guard (try? evaluate(c, [])) != nil else { throw Problem("操作会使 \(c.name) 公式失效。") }
      }
    }
  }
}
