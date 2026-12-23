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
      let fonts = st.one("fonts")?.elems("font") ?? []
      for xf in st.one("cellXfs")?.elems("xf") ?? [] {
        let fi = Int(xf.attr("fillId") ?? "") ?? -1
        let fo = Int(xf.attr("fontId") ?? "") ?? -1
        var style = CellStyle()
        if fills.indices.contains(fi) {
          style.fill = fills[fi].one("patternFill")?.one("fgColor")?.attr("rgb")
        }
        if fonts.indices.contains(fo) {
          style.ink = fonts[fo].one("color")?.attr("rgb")
          style.bold = fonts[fo].one("b") != nil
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
      if let state = entry.attr("state"), state != "visible" {
        warning = "包含隐藏工作表，仅供预览。"
        continue
      }
      let sheet = Sheet(entry.attr("name") ?? "Sheet")
      sheet.path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
      let root = try xml(parts[sheet.path]).rootElement()!
      guard let body = root.one("sheetData") else { throw bad }
      if [
        "sheetProtection", "mergeCells", "dataValidations", "drawing", "tableParts",
        "conditionalFormatting",
      ].contains(where: { root.one($0) != nil }) {
        warning = "工作表包含保护、合并或高级格式，仅供预览。"
      }
      for row in body.elems("row") {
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
      sheets.append(sheet)
      if sheet.formulas.contains(where: { (try? sheet.evaluate($0, [])) == nil }) {
        warning = "存在暂不支持的公式，仅供预览。"
      }
    }
    guard !sheets.isEmpty else { throw bad }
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
    for sheet in sheets where !xlsx || !sheet.changes.isEmpty {
      let path = xlsx ? sheet.path : "xl/worksheets/sheet1.xml"
      let doc = try xml(
        files[path] ?? Data("<worksheet xmlns=\"\(ns)\"><sheetData/></worksheet>".utf8))
      let root = doc.rootElement()!
      let body = root.one("sheetData")!
      root.one("dimension")?.detach()
      var dirty = Set(sheet.changes.keys).union(sheet.formulas)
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
