import Foundation

struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}
struct Cell: Hashable, Codable {
  var row: Int, col: Int
  init(_ row: Int, _ col: Int) {
    self.row = row
    self.col = col
  }
  static func letter(_ index: Int) -> String {
    var n = index + 1
    var s = ""
    while n > 0 {
      n -= 1
      s = String(UnicodeScalar(65 + n % 26)!) + s
      n /= 26
    }
    return s
  }
  var name: String { Self.letter(col) + String(row + 1) }
  init?(_ text: String) {
    let a = text.uppercased().utf8
    var c = 0
    var r = 0
    for x in a {
      if x >= 65 && x <= 90 && r == 0 {
        c = c * 26 + Int(x - 64)
      } else if x >= 48 && x <= 57 && c > 0 {
        r = r * 10 + Int(x - 48)
      } else {
        return nil
      }
      if c > 16384 || r > 1_048_576 { return nil }
    }
    if c == 0 || r == 0 { return nil }
    self.init(r - 1, c - 1)
  }
}
struct CellStyle: Hashable, Codable {
  var underline = false, wrap = false, edges = Set<String>(), borderChanged = false
  var source = 0, align: String?, percent = false, italic = false, clearFill = false,
    numberChanged = false
  var fill: String?, ink: String?, bold = false, decimals = false
}
final class Sheet: Codable {
  var hidden = false, tabColor: String?
  var frozenRow = false, frozenCol = false, paneChanged = false, mergeChanged = false
  var merges = [Cell: Cell](), owners = [Cell: Cell]()
  var hasLayout: Bool { sized || !styled.isEmpty || paneChanged || mergeChanged }
  func anchor(_ c: Cell) -> Cell { owners[c] ?? c }
  func register(_ first: Cell, _ last: Cell) throws {
    guard first.row >= 0, first.col >= 0, last.row >= first.row, last.col >= first.col,
      last.row < 200000, last.col < 2048, first != last,
      owners.count + (last.row - first.row + 1) * (last.col - first.col + 1) <= 200000
    else { throw Problem("请选择至少两个单元格，合并区域总计不能超过 20 万格。") }
    for r in first.row...last.row {
      for k in first.col...last.col {
        let c = Cell(r, k)
        guard owners[c] == nil else { throw Problem("区域重叠，请先拆分原合并区域。") }
        owners[c] = first
      }
    }
    merges[first] = last
  }

  var axes = [AxisEdit](), styled = Set<Cell>(), sized = false
  var widths = [Int: CGFloat](), heights = [Int: CGFloat](), filters = [Int: String]()
  var styles = [Cell: CellStyle]()
  var calculations = [Cell: Double]()

