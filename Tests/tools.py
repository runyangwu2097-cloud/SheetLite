"""Verify AppKit test outputs independently of the Swift workbook reader."""
from pathlib import Path
import csv
import openpyxl

folder = Path(".build/test")
with (folder / "sorted.csv").open(encoding="utf-8-sig", newline="") as f:
    rows = list(csv.reader(f))
assert [r[0] for r in rows] == ["编号", "00007", "00123"]
sheet = openpyxl.load_workbook(folder / "tools.xlsx").active
assert sheet.max_row == 14 and sheet.max_column == 8
assert sheet["B2"].value == "中性笔" and sheet["E2"].value == 60
assert sheet["F2"].value == "=D2*E2" and sheet["F14"].value == "=SUM(F2:F13)"
assert sheet.row_dimensions[2].height == 36
assert abs(sheet.column_dimensions["B"].width * 7 - 174) < 0.01
for row in sheet["B2:C3"]:
    for cell in row:
        assert cell.font.bold and cell.font.italic
        assert cell.alignment.horizontal == "center"
        assert cell.fill.fgColor.rgb == "FFFFE7A3"
assert sheet["E2"].number_format == "0.00"
cached = openpyxl.load_workbook(folder / "tools.xlsx", data_only=True).active
assert cached["F2"].value == 210 and cached["F14"].value == 6280
assert openpyxl.load_workbook(folder / "percent.xlsx").active["A1"].number_format == "0.00%"
print("CSV order, XLSX dimensions, styles, formulas and cached totals verified")
layout = openpyxl.load_workbook(folder / "layout.xlsx").active
assert layout.freeze_panes == "B2"
assert "B51:H51" in layout.merged_cells and layout["B51"].value == "交付备注"
assert layout["H2"].alignment.wrap_text and layout["B51"].alignment.horizontal == "center"
assert layout["E3"].border.top.style == "thin" and layout["G3"].border.top.style is None
assert layout["G3"].border.left.style == "thin"
assert sum(c.value == "待出库" for c in layout["G"]) == 16
assert layout["F2"].value == "=D2*E2"
split = openpyxl.load_workbook(folder / "split.xlsx").active
assert not split.merged_cells.ranges and not split.freeze_panes
assert not split["H2"].alignment.wrap_text and split["E3"].border.top.style is None
print("openpyxl verified panes, merged ranges, wrap, borders, replacements and removal")
daily = openpyxl.load_workbook(folder / "daily.xlsx")
assert daily.sheetnames == ["发货计划","采购明细","使用说明","采购备份"]
assert daily.worksheets[3].sheet_state == "hidden"
assert daily.worksheets[3].sheet_properties.tabColor.rgb == "FF2675D8"
assert daily.active["F12"].value == "=D12*E12" and daily.active["A1"].font.underline
assert openpyxl.load_workbook(folder / "unhidden.xlsx").worksheets[3].sheet_state == "visible"
assert openpyxl.load_workbook(folder / "blank-multi.xlsx").worksheets[1]["A1"].value == "未命名"
print("multi-sheet structure, tab colors, visibility and series verified")
