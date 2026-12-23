import AppKit

struct Draft: Codable {
  let sheets: [Sheet], structure: Bool, original: Data, url: URL?, index: Int, cell: Cell
  init(_ e: Editor) {
    sheets = e.book.sheets.map { $0.copySheet() }
    structure = e.book.structure
    original = e.book.original
    url = e.book.url
    index = e.index
    cell = e.grid.point
  }
  func restore() throws -> Book {
    guard sheets.indices.contains(index), !sheets[index].hidden else { throw Problem("恢复数据异常") }
    let b: Book
    if let url {
      b = try Book(data: original, ext: url.pathExtension.lowercased())
      b.url = url
    } else {
      b = Book()
    }
    b.sheets = sheets
    b.structure = structure
    return b
  }
}
final class Recovery {
  let queue = DispatchQueue(label: "SheetLite.drafts", qos: .utility)
  var pending: DispatchWorkItem?, writeBack: DispatchWorkItem?
  var revision = 0, auto = false, writing = false, queued = false
  let file: URL
  init() {
    #if UITEST
      file = URL(fileURLWithPath: ".build/test/recovery/draft")
    #else
      file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SheetLite/Recovery/draft")
    #endif
  }
  func cancel() {
    queued = false
    pending?.cancel()
    pending = nil
    writeBack?.cancel()
    writeBack = nil
    revision += 1
  }
  func clear() {
    cancel()
    queue.sync { try? FileManager.default.removeItem(at: file) }
  }
  func store(_ draft: Draft) throws {
    let dir = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(draft).write(to: file, options: .atomic)
  }
  func read() throws -> Draft {
    try PropertyListDecoder().decode(Draft.self, from: Data(contentsOf: file))
  }
}
extension Editor {
  // The first edit starts the timer. Later edits join that snapshot without delaying it.
  func changed() {
    guard book.dirty else {
      recovery.clear()
      return
    }
    scheduleDraft()
    recovery.writeBack?.cancel()
    if recovery.auto {
      let write = DispatchWorkItem { [weak self] in self?.writeOriginal() }
      recovery.writeBack = write
      DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: write)
    }
  }
  func scheduleDraft() {
    guard recovery.pending == nil else { return }
    if recovery.writing {
      recovery.queued = true
      return
    }
    let rev = recovery.revision
    let job = DispatchWorkItem { [weak self] in
      guard let self, self.recovery.revision == rev else { return }
      let draft = Draft(self)
      let store = self.recovery
      store.pending = nil
      store.writing = true
      store.queue.async { [weak self] in
        let result = Result { try store.store(draft) }
        DispatchQueue.main.async { [weak self] in
          store.writing = false
          guard let self else { return }
          if store.queued {
            store.queued = false
            self.scheduleDraft()
          }
          guard store.revision == rev else { return }
          switch result {
          case .success:
            if self.sheet.filters.isEmpty && self.brush == nil {
              self.meta.stringValue = "已自动保存恢复副本"
            }
          case .failure(let err):
            self.meta.stringValue = "恢复副本写入失败"
            self.meta.toolTip = err.localizedDescription
          }
        }
      }
    }
    recovery.pending = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: job)
  }
  func writeOriginal() {
    guard recovery.auto, book.dirty, let url = book.url else { return }
    if editing != nil || NSApp.modalWindow != nil || grid.tracking != nil || grid.drag != nil
      || window.firstResponder !== grid
    {
      let retry = DispatchWorkItem { [weak self] in self?.writeOriginal() }
      recovery.writeBack = retry
      DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: retry)
      return
    }
    guard book.xlsx || (!book.structure && !sheet.hasLayout) else {
      recovery.auto = false
      autoItem?.state = .off
      meta.stringValue = "格式需要另存为 XLSX，已暂停自动写回"
      return
    }
    do {
      let next = try book.save(url)
      recovery.clear()
      setBook(next, at: index, cell: grid.point)
      recovery.auto = true
      autoItem?.state = .on
      meta.stringValue = "已自动保存到原文件"
    } catch {
      recovery.auto = false
      autoItem?.state = .off
      meta.stringValue = "写回暂停，请另存为新文件"
      meta.toolTip = error.localizedDescription
    }
  }
  @objc func toggleAuto(_ sender: NSMenuItem) {
    guard book.url != nil, book.warning == nil else {
      error(Problem("请先保存为可编辑文件。"))
      return
    }
    recovery.auto.toggle()
    sender.state = recovery.auto ? .on : .off
    if book.dirty { changed() }
  }
  func offerRecovery() -> Bool {
    guard FileManager.default.fileExists(atPath: recovery.file.path) else { return false }
    do {
      let draft = try recovery.read()
      let b = try draft.restore()
      let a = NSAlert()
      a.messageText = "恢复上次未保存的修改？"
      a.informativeText = (draft.url?.lastPathComponent ?? "未命名表格") + " · 恢复后不会自动覆盖原文件。"
      a.addButton(withTitle: "恢复")
      a.addButton(withTitle: "放弃副本")
      if a.runModal() == .alertFirstButtonReturn {
        setBook(b, at: draft.index, cell: draft.cell)
        show()
        return true
      }
      recovery.clear()
    } catch {
      let backup = recovery.file.deletingLastPathComponent().appendingPathComponent(
        UUID().uuidString)
      try? FileManager.default.moveItem(at: recovery.file, to: backup)
      self.error(error)
    }
    return false
  }
}
