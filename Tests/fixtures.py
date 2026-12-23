import openpyxl as ox
from openpyxl.styles import Font,PatternFill
from pathlib import Path
import sys
p=Path(sys.argv[1]);p.mkdir(exist_ok=True,parents=True)
if len(sys.argv)>2:
 w=ox.load_workbook(p/'edited.xlsx')
 assert w.sheetnames==['采购明细','使用说明']
 s=w.active
 assert s['A2'].value=='00123' and s['E2'].value==10 and s['F2'].value=='=D2*E2'
 assert s['A1'].fill.fgColor.rgb.endswith('147D64') and s['D2'].number_format=='0.00'
 assert s['H2'].value==' 测试 & <验证> ' and w.worksheets[1]['A1'].value=='SheetLite 示例'
 assert ox.load_workbook(p/'edited.xlsx',data_only=True).active['F2'].value==125
 assert ox.load_workbook(p/'new.xlsx').active['A1'].value=='0007'
 print('openpyxl verified values, formula, cached result, style and sheets')
 sys.exit()
w=ox.Workbook();s=w.active;s.title='采购明细'
s.append(['物料编号','品名','分类','单价 (元)','数量','小计 (元)','到货状态','备注'])
for i,(name,cat,price,qty,status,note) in enumerate([
 ('陶瓷马克杯','生活用品',12.5,8,'已到货','象牙白'),
 ('铝合金支架','办公设备',168,4,'运输中','可折叠'),
 ('便携扩展坞','数码配件',249,6,'已到货','USB-C'),
 ('无线键盘','办公设备',329,3,'待确认','静音款'),
 ('理线夹','数码配件',6.5,24,'已到货','灰色'),
 ('记事本','办公文具',18,12,'运输中','A5 方格'),
 ('桌面收纳盒','生活用品',45,6,'已到货','浅灰'),
 ('护眼台灯','办公设备',219,3,'待确认','可调光'),
 ('中性笔','办公文具',3.5,60,'已到货','黑色 0.5 mm'),
 ('文件夹','办公文具',8,18,'运输中','A4'),
 ('移动硬盘','数码配件',569,2,'已到货','1 TB'),
 ('桌垫','生活用品',59,4,'待确认','深蓝色')],2):
 s.append([f'{121+i:05d}',name,cat,price,qty,f'=D{i}*E{i}',status,note])
 s[f'D{i}'].number_format=s[f'F{i}'].number_format='0.00'
s['B14']='合计';s['F14']='=SUM(F2:F13)';s['F14'].number_format='0.00'
for c in s[1]:
 c.fill=PatternFill('solid',fgColor='147D64');c.font=Font(bold=True,color='FFFFFF')
for c in s[14]:c.fill=PatternFill('solid',fgColor='DBF2EA');c.font=Font(bold=True,color='165343')
w.create_sheet('使用说明')['A1']='SheetLite 示例'
w.worksheets[1]['A2']='请在采购明细表修改数量，小计与合计会自动更新。'
w.save(p/'sample.xlsx')
s.merge_cells('A16:B16');s.protection.sheet=True;w.save(p/'readonly.xlsx')
(p/'sample.csv').write_bytes('编号,品名,备注\r\n00123,"键盘,鼠标","第一行\r\n第二行"\r\n00007,测试,"a""b"\r\n'.encode('utf-8-sig'))

# Long enough to exercise both scroll axes without touching user workbooks.
demo = ox.Workbook()
d = demo.active
d.title = "交付跟踪"
d.append(["订单编号", "商品名称", "品类", "单价", "件数", "金额", "进度", "配送说明", "目的地", "批次", "仓库", "复核"])
for i in range(48):
    row = i + 2
    src = i % 12 + 2
    d.append([f"SL-{1001+i}", s[f"B{src}"].value, s[f"C{src}"].value, s[f"D{src}"].value,
              s[f"E{src}"].value, f"=D{row}*E{row}", ["待发货","已签收","运输中"][i%3],
              "送达前请提前联系，易碎品请单独包装。" if i%4==0 else "工作日配送",
              ["上海","杭州","苏州","南京"][i%4], f"Q{1+i//12}", "华东", "已核对"])
    for col in "DF":
        d[f"{col}{row}"].number_format="0.00"
for c in d[1]:
    c.fill=PatternFill("solid",fgColor="147D64")
    c.font=Font(bold=True,color="FFFFFF")
for col, width in zip("ABCDEFGHIJKL",[17,20,17,12,11,14,15,31,14,12,13,14]):
    d.column_dimensions[col].width=width
d.row_dimensions[1].height=27
d["B51"]="交付备注"
demo.create_sheet("使用说明")["A1"]="在布局菜单切换冻结、合并、换行和边框。"
demo.save(p/"layout-base.xlsx")
