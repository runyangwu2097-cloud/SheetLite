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
