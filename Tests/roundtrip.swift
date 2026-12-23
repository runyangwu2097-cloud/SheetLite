import Foundation

func verifyFiles(_ folder: URL) throws {
  func file(_ s: String) -> URL { folder.appendingPathComponent(s) }
  let b = try Book(url: file("sample.xlsx"))
  guard b.warning == nil else { throw Problem(b.warning!) }
  let s = b.sheets[0]
  s[Cell(1, 4)] = "10"
  s[Cell(1, 7)] = " 测试 & <验证> "
  _ = try b.save(file("edited.xlsx"))
  let n = Book()
  n.sheets[0][Cell(0, 0)] = "0007"
  _ = try n.save(file("new.xlsx"))
  let csv = try Book(url: file("sample.csv"))
  guard csv.sheets[0][Cell(1, 2)] == "第一行\r\n第二行" else { throw Problem("CSV") }
  csv.sheets[0][Cell(2, 1)] = "新值"
  let reread = try csv.save(file("edited.csv"))
  guard reread.sheets[0][Cell(2, 1)] == "新值", reread.csv.bom.count == 3 else {
    throw Problem("CSV")
  }
  let protected = try Book(url: file("readonly.xlsx"))
  guard protected.warning != nil else { throw Problem("read-only") }
  try Data("external".utf8).write(to: file("edited.csv"))
  do {
    _ = try reread.save(file("edited.csv"))
    throw Problem("overwrite")
  } catch let error as Problem where error.localizedDescription.contains("更改") {}
  let sparse = Book()
  sparse.sheets[0][Cell(5, 2)] = "001,ab"
  let saved = try sparse.save(file("sparse.csv"))
  guard saved.sheets[0][Cell(5, 2)] == "001,ab" else { throw Problem("sparse") }
  let tsv = try Book(data: Data("a\tb\nc\td".utf8), ext: "tsv")
  tsv.sheets[0][Cell(0, 0)] = "new"
  _ = try tsv.save(file("saved.tsv"))
  let semi = try Book(data: Data("id;value\n001;12,50".utf8), ext: "csv")
  guard semi.sheets[0][Cell(1, 1)] == "12,50" else { throw Problem("delimiter") }
  let cyc = Book()
  cyc.sheets[0][Cell(0, 0)] = "=B1"
  cyc.sheets[0][Cell(0, 1)] = "=A1"
  guard (try? cyc.save(file("cyclic.xlsx"))) == nil else { throw Problem("cycle") }
  print("Round trip OK")
}
