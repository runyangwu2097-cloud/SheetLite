import AppKit
import UniformTypeIdentifiers

extension Editor {
  func error(_ err: Error) {
    let a = NSAlert()
    a.messageText = err.localizedDescription
    a.addButton(withTitle: "知道了")
    a.runModal()
  }
  func confirm() -> Bool {
    finish()
    guard book.dirty else { return true }
    let alert = NSAlert()
    alert.messageText = "要保存对“\(window.title)”的修改吗？"
    alert.informativeText = "关闭后，未保存的更改将丢失。"
    alert.addButton(withTitle: "保存")
    alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    alert.addButton(withTitle: "不保存")
    switch alert.runModal() {
    case .alertFirstButtonReturn: return saveToDisk(false)
    case .alertThirdButtonReturn:
      recovery.clear()
      return true
    default: return false
    }
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard confirm() else { return false }
    setBook(Book())
    return true
  }
  func show() {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    window.makeFirstResponder(grid)
  }
  @objc func newFile() {
    if confirm() {
      setBook(Book())
      show()
    }
  }
  @objc func openFile() {
    finish()
    let dialog = NSOpenPanel()
    dialog.canChooseDirectories = false
    dialog.allowedContentTypes = ["xlsx", "csv", "tsv"].compactMap { UTType(filenameExtension: $0) }
    if dialog.runModal() == .OK, let url = dialog.url { load(url) }
  }
  func load(_ url: URL) {
    guard confirm() else { return }
    do {
      let next = try Book(url: url)
      setBook(next)
      show()
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
    } catch { self.error(error) }
  }
  @objc func save() { _ = saveToDisk(false) }
  @objc func saveAs() { _ = saveToDisk(true) }
  func saveToDisk(_ asNew: Bool) -> Bool {
    finish()
    if let msg = book.warning {
      error(Problem(msg))
      return false
    }
    var dest = book.url
    if asNew || dest == nil {
      let dialog = NSSavePanel()
      dialog.title = "存储表格"
      let formats = book.xlsx || book.structure ? ["xlsx"] : ["xlsx", "csv", "tsv"]
      let picker = NSPopUpButton()
      picker.addItems(withTitles: formats.map { $0.uppercased() })
      picker.selectItem(at: formats.firstIndex(of: dest?.pathExtension.lowercased() ?? "xlsx") ?? 0)
      picker.frame = NSMakeRect(122, 8, 145, 30)
      let view = NSView(frame: NSMakeRect(0, 0, 320, 48))
      let label = NSTextField(labelWithString: "文件格式")
      label.frame = NSMakeRect(44, 11, 75, 23)
      view.addSubview(label)
      view.addSubview(picker)
      dialog.accessoryView = view
      let helper = FormatPicker(dialog: dialog)
      picker.target = helper
      picker.action = #selector(FormatPicker.update(_:))
      dialog.nameFieldStringValue = dest?.lastPathComponent ?? "未命名表格.xlsx"
      helper.update(picker)
      let result = withExtendedLifetime(helper) { dialog.runModal() }
      guard result == .OK else { return false }
      dest = dialog.url
    }
    guard let url = dest else { return false }
    if url.pathExtension.lowercased() != "xlsx" && sheet.hasLayout {
      let alert = NSAlert()
      alert.messageText = "文本格式无法保存合并、冻结、尺寸和格式"
      alert.addButton(withTitle: "取消")
      alert.addButton(withTitle: "仅保存数据")
      guard alert.runModal() == .alertSecondButtonReturn else { return false }
    }
    do {
      let loaded = try book.save(url)
      recovery.clear()
      setBook(loaded, at: index, cell: grid.point)
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
      return true
    } catch {
      self.error(error)
      return false
    }
  }
}
final class FormatPicker: NSObject {
  let dialog: NSSavePanel
  init(dialog: NSSavePanel) { self.dialog = dialog }
  @objc func update(_ picker: NSPopUpButton) {
    let ext = picker.titleOfSelectedItem!.lowercased()
    let base = (dialog.nameFieldStringValue as NSString).deletingPathExtension
    dialog.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
    dialog.nameFieldStringValue = base + "." + ext
  }
}
final class App: NSObject, NSApplicationDelegate {
  lazy var editor = Editor()
  var pending: URL?
  var ready = false
  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first else { return }
    if ready { editor.load(url) } else { pending = url }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { editor.show() }
    return true
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    editor.confirm() ? .terminateNow : .terminateCancel
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    ready = true
    let bar = NSMenu()
    NSApp.mainMenu = bar
    func menu(_ name: String) -> NSMenu {
      let m = NSMenu(title: name)
      bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
      return m
    }
    func command(
      _ m: NSMenu, _ name: String, _ sel: Selector, _ key: String, _ target: AnyObject? = nil
    ) {
      m.addItem(withTitle: name, action: sel, keyEquivalent: key).target = target
    }
    let appMenu = menu("SheetLite")
    command(
      appMenu, "关于 SheetLite", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", NSApp)
    command(appMenu, "隐藏 SheetLite", #selector(NSApplication.hide(_:)), "h", NSApp)
    command(appMenu, "退出 SheetLite", #selector(NSApplication.terminate(_:)), "q", NSApp)
    let file = menu("文件")
    command(file, "新建", #selector(Editor.newFile), "n", editor)
    command(file, "打开…", #selector(Editor.openFile), "o", editor)
    file.addItem(.separator())
    command(file, "保存", #selector(Editor.save), "s", editor)
    command(file, "另存为…", #selector(Editor.saveAs), "S", editor)
    editor.autoItem = file.addItem(
      withTitle: "自动写回当前文件（5 秒）", action: #selector(Editor.toggleAuto(_:)), keyEquivalent: "")
    editor.autoItem?.target = editor
    command(file, "关闭", #selector(NSWindow.performClose(_:)), "w")
    let edit = menu("编辑")
    command(edit, "撤销", #selector(Editor.undoAction), "z", editor)
    command(edit, "重做", #selector(Editor.redoAction), "Z", editor)
    edit.addItem(.separator())
    command(edit, "剪切", #selector(NSText.cut(_:)), "x")
    command(edit, "复制", #selector(NSText.copy(_:)), "c")
    command(edit, "粘贴", #selector(NSText.paste(_:)), "v")
    command(edit, "全选", #selector(NSResponder.selectAll(_:)), "a")
    edit.addItem(.separator())
    command(edit, "查找", #selector(Editor.find), "f", editor)
    command(edit, "查找下一个", #selector(Editor.findNext), "g", editor)
    command(edit, "查找和替换…", #selector(Editor.showReplace), "F", editor)
    let daily = menu("单元格")
    for (title, key) in [
      ("向下填充", "d"), ("向右填充", "r"), ("选择性粘贴…", "V"), ("格式刷", ""), ("设置单元格格式…", "1"), ("加粗", "b"),
      ("斜体", "i"), ("下划线", "u"), ("插入当前日期", ";"), ("清除内容", ""), ("清除格式", ""), ("全部清除", ""),
    ] {
      command(daily, title, #selector(Editor.dailyAction(_:)), key, editor)
    }
    let windows = menu("窗口")
    NSApp.windowsMenu = windows
    command(windows, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m")
    command(windows, "缩放", #selector(NSWindow.performZoom(_:)), "")
    #if !UITEST
      if editor.offerRecovery() { return }
    #endif
    if let pending { editor.load(pending) } else { editor.show() }
    #if UITEST
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { runUI(self.editor) }
    #endif
  }
}
let application = NSApplication.shared
let delegate = App()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
