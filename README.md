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

在「文件」菜单打开 CSV 或 XLSX。双击单元格或选中后直接输入，回车提交，Esc 取消。按 ⌘Z 撤销，按 ⇧⌘Z 重做。底部标签可切换工作表。建议先用示例文件体验，含图表、合并单元格或复杂公式的工作簿可能只读。

[设计方案](docs/proposal.md) · [自测记录](docs/test-report.md) · [深色界面](docs/screenshots/dark.png)

## License

[MIT](LICENSE). Includes [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) under its [MIT license](ZIPFoundation-LICENSE.txt).

## SheetLite 0.2.0

- **行列**　点击行号或列标，拖选连续行列，使用工具栏或右键菜单插入、删除。拖动表头边界调整尺寸。⌘Z 可撤销，保存后清空撤销记录。
- **排序**　选中一个单元格或整列，按该列的值整行升降序排列。默认跳过第一行和识别出的末尾汇总行。无表头时可选择含首行排序。选中部分连续多行时只重排这些行。
- **筛选**　按当前列包含的文字筛选，可叠加多列。筛选只改变视图，汇总公式仍包含隐藏行。保存会保留全部数据并重置筛选。请先清除筛选再排序、插删或粘贴。
- **格式**　选中区域设置粗体、斜体、水平对齐、数字格式、文字颜色和填充色。CSV、TSV 只保存数据，行列尺寸和样式请另存为 XLSX。

Sorting moves whole rows. The default skips the header and detected trailing summaries. Filters are temporary and do not remove data. Save as XLSX to preserve dimensions and cell formatting.
