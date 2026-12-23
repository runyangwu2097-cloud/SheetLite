import Foundation
import ZIPFoundation

private let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
private let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
private let bad = Problem("工作簿结构无效或不支持。")
private func xml(_ data: Data?) throws -> XMLDocument {
  guard let data, let s = String(data: data, encoding: .utf8), !s.contains("<!DOCTYPE"),
    !s.contains("<!ENTITY"), !s.contains("\0")
  else { throw bad }
  let doc = try XMLDocument(
    data: data,
    options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace, .nodePreservePrefixes])
  guard doc.rootElement() != nil else { throw bad }
  return doc
}
extension XMLElement {
  fileprivate func elems(_ key: String) -> [XMLElement] {
    (children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == key }
  }
  fileprivate func one(_ key: String) -> XMLElement? { elems(key).first }
  fileprivate func attr(_ key: String) -> String? {
    (attributes ?? []).first { $0.name == key }?.stringValue
  }
  fileprivate func set(_ key: String, _ value: String) {
    removeAttribute(forName: key)
    addAttribute(XMLNode.attribute(withName: key, stringValue: value) as! XMLNode)
  }
  fileprivate var plain: String {
    one("t")?.stringValue ?? elems("r").map { $0.one("t")?.stringValue ?? "" }.joined()
  }
  fileprivate func insert(_ item: XMLElement, before next: XMLElement?) {
    if let next { insertChild(item, at: next.index) } else { addChild(item) }
  }
}
func numeric(_ s: String) -> Bool {
  guard !s.isEmpty, s.count <= 16, let n = Double(s), n.isFinite else { return false }
  return s.range(of: #"^-?(0|[1-9][0-9]*)(\.[0-9]+)?$"#, options: .regularExpression) != nil
    && s.filter(\.isNumber).count <= 15
}
extension Sheet {
  func isFormula(_ c: Cell) -> Bool {
    if changes[c] != nil { return self[c].hasPrefix("=") && !texts.contains(c) }
    return formulas.contains(c)
  }
  func display(_ c: Cell) -> String {
    if !isFormula(c) { return self[c] }
    if let n = try? evaluate(c, []) { return format(n) }
    return cached[c] ?? self[c]
  }
  func evaluate(_ c: Cell, _ path: Set<Cell>) throws -> Double {
    if let n = calculations[c] { return n }
    let raw = self[c]
    if !isFormula(c) {
      if raw.isEmpty { return 0 }
      guard let n = Double(raw), n.isFinite else { throw bad }
      return n
    }
    guard path.count < 32, !path.contains(c), raw.count < 256 else { throw bad }
    var parser = Calculation(
      tokens: Array(raw.dropFirst().uppercased().filter { !$0.isWhitespace && $0 != "$" }),
      sheet: self, path: path.union([c]))
    let value = try parser.expression()
    guard parser.i == parser.tokens.count, value.isFinite else { throw bad }
    calculations[c] = value
    return value
  }
}
func format(_ n: Double) -> String { String(format: "%.15g", n) }

private struct Calculation {
  let tokens: [Character], sheet: Sheet, path: Set<Cell>
  var i = 0
  mutating func eat(_ c: Character) -> Bool {
    guard i < tokens.count, tokens[i] == c else { return false }
    i += 1
    return true
  }
  mutating func word() -> String {
    let start = i
    while i < tokens.count && (tokens[i].isLetter || tokens[i].isNumber || tokens[i] == ".") {
      i += 1
    }
    return String(tokens[start..<i])
  }
  mutating func expression() throws -> Double {
    var n = try term()
    while true {
      if eat("+") { n += try term() } else if eat("-") { n -= try term() } else { return n }
    }
  }
  mutating func term() throws -> Double {
    var n = try factor()
    while true {
      if eat("*") { n *= try factor() } else if eat("/") { n /= try factor() } else { return n }
    }
  }
  mutating func factor() throws -> Double {
    if eat("-") { return try -factor() }
    if eat("(") {
      let v = try expression()
      guard eat(")") else { throw bad }
      return v
    }
    let w = word()
    if let n = Double(w) { return n }
    if let c = Cell(w) { return try sheet.evaluate(c, path) }
    guard ["SUM", "AVERAGE", "COUNT", "MIN", "MAX"].contains(w), eat("("), let a = Cell(word()),
      eat(":"), let b = Cell(word()), eat(")"),
      b.row >= a.row, b.col >= a.col, (b.row - a.row + 1) * (b.col - a.col + 1) <= 50000
    else { throw bad }
    var values = [Double]()
    for r in a.row...b.row {
      for col in a.col...b.col {
        let c = Cell(r, col)
        if sheet.isFormula(c) || (!sheet.texts.contains(c) && Double(sheet[c]) != nil) {
          values.append(try sheet.evaluate(c, path))
        }
      }
    }
    switch w {
    case "SUM": return values.reduce(0, +)
    case "COUNT": return Double(values.count)
    case "AVERAGE": return values.reduce(0, +) / Double(values.count)
    case "MIN": return values.min() ?? 0
    default: return values.max() ?? 0
    }
  }
}

extension Book {
  func readWorkbook(_ data: Data) throws {
    let archive = try Archive(data: data, accessMode: .read)
    var bytes = 0
    for e in archive {
      if e.type == .directory { continue }
      guard e.type == .file, parts[e.path] == nil, parts.count < 2000, !e.path.contains(".."),
        !e.path.hasPrefix("/"), e.uncompressedSize < 24 * 1024 * 1024
      else { throw bad }
      var buf = Data()
      let crc = try archive.extract(e) { chunk in
        bytes += chunk.count
        guard bytes < 64 * 1024 * 1024, buf.count + chunk.count <= e.uncompressedSize else {
          throw bad
        }
        buf.append(chunk)
      }
      guard crc == e.checksum, buf.count == e.uncompressedSize else { throw bad }
      parts[e.path] = buf
      if [
        "xl/charts/", "xl/drawings/", "xl/externalLinks/", "xl/pivot", "xl/tables/",
        "_xmlsignatures/", "xl/vba", "xl/calcChain", "xl/embeddings/",
      ].contains(where: e.path.hasPrefix) {
        warning = "包含复杂工作簿对象，已进入只读预览。"
      }
    }
    let wb = try xml(parts["xl/workbook.xml"]).rootElement()!
    if (wb.one("workbookProtection")?.attributes?.isEmpty == false)
      || wb.one("definedNames")?.one("definedName") != nil
    {
      warning = "受保护或包含命名区域，仅供预览。"
    }
    let links = try xml(parts["xl/_rels/workbook.xml.rels"]).rootElement()!.elems("Relationship")
    var shared = [String]()
    if let strings = parts["xl/sharedStrings.xml"] {
      shared = try xml(strings).rootElement()!.elems("si").map(\.plain)
    }
    var styles = [CellStyle]()
    if let data = parts["xl/styles.xml"] {
      let st = try xml(data).rootElement()!
      let fills = st.one("fills")?.elems("fill") ?? []
      let borders = st.one("borders")?.elems("border") ?? []
      let fonts = st.one("fonts")?.elems("font") ?? []
      for xf in st.one("cellXfs")?.elems("xf") ?? [] {
        let fi = Int(xf.attr("fillId") ?? "") ?? -1
        let fo = Int(xf.attr("fontId") ?? "") ?? -1
        var style = CellStyle()
        style.source = styles.count
        style.wrap = ["1", "true"].contains(xf.one("alignment")?.attr("wrapText") ?? "")
        if let bi = Int(xf.attr("borderId") ?? ""), borders.indices.contains(bi) {
          for side in ["left", "right", "top", "bottom"] {
            if let line = borders[bi].one(side)?.attr("style"), line != "none" {
              style.edges.insert(side)
            }
          }
        }
        style.align = xf.one("alignment")?.attr("horizontal")
        style.percent = ["9", "10"].contains(xf.attr("numFmtId") ?? "")
        if fills.indices.contains(fi) {
          style.fill = fills[fi].one("patternFill")?.one("fgColor")?.attr("rgb")
        }
        if fonts.indices.contains(fo) {
          style.ink = fonts[fo].one("color")?.attr("rgb")
          style.bold = fonts[fo].one("b") != nil && fonts[fo].one("b")?.attr("val") != "0"
          style.underline = fonts[fo].one("u") != nil
          style.italic = fonts[fo].one("i") != nil && fonts[fo].one("i")?.attr("val") != "0"
        }
        style.decimals = xf.attr("numFmtId") == "2"
        styles.append(style)
      }
    }
    var slots = 0
    for entry in wb.one("sheets")?.elems("sheet") ?? [] {
      guard let rid = entry.attr("r:id"),
        let target = links.first(where: { $0.attr("Id") == rid })?.attr("Target")
      else { throw bad }
      let sheet = Sheet(entry.attr("name") ?? "Sheet")
      sheet.hidden = entry.attr("state") == "hidden"
      if entry.attr("state") == "veryHidden" {
        warning = "含深度隐藏的工作表，仅供预览。"
        continue
      }
      sheet.path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
      let root = try xml(parts[sheet.path]).rootElement()!
      sheet.tabColor = root.one("sheetPr")?.one("tabColor")?.attr("rgb")
      guard let body = root.one("sheetData") else { throw bad }
      if [
        "sheetProtection", "dataValidations", "drawing", "tableParts",
        "conditionalFormatting",
      ].contains(where: { root.one($0) != nil }) {
        warning = "工作表包含保护或高级格式，仅供预览。"
      }
      if let pane = root.one("sheetViews")?.one("sheetView")?.one("pane") {
        let x = Double(pane.attr("xSplit") ?? "0")
        let y = Double(pane.attr("ySplit") ?? "0")
        if pane.attr("state") == "frozen", x == 0 || x == 1, y == 0 || y == 1 {
          sheet.frozenCol = x == 1
          sheet.frozenRow = y == 1
        } else {
          warning = "仅支持冻结首行或首列，复杂窗格为只读。"
        }
      }
      for m in root.one("mergeCells")?.elems("mergeCell") ?? [] {
        let pair = (m.attr("ref") ?? "").split(separator: ":")
        guard pair.count == 2, let a = Cell(String(pair[0])), let b = Cell(String(pair[1])) else {
          throw bad
        }
        try sheet.register(a, b)
      }
      for col in root.one("cols")?.elems("col") ?? [] {
        if let a = Int(col.attr("min") ?? ""), let b = Int(col.attr("max") ?? ""), a > 0, a <= b,
          a <= 2048, let w = Double(col.attr("width") ?? ""), w.isFinite
        {
          for i in a...min(b, 2048) { sheet.widths[i - 1] = min(1800, max(36, w * 7)) }
        }
      }
      for row in body.elems("row") {
        if let r = Int(row.attr("r") ?? ""), r > 0, r <= 200000,
          let h = Double(row.attr("ht") ?? ""), h.isFinite
        {
          sheet.heights[r - 1] = min(540, max(18, h * 4 / 3))
        }
        for node in row.elems("c") {
          guard let c = Cell(node.attr("r") ?? ""), Int(row.attr("r") ?? "") == c.row + 1 else {
            throw bad
          }
          if let i = Int(node.attr("s") ?? ""), styles.indices.contains(i) {
            sheet.styles[c] = styles[i]
          }
          let raw = node.one("v")?.stringValue ?? ""
          var value = raw
          if let f = node.one("f") {
            value = "=" + (f.stringValue ?? "")
            sheet.formulas.insert(c)
            if !raw.isEmpty { sheet.cached[c] = raw }
            if f.attr("t") != nil { warning = "包含特殊公式，仅供预览。" }
          } else {
            switch node.attr("t") ?? "n" {
            case "s":
              guard let i = Int(raw), shared.indices.contains(i) else { throw bad }
              value = shared[i]
              sheet.texts.insert(c)
            case "inlineStr":
              value = node.one("is")?.plain ?? ""
              sheet.texts.insert(c)
            case "str": sheet.texts.insert(c)
            case "b": value = raw == "1" ? "TRUE" : "FALSE"
            default: break
            }
          }
          slots += max(
            0, c.col + 1 - (sheet.rows.indices.contains(c.row) ? sheet.rows[c.row].count : 0))
          guard slots <= 3_000_000 else { throw bad }
          try sheet.put(value, c)
        }
      }
      if sheet.owners.contains(where: { $0.key != $0.value && !sheet[$0.key].isEmpty }) {
        warning = "合并区域含隐藏数据，仅供预览。"
      }
      sheets.append(sheet)
      if sheet.formulas.contains(where: { (try? sheet.evaluate($0, [])) == nil }) {
        warning = "存在暂不支持的公式，仅供预览。"
      }
    }
    guard sheets.contains(where: { !$0.hidden }) else { throw bad }
  }
  func workbookData() throws -> Data {
    var files = parts
    if !xlsx {
      files["[Content_Types].xml"] = Data(
        """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """.utf8)
      func link(_ kind: String, _ target: String) -> Data {
        Data(
          """
          <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\(rel)/\(kind)" Target="\(target)"/></Relationships>
          """.utf8)
      }
      files["_rels/.rels"] = link("officeDocument", "xl/workbook.xml")
      files["xl/_rels/workbook.xml.rels"] = link("worksheet", "worksheets/sheet1.xml")
      files["xl/workbook.xml"] = Data(
        """
        <workbook xmlns="\(ns)" xmlns:r="\(rel)"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>
        """.utf8)
    }
    var styleDoc: XMLDocument?
    var ids = [CellStyle: Int]()
    if sheets.contains(where: { !$0.styled.isEmpty }) {
      if files["xl/styles.xml"] == nil {
        let links = try xml(files["xl/_rels/workbook.xml.rels"])
        let types = try xml(files["[Content_Types].xml"])
        let link = XMLElement(name: "Relationship")
        link.set("Id", "rIdSheetLiteStyles")
        link.set("Type", rel + "/styles")
        link.set("Target", "styles.xml")
        links.rootElement()!.addChild(link)
        let type = XMLElement(name: "Override")
        type.set("PartName", "/xl/styles.xml")
        type.set(
          "ContentType", "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml")
        types.rootElement()!.addChild(type)
        files["xl/_rels/workbook.xml.rels"] = links.xmlData()
        files["[Content_Types].xml"] = types.xmlData()
        files["xl/styles.xml"] = Data(
          """
          <styleSheet xmlns="\(ns)"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
          """.utf8)
      }
      styleDoc = try xml(files["xl/styles.xml"])
    }
    let paths = try sheetPaths(&files)
    for (i, sheet) in sheets.enumerated()
    where structure || !xlsx || !sheet.changes.isEmpty || sheet.modified {
      let path = paths[i]
      let doc = try xml(
        files[path] ?? Data("<worksheet xmlns=\"\(ns)\"><sheetData/></worksheet>".utf8))
      let root = doc.rootElement()!
      let body = root.one("sheetData")!
      if structure {
        root.one("sheetViews")?.one("sheetView")?.removeAttribute(forName: "tabSelected")
        let props = root.one("sheetPr") ?? XMLElement(name: "sheetPr")
        if let color = sheet.tabColor {
          if props.parent == nil { root.insertChild(props, at: 0) }
          props.one("tabColor")?.detach()
          let tab = XMLElement(name: "tabColor")
          tab.set("rgb", color)
          props.insertChild(tab, at: 0)
        } else if props.one("tabColor")?.attr("rgb") != nil {
          props.one("tabColor")?.detach()
        }
      }
      root.one("dimension")?.detach()
      sheet.writeLayout(root, body)
      try sheet.adjustXML(root, body)
      var dirty = Set(sheet.changes.keys).union(sheet.formulas)
      let content = dirty
      dirty.formUnion(sheet.styled)
      if !xlsx {
        for (r, row) in sheet.rows.enumerated() {
          for col in row.indices where !row[col].isEmpty { dirty.insert(Cell(r, col)) }
        }
      }
      var byRow = [Int: XMLElement]()
      for row in body.elems("row") { if let n = Int(row.attr("r") ?? "") { byRow[n - 1] = row } }
      var last = byRow.keys.max() ?? -1
      for (r, columns) in Dictionary(grouping: dirty, by: \.row).sorted(by: { $0.key < $1.key }) {
        let row = byRow[r] ?? XMLElement(name: "row")
        if byRow[r] == nil {
          row.set("r", String(r + 1))
          let next =
            r > last ? nil : body.elems("row").first { (Int($0.attr("r") ?? "") ?? 0) > r + 1 }
          body.insert(row, before: next)
          last = max(last, r)
        }
        row.removeAttribute(forName: "spans")
        var cells = [Int: XMLElement]()
        for n in row.elems("c") { if let c = Cell(n.attr("r") ?? "") { cells[c.col] = n } }
        let oldColumns = cells.keys.sorted()
        for c in columns.sorted(by: { $0.col < $1.col }) {
          let node = cells[c.col] ?? XMLElement(name: "c")
          if cells[c.col] == nil {
            node.set("r", c.name)
            let next = oldColumns.first { $0 > c.col }.flatMap { cells[$0] }
            row.insert(node, before: next ?? row.one("extLst"))
          }
          if sheet.styled.contains(c), let style = sheet.styles[c], let st = styleDoc?.rootElement()
          {
            if ids[style] == nil { ids[style] = try st.addStyle(style) }
            node.set("s", String(ids[style]!))
            if xlsx && !content.contains(c) { continue }
          }
          for name in ["v", "is", "f"] { node.one(name)?.detach() }
          node.removeAttribute(forName: "t")
          let value = sheet[c]
          guard value.utf16.count <= 32767 else { throw Problem("单元格内容超过 XLSX 限制。") }
          if value.isEmpty { continue }
          let fromCSV = !xlsx && url != nil
          if !fromCSV && sheet.isFormula(c) {
            guard let result = try? sheet.evaluate(c, []) else {
              throw Problem("\(c.name) 公式不支持或计算出错。")
            }
            node.addChild(XMLElement(name: "f", stringValue: String(value.dropFirst())))
            node.addChild(XMLElement(name: "v", stringValue: format(result)))
          } else if !fromCSV && !sheet.texts.contains(c) && numeric(value) {
            node.addChild(XMLElement(name: "v", stringValue: value))
          } else {
            node.set("t", "inlineStr")
            let inline = XMLElement(name: "is")
            let t = XMLElement(name: "t", stringValue: value)
            t.set("xml:space", "preserve")
            inline.addChild(t)
            node.addChild(inline)
          }
        }
      }
      files[path] = doc.xmlData(options: [.nodePreserveWhitespace, .nodeCompactEmptyElement])
    }
    if let styleDoc { files["xl/styles.xml"] = styleDoc.xmlData(options: .nodeCompactEmptyElement) }
    let out = try Archive(accessMode: .create)
    for (path, bytes) in files.sorted(by: { $0.key < $1.key }) {
      try out.addEntry(
        with: path, type: .file, uncompressedSize: Int64(bytes.count), compressionMethod: .deflate
      ) { pos, size in
        bytes.subdata(in: Int(pos)..<min(bytes.count, Int(pos) + size))
      }
    }
    guard let data = out.data else { throw bad }
    return data
  }
}

extension Sheet {
  fileprivate func adjustXML(_ root: XMLElement, _ body: XMLElement) throws {
    if !axes.isEmpty {
      guard
        ["hyperlinks", "autoFilter", "rowBreaks", "colBreaks", "legacyDrawing", "sortState"]
          .allSatisfy({ root.one($0) == nil })
      else { throw Problem("工作表含链接、分页或已有筛选，无法安全重排。") }
      for a in axes {
        let rows = body.elems("row")
        var moved = [(Int, XMLElement)]()
        for row in rows {
          guard let n = Int(row.attr("r") ?? ""), n > 0 else { throw bad }
          row.detach()
          guard let r = a.row ? a.map(n - 1) : n - 1 else { continue }
          row.set("r", String(r + 1))
          row.removeAttribute(forName: "spans")
          for node in row.elems("c") {
            guard let old = Cell(node.attr("r") ?? "") else { throw bad }
            if let c = a.move(old) { node.set("r", c.name) } else { node.detach() }
          }
          moved.append((r, row))
        }
        for (_, row) in moved.sorted(by: { $0.0 < $1.0 }) { body.addChild(row) }
      }
    }
    if sized || !axes.isEmpty {
      let old = root.one("cols")
      if old?.elems("col").contains(where: {
        $0.attr("style") != nil || $0.attr("hidden") == "1" || $0.attr("outlineLevel") != nil
          || (Int($0.attr("max") ?? "") ?? 0) > 2048
      }) == true {
        throw Problem("分组、隐藏或特殊列无法安全重写。")
      }
      old?.detach()
      if !widths.isEmpty {
        let cols = XMLElement(name: "cols")
        for i in widths.keys.sorted() {
          let col = XMLElement(name: "col")
          col.set("min", String(i + 1))
          col.set("max", String(i + 1))
          col.set("width", String(Double(widths[i]!) / 7))
          col.set("customWidth", "1")
          cols.addChild(col)
        }
        root.insert(cols, before: body)
      }
      var remaining = heights
      for row in body.elems("row") {
        if let n = Int(row.attr("r") ?? ""), let h = remaining.removeValue(forKey: n - 1) {
          row.set("ht", String(Double(h) * 0.75))
          row.set("customHeight", "1")
        }
      }
      for n in remaining.keys.sorted() {
        let row = XMLElement(name: "row")
        row.set("r", String(n + 1))
        row.set("ht", String(Double(remaining[n]!) * 0.75))
        row.set("customHeight", "1")
        body.insert(row, before: body.elems("row").first { (Int($0.attr("r") ?? "") ?? 0) > n + 1 })
      }
    }
  }
}
extension XMLElement {
  fileprivate func addStyle(_ style: CellStyle) throws -> Int {
    guard let xfs = one("cellXfs"), let fonts = one("fonts"), let fills = one("fills"),
      xfs.elems("xf").indices.contains(style.source)
    else { throw bad }
    let xf = xfs.elems("xf")[style.source].copy() as! XMLElement
    func append(_ element: XMLElement, to parent: XMLElement) -> String {
      let n = parent.elems(element.name!).count
      parent.addChild(element)
      parent.set("count", String(n + 1))
      return String(n)
    }
    let fo = Int(xf.attr("fontId") ?? "") ?? 0
    guard fonts.elems("font").indices.contains(fo) else { throw bad }
    let font = fonts.elems("font")[fo].copy() as! XMLElement
    for (key, on) in [("b", style.bold), ("i", style.italic), ("u", style.underline)] {
      font.one(key)?.detach()
      if on { font.addChild(XMLElement(name: key)) }
    }
    if let ink = style.ink {
      font.one("color")?.detach()
      let color = XMLElement(name: "color")
      color.set("rgb", ink)
      font.addChild(color)
    }
    xf.set("fontId", append(font, to: fonts))
    xf.set("applyFont", "1")
    if let fill = style.fill {
      let f = XMLElement(name: "fill")
      let pattern = XMLElement(name: "patternFill")
      let color = XMLElement(name: "fgColor")
      color.set("rgb", fill)
      pattern.set("patternType", "solid")
      pattern.addChild(color)
      f.addChild(pattern)
      xf.set("fillId", append(f, to: fills))
      xf.set("applyFill", "1")
    } else if style.clearFill {
      xf.set("fillId", "0")
      xf.set("applyFill", "1")
    }
    if style.borderChanged, let borders = one("borders") {
      let border = XMLElement(name: "border")
      for side in ["left", "right", "top", "bottom", "diagonal"] {
        let edge = XMLElement(name: side)
        if style.edges.contains(side) {
          edge.set("style", "thin")
          let color = XMLElement(name: "color")
          color.set("auto", "1")
          edge.addChild(color)
        }
        border.addChild(edge)
      }
      xf.set("borderId", append(border, to: borders))
      xf.set("applyBorder", "1")
    }
    if style.align != nil || style.wrap || xf.one("alignment") != nil {
      let a = xf.one("alignment") ?? XMLElement(name: "alignment")
      if let align = style.align { a.set("horizontal", align) }
      a.set("wrapText", style.wrap ? "1" : "0")
      if a.parent == nil { xf.insert(a, before: xf.one("protection")) }
      xf.set("applyAlignment", "1")
    }
    if style.numberChanged {
      xf.set("numFmtId", style.percent ? "10" : style.decimals ? "2" : "0")
      xf.set("applyNumberFormat", "1")
    }
    return Int(append(xf, to: xfs))!
  }
}

extension Sheet {
  fileprivate func writeLayout(_ root: XMLElement, _ body: XMLElement) {
    if paneChanged {
      let views = root.one("sheetViews") ?? XMLElement(name: "sheetViews")
      if views.parent == nil {
        root.insert(views, before: root.one("sheetFormatPr") ?? root.one("cols") ?? body)
      }
      let view = views.one("sheetView") ?? XMLElement(name: "sheetView")
      if view.parent == nil {
        view.set("workbookViewId", "0")
        views.addChild(view)
      }
      view.one("pane")?.detach()
      for selection in view.elems("selection") { selection.detach() }
      if frozenRow || frozenCol {
        let pane = XMLElement(name: "pane")
        if frozenRow { pane.set("ySplit", "1") }
        if frozenCol { pane.set("xSplit", "1") }
        pane.set("topLeftCell", Cell(frozenRow ? 1 : 0, frozenCol ? 1 : 0).name)
        pane.set("activePane", frozenRow ? (frozenCol ? "bottomRight" : "bottomLeft") : "topRight")
        pane.set("state", "frozen")
        view.insertChild(pane, at: 0)
      }
    }
    if mergeChanged {
      root.one("mergeCells")?.detach()
      if !merges.isEmpty {
        let list = XMLElement(name: "mergeCells")
        list.set("count", String(merges.count))
        for a in merges.keys.sorted(by: { $0.name < $1.name }) {
          let m = XMLElement(name: "mergeCell")
          m.set("ref", a.name + ":" + merges[a]!.name)
          list.addChild(m)
        }
        let prior = [
          "sheetCalcPr", "sheetProtection", "protectedRanges", "scenarios", "autoFilter",
          "sortState", "dataConsolidate", "customSheetViews",
        ]
        let after = prior.compactMap { root.one($0)?.index }.max() ?? body.index
        root.insertChild(list, at: after + 1)
      }
    }
  }
}

extension Book {
  fileprivate func sheetPaths(_ files: inout [String: Data]) throws -> [String] {
    guard structure else { return sheets.map { xlsx ? $0.path : "xl/worksheets/sheet1.xml" } }
    guard !files.keys.contains(where: { $0.hasPrefix("xl/worksheets/_rels/") }) else {
      throw Problem("工作表包含外部对象，不能安全重组。")
    }
    let wb = try xml(files["xl/workbook.xml"])
    let links = try xml(files["xl/_rels/workbook.xml.rels"])
    let types = try xml(files["[Content_Types].xml"])
    guard let list = wb.rootElement()?.one("sheets"), let rels = links.rootElement(),
      let ct = types.rootElement(), let active = sheets.firstIndex(where: { !$0.hidden })
    else { throw bad }
    for old in list.elems("sheet") { old.detach() }
    for link in rels.elems("Relationship") where link.attr("Type") == rel + "/worksheet" {
      if let target = link.attr("Target") {
        let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
        files[path] = nil
        for t in ct.elems("Override") where t.attr("PartName") == "/" + path { t.detach() }
      }
      link.detach()
    }
    let view = wb.rootElement()?.one("bookViews")?.one("workbookView")
    view?.set("activeTab", String(active))
    view?.set("firstSheet", String(active))
    var paths = [String]()
    for (i, s) in sheets.enumerated() {
      let target = "worksheets/sheet\(i+1).xml"
      let path = "xl/" + target
      let rid = "rIdSheetLite\(i+1)"
      guard !rels.elems("Relationship").contains(where: { $0.attr("Id") == rid }) else { throw bad }
      paths.append(path)
      if !s.path.isEmpty {
        guard let data = parts[s.path] else { throw bad }
        files[path] = data
      }
      let entry = XMLElement(name: "sheet")
      entry.set("name", s.title)
      entry.set("sheetId", String(i + 1))
      entry.set("state", s.hidden ? "hidden" : "visible")
      entry.addNamespace(XMLNode.namespace(withName: "r", stringValue: rel) as! XMLNode)
      entry.set("r:id", rid)
      list.addChild(entry)
      let link = XMLElement(name: "Relationship")
      link.set("Type", rel + "/worksheet")
      link.set("Target", target)
      link.set("Id", rid)
      rels.addChild(link)
      let type = XMLElement(name: "Override")
      type.set("PartName", "/" + path)
      type.set(
        "ContentType", "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml")
      ct.addChild(type)
    }
    files["xl/workbook.xml"] = wb.xmlData()
    files["xl/_rels/workbook.xml.rels"] = links.xmlData()
    files["[Content_Types].xml"] = types.xmlData()
    return paths
  }
}
