import AppKit

extension Editor {
  func setupReplace() {
    root.addSubview(replaceBar)
    replaceBar.isHidden = true
    replaceBar.orientation = .horizontal
    replaceBar.spacing = 8
    replacement.placeholderString = "替换为（留空即删除匹配文字）"
    replacement.widthAnchor.constraint(equalToConstant: 230).isActive = true
    replacement.target = self
    replacement.action = #selector(replaceOne)
    findStatus.textColor = .secondaryLabelColor
    findStatus.lineBreakMode = .byTruncatingTail
    findStatus.setContentHuggingPriority(.defaultLow, for: .horizontal)
    replaceBar.addArrangedSubview(replacement)
    for (name, action) in [
      ("查找下一个", #selector(findNext)), ("替换", #selector(replaceOne)),
      ("全部替换", #selector(replaceAll)),
    ] {
      replaceBar.addArrangedSubview(NSButton(title: name, target: self, action: action))
    }
    replaceBar.addArrangedSubview(findStatus)
    replaceBar.addArrangedSubview(
      NSButton(title: "完成", target: self, action: #selector(closeReplace)))
  }
  @objc func showReplace() {
    find()
    replaceBar.isHidden = false
    findStatus.stringValue = "查找当前表的可见行"
    layout()
  }
  @objc func closeReplace() {
    replaceBar.isHidden = true
    layout()
    window.makeFirstResponder(grid)
  }
  @objc func replaceOne() { replaceMatches(all: false) }
  @objc func replaceAll() { replaceMatches(all: true) }
  func replaceMatches(all: Bool) {
    finish()
    guard book.warning == nil else {
      findStatus.stringValue = "只读工作表"
      return
    }
    let q = search.stringValue
    let new = replacement.stringValue
    guard !q.isEmpty else {
      findStatus.stringValue = "请输入查找内容"
      find()
      return
    }
    var values = [Cell: String]()
    var skipped = 0
    var budget = 0
    func collect(_ c: Cell) throws {
      let old = sheet[c]
      guard old.range(of: q, options: .caseInsensitive) != nil else { return }
      if formulaEnabled && sheet.isFormula(c) {
        skipped += 1
        return
      }
      var text = ""
      var start = old.startIndex
      while let range = old.range(of: q, options: .caseInsensitive, range: start..<old.endIndex) {
        guard range.upperBound > start else { throw Problem("无效的查找内容") }
        text += old[start..<range.lowerBound]
        text += new
        start = range.upperBound
        if text.utf8.count > 131068 { throw Problem("替换后单元格过长") }
      }
      text += old[start...]
      if text == old { return }
      if formulaEnabled && text.hasPrefix("=") && !sheet.texts.contains(c) {
        skipped += 1
        return
      }
      budget += text.utf8.count
      guard budget <= 32_000_000, values.count < 100000, text.utf16.count <= 32767 else {
        throw Problem("替换范围过大，请缩小范围")
      }
      values[c] = text
    }
    do {
      if all {
        for (r, row) in try sheet.materialized().enumerated() where grid.rect(Cell(r, 0)).height > 0
        {
          for k in row.indices where !row[k].isEmpty { try collect(Cell(r, k)) }
        }
      } else {
        if !sheet[grid.point].localizedCaseInsensitiveContains(q) { findNext() }
        try collect(grid.point)
      }
    } catch {
      findStatus.stringValue = error.localizedDescription
      return
    }
    if !values.isEmpty { apply(values) }
    if !all { findNext() }
    findStatus.stringValue = "替换了 \(values.count) 格" + (skipped > 0 ? "，跳过 \(skipped) 格公式" : "")
  }
}
