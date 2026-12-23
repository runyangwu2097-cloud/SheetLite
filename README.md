# SheetLite

A lightweight spreadsheet editor for macOS 13+, built with Swift and AppKit. The first preview has a Simplified Chinese interface and works with local CSV, TSV and basic XLSX files.

![SheetLite editing a two-sheet workbook](docs/screenshots/editor.png)

## Try it

Open the [sample workbook](Examples/采购明细.xlsx) with ⌘O. Double-click E2, replace 8 with 10 and press Return. F2 should change from 100 to 125. Save with ⌘S and reopen to check the result. The [CSV sample](Examples/订单.csv) includes leading zeros, quoted commas and embedded line breaks.

Use the address box to jump to a cell, the formula bar to edit its contents and ⌘F to search. Drag to select a range. Copy, cut, paste, undo and redo use standard Mac shortcuts.

## Build and test

Use a Mac with Swift 5.9 or later and the Apple command line tools. Run from the repository root in a graphical login session.

```sh
scripts/build
ditto -x -k dist/SheetLite.zip dist/
open dist/SheetLite.app
python3 -m venv .build/venv
source .build/venv/bin/activate
python3 -m pip install openpyxl==3.1.5
scripts/test
scripts/ui-test
```

The build produces an ad hoc signed app and ZIP for local use. Python is only needed for testing. Run the tests in the order shown. The UI suite uses generated fixtures and writes snapshots to .build/test.

## Preview limits

- One document at a time. File I/O is synchronous. Limits include 32 MiB per input, 200,000 rows, 2,048 columns and a separate cell budget.
- CSV fields stay textual. Use UTF-8 or BOM-marked UTF-16. XLSX supports multiple sheets, basic formatting, arithmetic and single-range SUM, AVERAGE, COUNT, MIN and MAX on the same sheet.
- Complex workbooks may open read-only or be rejected. Date and number rendering is incomplete. Use copies of important workbooks until compatibility with your files is confirmed.

## 中文使用说明

在「文件」菜单打开 CSV 或 XLSX。双击单元格或选中后直接输入，回车提交，Esc 取消。按 ⌘Z 撤销，按 ⇧⌘Z 重做。底部标签可切换工作表。建议先用示例文件体验，含图表、复杂窗格或复杂公式的工作簿可能只读。

[设计方案](docs/proposal.md) · [自测记录](docs/test-report.md) · [深色界面](docs/screenshots/dark.png)

## License

[MIT](LICENSE). Includes [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) under its [MIT license](ZIPFoundation-LICENSE.txt).

## SheetLite 0.4.0

Drag the lower-right handle down or right for a series. Drag a selection edge to move or hold Option to copy. Use the plus button to add a sheet, double-click its tab to rename it, drag to reorder or right-click for more actions. Save multi-sheet documents as XLSX.

Committed changes are automatically saved to a local recovery draft. After an unexpected exit, choose whether to restore it. Automatic writing to the original file is opt-in for each document in the File menu. It pauses on external modifications. As with manual saves, writing back resets undo history.

![Daily editing](docs/screenshots/daily.png)

- **填充**　拖动选区右下角向下或向右延伸。数字、yyyy-MM-dd、yyyy/MM/dd 和中文星期可递增。双击填充柄沿相邻连续数据向下填充。⌘D、⌘R 从选区首行或首列复制。双击行列标题边界适配尺寸。
- **选区**　拖边缘移动，按住 Option 拖动复制。移动不会重写其他单元格中指向原位置的公式。⇧⌘V 对本工作簿内复制的区域提供值、公式和常量、格式选项，外部剪贴板按文本粘贴。格式刷和清除操作在「单元格」菜单。
- **快捷键**　⌘方向键跳至数据边界，按住 Shift 扩选。⌘1 打开格式菜单。⌘B、⌘I、⌘U 切换字形，⌘; 插入日期，F2 编辑，Option + Return 插入换行。
- **工作表**　底部 + 新建，双击标签改名，拖动排序，右键复制、隐藏、取消隐藏、设置颜色或删除。至少保留一张可见工作表。含附属关系的工作簿暂不支持重组。
- **自动保存**　首次提交编辑约 0.75 秒后异步写入本机恢复副本，位置为 ~/Library/Application Support/SheetLite/Recovery/draft。尚未提交或尚未落盘的修改可能丢失。正常保存、放弃或撤销至干净状态会清理副本。
- **写回原件**　每次打开后可在「文件」菜单单独启用。停止修改约 5 秒后尝试保存，编辑中或弹窗期间延后。写回会清空撤销历史。检测到外部修改时停止写回，请另存为新文件。

## SheetLite 0.3.0

Use the Layout menu (布局) to freeze the first row or column, merge and split cells, wrap text and set borders. Press ⇧⌘F to replace text in visible rows. Formula cells are skipped. Save to XLSX for persistent layout.

- 工具栏「布局」和右键子菜单支持冻结首行、首列、两者同时冻结及取消冻结。
- 选择连续区域，使用「合并单元格」或「合并居中」。仅左上角可以有值。选中合并区域后可拆分。插删和排序若会切开合并区域，请先拆分。
- 自动换行会适配未手动指定高度的单行单元格。可选全部边框、外侧边框、下边框或无边框。边框统一显示为细实线。
- 按 ⇧⌘F 打开替换栏，在右上角输入查找词，在下方输入替换文本。可按单元格或批量替换，不区分大小写，留空可删除匹配文本。范围为当前工作表可见行，跳过公式。⌘Z 可撤销整次替换。

## SheetLite 0.2.0

- **行列**　点击行号或列标，拖选连续行列，使用工具栏或右键菜单插入、删除。拖动表头边界调整尺寸。⌘Z 可撤销，保存后清空撤销记录。
- **排序**　选中一个单元格或整列，按该列的值整行升降序排列。默认跳过第一行和识别出的末尾汇总行。无表头时可选择含首行排序。选中部分连续多行时只重排这些行。
- **筛选**　按当前列包含的文字筛选，可叠加多列。筛选只改变视图，汇总公式仍包含隐藏行。保存会保留全部数据并重置筛选。请先清除筛选再排序、插删或粘贴。
- **格式**　选中区域设置粗体、斜体、水平对齐、数字格式、文字颜色和填充色。CSV、TSV 只保存数据，行列尺寸和样式请另存为 XLSX。

Sorting moves whole rows. The default skips the header and detected trailing summaries. Filters are temporary and do not remove data. Save as XLSX to preserve dimensions and cell formatting.

## 发布与自动清理

在 Apple Silicon Mac 上使用已登录的 GitHub CLI。更新 Info.plist 的版本号和构建号，运行测试，将发布提交推送到 main，确保工作区干净。准备好非空 Markdown 发布说明后执行下列命令，将路径换成实际文件。

```sh
python3 Tests/release_test.py
scripts/release --notes /path/to/release-notes.md
```

发布脚本生成临时签名的 arm64 ZIP 及 SHA-256 文件，创建正式 GitHub Release。它核对标签提交、发布状态、回下载的两个附件、SHA-256、应用标识、版本、架构和签名。通过后清理 dist/v版本号/ 及其 downloaded/ 中本次和较旧版本的可识别 ZIP 与匹配校验文件。dist/SheetLite.zip 仅在与发布包完全相同时删除。保留 .app、说明文件、新版本、链接及无法确认的文件。脚本不会安装、退出或重启应用。

已发布但校验失败时保留本地产物。在对应版本工作区重试下列命令，不会再次上传。

```sh
scripts/release --verify-only
```

单独执行 scripts/build 仍会保留本地 ZIP。网页或手动 gh 发布不会触发本机清理。