  var title: String, path = ""
  var rows: [[String]]
  var changes = [Cell: String]()
  var formulas = Set<Cell>(), texts = Set<Cell>()
  var cached = [Cell: String]()
  init(_ name: String = "Sheet1", _ values: [[String]] = []) {
    title = name
    rows = values
  }
  func base(_ c: Cell) -> String {
    guard rows.indices.contains(c.row), rows[c.row].indices.contains(c.col) else { return "" }
    return rows[c.row][c.col]
  }
  subscript(_ c: Cell) -> String {
    get { changes[c] ?? base(c) }
    set {
      calculations.removeAll()
      changes[c] = newValue == base(c) ? nil : newValue
    }
  }
  var height: Int { max(rows.count, (changes.keys.map(\.row).max() ?? -1) + 1) }
  lazy var initialWidth = rows.map(\.count).max() ?? 0
  var width: Int { max(initialWidth, (changes.keys.map(\.col).max() ?? -1) + 1) }
  func put(_ value: String, _ c: Cell) throws {
    if c.row >= 200000 || c.col >= 2048 { throw Problem("此工作表超出预览版的行列范围。") }
    while rows.count <= c.row { rows.append([]) }
    while rows[c.row].count <= c.col { rows[c.row].append("") }
    rows[c.row][c.col] = value
  }
  func materialized() throws -> [[String]] {
    var result = rows
    let widths = Dictionary(grouping: changes.keys, by: \.row).mapValues {
      ($0.map(\.col).max() ?? 0) + 1
    }
    guard widths.values.reduce(0, +) <= 3_000_000 else { throw Problem("粘贴区域过大。") }
    for (r, n) in widths {
      while result.count <= r { result.append([""]) }
      while result[r].count < n { result[r].append("") }
    }
    for (c, s) in changes { result[c.row][c.col] = s }
    return result
  }
}
struct Delimited {
  var sep: Character = ",", line = "\n", bom = Data(), encoding = String.Encoding.utf8,
    final = false
  static func parse(_ text: String, _ sep: Character) throws -> [[String]] {
    var rows = [[String]]()
    var row = [String]()
    var field = ""
    var quoted = false
    var ended = false
    var started = false
    var total = 0
    func finish() throws {
      total += 1
      guard total <= 3_000_000, row.count < 2048, rows.count < 200000 else {
        throw Problem("数据超过预览版限制，原文件未修改。")
      }
      row.append(field)
      field = ""
      ended = false
      started = false
    }
    for x in text {
      if quoted {
        if x == "\"" {
          quoted = false
          ended = true
        } else {
          field.append(x)
        }
      } else if x == sep {
        try finish()
      } else if x == "\r" || x == "\n" || x == "\r\n" {
        try finish()
        rows.append(row)
        row = []
      } else if x == "\"" && (!started || ended) {
        if ended { field.append(x) }
        quoted = true
        started = true
        ended = false
      } else if ended {
        throw Problem("第 \(rows.count+1) 条记录引号后有异常字符，请检查分隔符。")
      } else {
        field.append(x)
        started = true
      }
    }
    if quoted { throw Problem("第 \(rows.count+1) 条记录的引号未闭合。") }
    if started || !row.isEmpty {
      try finish()
      rows.append(row)
    }
    return rows
  }
  mutating func decode(_ bytes: Data, tsv: Bool) throws -> [[String]] {
    for (prefix, enc) in [
      ([0xef, 0xbb, 0xbf], String.Encoding.utf8), ([0xff, 0xfe], .utf16LittleEndian),
      ([0xfe, 0xff], .utf16BigEndian),
    ] as [([UInt8], String.Encoding)] where bytes.starts(with: prefix) {
      bom = Data(prefix)
      encoding = enc
      break
    }
    guard let s = String(data: bytes.dropFirst(bom.count), encoding: encoding), !s.contains("\0")
    else { throw Problem("请使用 UTF-8 或带 BOM 的 UTF-16 文件。") }
    var inQuote = false
    var foundLine = false
    var separators = [Character: Int]()
    var records = 0
    for c in s {
      if c == "\"" { inQuote.toggle() }
      if inQuote { continue }
      if c.isNewline {
        if !foundLine {
          line = String(c)
          foundLine = true
        }
        records += 1
        if records >= 20 { break }
      } else if c == "," || c == ";" || c == "\t" {
        separators[c, default: 0] += 1
      }
    }
    final = s.hasSuffix(line)
    if tsv {
      sep = "\t"
    } else {
      for c: Character in [";", "\t"] where separators[c, default: 0] > separators[sep, default: 0]
      { sep = c }
    }
    return try Self.parse(s, sep)
  }
  static func join(_ row: [String], _ sep: Character) -> String {
    row.map { v in
      if (row.count == 1 && v.isEmpty) || v.contains(sep) || v.contains(";") || v.contains("\t")
        || v.contains(",") || v.contains("\"")
        || v.contains(where: { $0.isNewline })
      {
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
      }
      return v
    }.joined(separator: String(sep))
  }
  func encode(_ rows: [[String]]) throws -> Data {
    let s =
      rows.map { Self.join($0, sep) }.joined(separator: line) + (final && !rows.isEmpty ? line : "")
    guard let data = s.data(using: encoding) else { throw Problem("编码转换失败。") }
    return bom + data
  }
}
final class Book {
  var structure = false
  var sheets = [Sheet]()
  var csv = Delimited(), parts = [String: Data]()
  var url: URL?, original = Data(), warning: String?
  var xlsx: Bool { !parts.isEmpty }
  var dirty: Bool { structure || sheets.contains { !$0.changes.isEmpty || $0.modified } }
  init() { sheets = [Sheet()] }
  init(data: Data, ext: String) throws {
    guard data.count <= 32 * 1024 * 1024 else { throw Problem("当前预览版仅打开 32 MiB 以内的文件。") }
    original = data
    if ext == "xlsx" {
      try readWorkbook(data)
    } else if ["csv", "tsv"].contains(ext) {
      sheets = [Sheet("Sheet1", try csv.decode(data, tsv: ext == "tsv"))]
    } else {
      throw Problem("仅支持 CSV、TSV 和 XLSX 文件。")
    }
  }
  convenience init(url: URL) throws {
    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 32 * 1024 * 1024 else {
      throw Problem("文件超过 32 MiB。")
    }
    try self.init(data: Data(contentsOf: url), ext: url.pathExtension.lowercased())
    self.url = url
  }
  func save(_ to: URL) throws -> Book {
    let ext = to.pathExtension.lowercased()
    guard warning == nil else { throw Problem(warning!) }
    guard ["xlsx", "csv", "tsv"].contains(ext) else { throw Problem("请使用 .csv、.tsv 或 .xlsx 扩展名。") }
    let same = ext == url?.pathExtension.lowercased()
    if (xlsx || structure) && ext != "xlsx" { throw Problem("请保留 XLSX 格式，避免丢失工作表和格式。") }
    var data: Data
    if same && !dirty {
      data = original
    } else if ext == "xlsx" {
      data = try workbookData()
    } else {
      var format = same ? csv : Delimited()
      if ext == "tsv" { format.sep = "\t" }
      data = try format.encode(sheets[0].materialized())
    }
    let check = try Book(data: data, ext: ext)
    guard check.sheets.count == sheets.count, check.warning == nil else {
      throw Problem("保存校验未通过。")
    }
    for (sheet, fresh) in zip(sheets, check.sheets) {
      if ext != "xlsx" {
        guard try sheet.materialized() == fresh.rows else { throw Problem("保存后字段不一致，请检查分隔符。") }
      } else {
        guard
          !structure
            || (sheet.title == fresh.title && sheet.hidden == fresh.hidden
              && sheet.tabColor == fresh.tabColor),
          sheet.merges == fresh.merges, sheet.frozenRow == fresh.frozenRow,
          sheet.frozenCol == fresh.frozenCol
        else { throw Problem("工作表布局校验失败。") }
        for c in sheet.styled {
          guard sheet.styles[c]?.wrap == fresh.styles[c]?.wrap,
            sheet.styles[c]?.edges == fresh.styles[c]?.edges
          else { throw Problem("单元格 " + c.name + " 的样式校验失败。") }
        }
        for (r, row) in sheet.rows.enumerated() {
          for i in row.indices {
            let c = Cell(r, i)
            guard sheet[c] == fresh[c] else { throw Problem("单元格 \(c.name) 校验失败。") }
          }
        }
        for (c, v) in sheet.changes where fresh[c] != v { throw Problem("单元格 \(c.name) 校验失败。") }
      }
    }
    if let url, to.standardizedFileURL == url.standardizedFileURL {
      guard try Data(contentsOf: url) == original else { throw Problem("原文件已被其他应用更改，请另存为新文件。") }
    }
    try data.write(to: to, options: .atomic)
    check.url = to
    return check
  }
}
