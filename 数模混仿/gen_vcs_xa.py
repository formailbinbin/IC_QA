from pptx import Presentation
from pptx.util import Inches, Pt
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE, MSO_CONNECTOR
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.oxml.ns import qn
from lxml import etree

OUT = "数模混合仿真_工具与方法.pptx"
SW, SH = 13.333, 7.5
M = 0.6

NAVY = "0F1B2D"; INK = "1E293B"; TEAL = "0FA3B1"; AMBER = "F2A541"
LIGHT = "F4F7FA"; MUTED = "64748B"; WHITE = "FFFFFF"; CARD = "FFFFFF"; LINE = "CBD5E1"
CODEBG = "111827"; CODEFG = "E5E7EB"
HFONT, HFONT_EA = "Georgia", "SimSun"
BFONT, BFONT_EA = "Calibri", "Microsoft YaHei"

prs = Presentation()
prs.slide_width, prs.slide_height = Inches(SW), Inches(SH)
BLANK = prs.slide_layouts[6]


def rgb(h):
    return RGBColor.from_string(h)


def set_font(run, size, color, bold=False, head=False, mono=False, italic=False):
    f = run.font
    f.size = Pt(size); f.bold = bold; f.italic = italic; f.color.rgb = rgb(color)
    latin = "Consolas" if mono else (HFONT if head else BFONT)
    ea = BFONT_EA if mono else (HFONT_EA if head else BFONT_EA)
    f.name = latin
    rPr = run._r.get_or_add_rPr()
    for tag in ("a:ea", "a:cs"):
        el = rPr.find(qn(tag))
        if el is None:
            el = etree.SubElement(rPr, qn(tag))
        el.set("typeface", ea if tag == "a:ea" else latin)
    if head and size >= 18:
        rPr.set("spc", str(int((2.5 if size >= 36 else 1.5 if size >= 24 else 1) * 100)))


def text(slide, x, y, w, h, content, size=16, color=INK, bold=False, head=False,
         mono=False, align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP, margin=0.05, spacing=None):
    """content: str or list of paragraphs; paragraph = str or list of (txt, opts) runs"""
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame; tf.word_wrap = True; tf.vertical_anchor = anchor
    for side in ("left", "right", "top", "bottom"):
        setattr(tf, f"margin_{side}", Inches(margin))
    paras = content if isinstance(content, list) else [content]
    for i, p in enumerate(paras):
        para = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        para.alignment = align
        if spacing:
            para.space_after = Pt(spacing)
        runs = p if isinstance(p, list) else [(p, {})]
        for t, o in runs:
            r = para.add_run(); r.text = t
            set_font(r, o.get("size", size), o.get("color", color), o.get("bold", bold),
                     head, o.get("mono", mono), o.get("italic", False))
    return tb


def box(slide, x, y, w, h, fill, line=None, shape=MSO_SHAPE.RECTANGLE, radius=None, shadow=False):
    s = slide.shapes.add_shape(shape, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid(); s.fill.fore_color.rgb = rgb(fill)
    if line:
        s.line.color.rgb = rgb(line); s.line.width = Pt(1)
    else:
        s.line.fill.background()
    if radius is not None and shape == MSO_SHAPE.ROUNDED_RECTANGLE:
        s.adjustments[0] = radius
    if not shadow:
        sp = s._element.spPr
        etree.SubElement(sp, qn("a:effectLst"))
    s.text_frame.text = ""
    return s


def arrow(slide, x1, y1, x2, y2, color=MUTED, width=1.75, both=False, tip=True):
    c = slide.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(x1), Inches(y1), Inches(x2), Inches(y2))
    c.line.color.rgb = rgb(color); c.line.width = Pt(width)
    ln = c.line._get_or_add_ln()
    if tip:
        etree.SubElement(ln, qn("a:tailEnd"), type="triangle")
    if both:
        etree.SubElement(ln, qn("a:headEnd"), type="triangle")
    return c


def title(slide, t, sub=None, num=None):
    slide.background.fill.solid(); slide.background.fill.fore_color.rgb = rgb(LIGHT)
    box(slide, 0, 0, 0.18, SH, TEAL)
    if num:
        text(slide, M, 0.42, 1.0, 0.5, num, 14, TEAL, bold=True)
    text(slide, M, 0.7, SW - 2 * M, 0.75, t, 30, NAVY, bold=True, head=True)
    if sub:
        text(slide, M, 1.42, SW - 2 * M, 0.45, sub, 15, MUTED)
    text(slide, SW - 3.6, SH - 0.45, 3.0, 0.3, "数模混合仿真：工具与方法", 10, MUTED, align=PP_ALIGN.RIGHT)


def code(slide, x, y, w, h, lines, size=12, label=None):
    box(slide, x, y, w, h, CODEBG, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.03)
    oy = y + 0.12
    if label:
        text(slide, x + 0.2, y + 0.1, w - 0.4, 0.3, label, 10, AMBER, bold=True, mono=True)
        oy = y + 0.42
    paras = []
    for ln in lines:
        if ln.startswith("!"):
            paras.append([(ln[1:], {"color": "FF4D4D", "bold": True})])
        elif ln.strip().startswith(("//", "#", "*")):
            paras.append([(ln, {"color": "7DD3FC"})])
        else:
            paras.append([(ln, {})])
    text(slide, x + 0.2, oy, w - 0.4, h - (oy - y) - 0.1, paras, size, CODEFG, mono=True)


def card(slide, x, y, w, h, head, body, accent=TEAL, hsize=16, bsize=13):
    box(slide, x, y, w, h, CARD, line="E2E8F0")
    box(slide, x, y, 0.07, h, accent)
    text(slide, x + 0.25, y + 0.15, w - 0.4, 0.45, head, hsize, NAVY, bold=True)
    text(slide, x + 0.25, y + 0.62, w - 0.4, h - 0.75, body, bsize, INK, spacing=4)


def bullets(items, size=14):
    return [[("▸ ", {"color": TEAL, "bold": True}), (t, {})] for t in items]


# ---------------- 1 Cover ----------------
s = prs.slides.add_slide(BLANK)
s.background.fill.solid(); s.background.fill.fore_color.rgb = rgb(NAVY)
# decorative square wave (digital) + sine-like (analog) motif
import math
pts = []
for i in range(0, 121):
    xx = 7.2 + i * 0.045
    yy = 3.0 + 0.9 * math.sin(i / 120 * 4 * math.pi)
    pts.append((xx, yy))
for (a, b) in zip(pts[:-1], pts[1:]):
    c = s.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(a[0]), Inches(a[1]), Inches(b[0]), Inches(b[1]))
    c.line.color.rgb = rgb(TEAL); c.line.width = Pt(3)
sq = [(7.2, 5.4), (7.2, 4.6), (8.1, 4.6), (8.1, 5.4), (9.0, 5.4), (9.0, 4.6), (9.9, 4.6), (9.9, 5.4),
      (10.8, 5.4), (10.8, 4.6), (11.7, 4.6), (11.7, 5.4), (12.6, 5.4)]
for (a, b) in zip(sq[:-1], sq[1:]):
    c = s.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(a[0]), Inches(a[1]), Inches(b[0]), Inches(b[1]))
    c.line.color.rgb = rgb(AMBER); c.line.width = Pt(3)
text(s, 7.2, 1.55, 5.4, 0.4, "ANALOG  ·  SPICE / FastSPICE / AMS", 12, TEAL, bold=True)
text(s, 7.2, 5.6, 5.4, 0.4, "DIGITAL  ·  Event-Driven / RNM", 12, AMBER, bold=True)
text(s, M + 0.2, 1.9, 6.4, 0.5, "MIXED-SIGNAL CO-SIMULATION", 14, TEAL, bold=True)
text(s, M + 0.2, 2.45, 6.4, 1.8, ["数模混合仿真", "工具与方法"], 42, WHITE, bold=True, head=True)
text(s, M + 0.2, 4.35, 6.2, 0.9, "主流方案全景 · 建模层级选型 · VCS + XA 实践详解", 18, "CBD5E1", head=True)
box(s, M + 0.2, 5.45, 1.2, 0.06, AMBER)
text(s, M + 0.2, 5.6, 6, 0.4, "验证技术分享  |  2026", 12, "94A3B8")

# ---------------- 2 Agenda ----------------
s = prs.slides.add_slide(BLANK)
title(s, "目录", "Agenda")
agenda = [("01", "为什么需要数模混仿", "背景与适用场景"),
          ("02", "常用工具与方案全景", "三大 EDA 厂商、国产与开源方案"),
          ("03", "建模层级与方案选型", "行为模型 / RNM / AMS / FastSPICE / SPICE"),
          ("04", "实践：VCS + XA 协同架构", "内核同步与两种常见顶层结构"),
          ("05", "实践：仿真流程与环境搭建", "从网表到波形的五个步骤"),
          ("06", "实践：核心配置 vcsAD.init", "分区、接口、总线与端口"),
          ("07", "实践：核心配置 xa.cfg", "精度、电源、波形与仿真控制"),
          ("08", "实践：接口元件与精度控制", "A2D / D2A 与 sim_level"),
          ("09", "常见问题与调试方法", "环境搭建易踩的坑与典型故障排查")]
cw, ch = (SW - 2 * M - 0.5) / 2, 0.82
for i, (n, h, d) in enumerate(agenda):
    col, row = i // 5, i % 5
    x = M + col * (cw + 0.5); y = 2.0 + row * (ch + 0.12)
    box(s, x, y, cw, ch, CARD, line="E2E8F0")
    text(s, x + 0.25, y + 0.06, 1.0, 0.7, n, 26, TEAL if col == 0 else AMBER, bold=True, head=True, anchor=MSO_ANCHOR.MIDDLE)
    text(s, x + 1.35, y + 0.06, cw - 1.5, 0.4, h, 16, NAVY, bold=True)
    text(s, x + 1.35, y + 0.45, cw - 1.5, 0.32, d, 12, MUTED)
s_ag = s

# ---------------- 3 Why ----------------
s = prs.slides.add_slide(BLANK)
title(s, "为什么需要数模混仿", "纯数字仿真看不到模拟行为，纯 SPICE 跑不动完整系统", "01")
cols = [("纯数字仿真 (VCS)", AMBER, ["速度快，可跑完整 SoC 用例", "模拟模块只能用行为模型 / RNM", "无法暴露电压、时序、负载等真实效应", "模型与晶体管电路可能不一致"]),
        ("纯 SPICE 仿真", "94A3B8", ["精度最高，晶体管级行为", "规模受限，数字控制逻辑难以建模", "长时间、长序列场景几乎不可行", "缺少 UVM / 断言 / 覆盖率支持"]),
        ("数模混合仿真", TEAL, ["数字侧 RTL/门级 + UVM 原样复用", "模拟侧按需选择 RNM / AMS / SPICE", "精度/速度可按模块分级调节", "适合接口、上电、校准等数模交互验证"])]
cw = (SW - 2 * M - 0.6) / 3
for i, (h, c, items) in enumerate(cols):
    x = M + i * (cw + 0.3)
    card(s, x, 2.15, cw, 3.4, h, bullets(items), accent=c, bsize=14)
box(s, M, 5.8, SW - 2 * M, 0.85, "E6F6F7")
text(s, M + 0.3, 5.8, SW - 2 * M - 0.6, 0.85,
     [[("典型场景：", {"bold": True, "color": TEAL}), ("ADC/DAC + 数字校准、PLL 锁定、上电复位 (POR)、LDO/Bandgap 启动、IO/PHY 接口、电源管理状态机切换", {})]],
     14, INK, anchor=MSO_ANCHOR.MIDDLE)

# ---------------- Current PWL flow ----------------
s = prs.slides.add_slide(BLANK)
title(s, "现有方式：FSDB 转 PWL 激励 XA 及其局限", "数字波形“录制回放”给模拟——开环、单向，无法替代真正的数模协同仿真", "01")
steps = [("VCS 数字仿真", "RTL + TB", NAVY), ("xx.fsdb", "数字波形", TEAL), ("转换脚本", "fsdb → pwl", AMBER),
         ("xx.pwl", "分段线性源", TEAL), ("XA 模拟仿真", "SPICE 网表", NAVY)]
bw, bh, gap = 2.05, 1.0, 0.42
for i, (h, d, c) in enumerate(steps):
    x = M + i * (bw + gap)
    box(s, x, 2.05, bw, bh, c)
    fg = WHITE if c != AMBER else NAVY
    text(s, x, 2.1, bw, 0.5, h, 15, fg, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
    text(s, x, 2.55, bw, 0.4, d, 11, fg, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
    if i < len(steps) - 1:
        arrow(s, x + bw + 0.05, 2.55, x + bw + gap - 0.05, 2.55, MUTED, 2)
text(s, M, 3.15, SW - 2 * M, 0.4, "✕  模拟输出无法回传数字侧（单向、开环）", 12, "D9534F", bold=True, align=PP_ALIGN.RIGHT)
lims = [("单向开环", "模拟输出不能反馈给数字，校准、环路控制、PLL 锁定、ADC→数字处理等闭环场景无法验证"),
        ("激励固定", "数字行为是预先录制的，模拟状态变化时数字不会响应；改 RTL 需重跑 VCS 并重新转换"),
        ("转换失真与开销", "X/Z 无法表达、边沿取决于转换精度；信号多、时间长时 PWL 文件巨大，转换慢"),
        ("维护与比对成本高", "信号名/电平需手工对应；数字与模拟两套波形分离，结果靠人工对齐比对")]
cw, ch = (SW - 2 * M - 0.3) / 2, 1.2
for i, (h, d) in enumerate(lims):
    x = M + (i % 2) * (cw + 0.3); y = 3.65 + (i // 2) * (ch + 0.2)
    c = TEAL if i % 2 == 0 else AMBER
    box(s, x, y, cw, ch, CARD, line="E2E8F0")
    box(s, x, y, 0.07, ch, c)
    text(s, x + 0.25, y + 0.1, cw - 0.4, 0.4, h, 15, NAVY, bold=True)
    text(s, x + 0.25, y + 0.5, cw - 0.4, ch - 0.6, d, 12, INK)
text(s, M, 6.55, SW - 2 * M, 0.4,
     [[("改进方向：", {"bold": True, "color": TEAL}), ("VCS + XA 协同仿真——数字与模拟同时运行、双向实时交换信号，一份 FSDB 同时看两侧波形。", {})]], 13, INK)

# ---------------- Tools landscape ----------------
s = prs.slides.add_slide(BLANK)
title(s, "常用工具与方案全景", "思路相通：数字事件驱动仿真器 + 模拟求解引擎 + 接口元件；差异在生态与流程", "02")
rows = [("厂商 / 来源", "数字仿真器", "模拟 / SPICE 引擎", "混仿平台 / 方式", "特点"),
        ("Synopsys", "VCS", "PrimeSim XA / Pro\nHSPICE", "VCS + PrimeSim 联合\n(vcsAD.init 配置)", "与 Verdi 调试一体；本次实践重点"),
        ("Cadence", "Xcelium", "Spectre X / APS / FX", "Spectre AMS Designer", "原生 Verilog-AMS；Virtuoso 原理图驱动流程顺畅"),
        ("Siemens EDA", "Questa", "Analog FastSPICE (AFS)\nEldo", "Symphony 混合信号平台", "AFS 大规模后仿能力强；与 Questa/UVM 结合"),
        ("华大九天", "第三方数字仿真器", "ALPS 系列", "联合仿真接口", "国产化方案，能力以厂商资料为准"),
        ("开源", "Icarus / Verilator", "ngspice (XSPICE)", "共享库 / 代码模型耦合", "零成本，适合教学与小规模原型")]
tw = SW - 2 * M
widths = [1.6, 1.9, 2.5, 2.7, tw - 8.7]
tbl = s.shapes.add_table(len(rows), 5, Inches(M), Inches(2.05), Inches(tw), Inches(3.9)).table
for ci, w_ in enumerate(widths):
    tbl.columns[ci].width = Inches(w_)
for ri, row in enumerate(rows):
    tbl.rows[ri].height = Inches(0.5 if ri == 0 else 0.68)
    for ci, v in enumerate(row):
        cell = tbl.cell(ri, ci); cell.fill.solid()
        hl = ri == 1
        cell.fill.fore_color.rgb = rgb(NAVY if ri == 0 else ("E6F6F7" if hl else (WHITE if ri % 2 else "EEF2F6")))
        cell.vertical_anchor = MSO_ANCHOR.MIDDLE
        tf = cell.text_frame; tf.word_wrap = True
        for k, line_ in enumerate(v.split("\n")):
            p = tf.paragraphs[0] if k == 0 else tf.add_paragraph()
            if k == 0:
                p.text = ""
            run = p.add_run(); run.text = line_
            set_font(run, 12 if ri == 0 else 11, WHITE if ri == 0 else (NAVY if ci == 0 else INK), bold=(ri == 0 or ci == 0))
text(s, M, 6.2, tw, 0.6,
     [[("选型提示：", {"bold": True, "color": TEAL}), ("平台通常由“模拟团队的设计环境 + 数字团队的验证环境”共同决定；产品名称与功能随版本演进，请以厂商最新文档为准。", {})]],
     12, INK)

# ---------------- Modeling levels ----------------
s = prs.slides.add_slide(BLANK)
title(s, "建模层级与方案选型", "混仿不只是“接 SPICE”——按验证目标选择抽象层级，速度与精度此消彼长", "03")
levels = [("行为模型", "Verilog logic / real 参数", "只验证功能连通，速度最快", AMBER),
          ("RNM 实数建模", "SV real · nettype (UDN)\nwreal", "接近数字速度，可跑全量回归", AMBER),
          ("AMS 行为模型", "Verilog-AMS\nSV-AMS", "连续时间方程，兼顾速度与行为", "94A3B8"),
          ("FastSPICE 混仿", "XA · Spectre FX · AFS", "晶体管级近似，适合关键场景", TEAL),
          ("SPICE 混仿", "HSPICE · Spectre\nPrimeSim SPICE", "精度最高，最慢，用于签核", TEAL)]
n = len(levels); g = 0.2; bw = (SW - 2 * M - (n - 1) * g) / n
arrow(s, M, 2.3, SW - M, 2.3, MUTED, 2, both=True)
text(s, M, 1.95, 3, 0.3, "◀ 更快 · 更抽象", 11, "B26B00", bold=True)
text(s, SW - M - 3, 1.95, 3, 0.3, "更准 · 更接近电路 ▶", 11, "08707A", bold=True, align=PP_ALIGN.RIGHT)
for i, (h, tools, d, c) in enumerate(levels):
    x = M + i * (bw + g)
    box(s, x, 2.55, bw, 2.1, CARD, line="E2E8F0")
    box(s, x, 2.55, bw, 0.08, c)
    text(s, x + 0.12, 2.7, bw - 0.24, 0.4, h, 15, NAVY, bold=True, align=PP_ALIGN.CENTER)
    text(s, x + 0.12, 3.15, bw - 0.24, 0.65, tools.split("\n"), 11, "08707A" if c == TEAL else "B26B00", bold=True, align=PP_ALIGN.CENTER)
    text(s, x + 0.12, 3.85, bw - 0.24, 0.7, d, 11, MUTED, align=PP_ALIGN.CENTER)
picks = [("功能回归 / 覆盖率", "RNM 为主：跑全量 UVM 回归，模型需与电路做一致性比对", AMBER),
         ("数模交互关键场景", "FastSPICE 混仿：上电、校准、模式切换、环路锁定", TEAL),
         ("精度签核 / 模型校验", "SPICE 混仿 + 后仿网表；校验 RNM/AMS 模型可信度", NAVY)]
cw = (SW - 2 * M - 0.6) / 3
for i, (h, d, c) in enumerate(picks):
    card(s, M + i * (cw + 0.3), 4.85, cw, 1.45, h, d, accent=c, hsize=15, bsize=12)
text(s, M, 6.45, SW - 2 * M, 0.4,
     [[("延伸手段：", {"bold": True, "color": TEAL}), ("MATLAB/Simulink 协同（算法级）· SystemC-AMS（系统级）· 模型与电路自动比对（Model vs. Schematic）", {})]], 12, INK)

# ---------------- 4 Architecture ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：VCS + XA 协同架构", "数字事件驱动内核 + 模拟 FastSPICE 内核，通过接口元件实时交换信号", "04")
# VCS block
box(s, M, 2.2, 4.2, 3.6, "FFF6E8", line=AMBER)
text(s, M + 0.2, 2.3, 3.8, 0.45, "VCS  数字内核", 18, "B26B00", bold=True)
for j, t in enumerate(["Testbench / UVM", "RTL / Gate Netlist", "SVA · Coverage"]):
    b = box(s, M + 0.35, 2.9 + j * 0.9, 3.5, 0.7, AMBER, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.15)
    text(s, M + 0.35, 2.9 + j * 0.9, 3.5, 0.7, t, 14, NAVY, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
# XA block
xx = SW - M - 4.2
box(s, xx, 2.2, 4.2, 3.6, "E6F6F7", line=TEAL)
text(s, xx + 0.2, 2.3, 3.8, 0.45, "XA  模拟内核", 18, "08707A", bold=True)
for j, t in enumerate(["SPICE 网表 (.sp)", "器件模型 (.lib)", "电源 / 激励源"]):
    box(s, xx + 0.35, 2.9 + j * 0.9, 3.5, 0.7, TEAL, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.15)
    text(s, xx + 0.35, 2.9 + j * 0.9, 3.5, 0.7, t, 14, WHITE, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
# middle
mx = M + 4.2 + 0.45; mw = xx - 0.45 - mx
box(s, mx, 2.2, mw, 0.75, NAVY, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.15)
text(s, mx, 2.2, mw, 0.75, "同步调度 (Time Sync)", 14, WHITE, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
arrow(s, M + 4.2, 3.55, xx, 3.55, AMBER, 2.5)
text(s, mx, 3.15, mw, 0.35, "D2A：逻辑 → 电压", 12, "B26B00", bold=True, align=PP_ALIGN.CENTER)
arrow(s, xx, 4.75, M + 4.2, 4.75, TEAL, 2.5)
text(s, mx, 4.85, mw, 0.35, "A2D：逻辑 ← 电压", 12, "08707A", bold=True, align=PP_ALIGN.CENTER)
text(s, mx, 5.25, mw, 0.55, "阈值比较 + 迟滞", 11, MUTED, align=PP_ALIGN.CENTER)
text(s, M, 6.05, SW - 2 * M, 0.8,
     [[("要点：", {"bold": True, "color": TEAL}), ("VCS 按事件推进，XA 按自适应时间步长求解；双方在每个接口事件点同步。接口越多、翻转越频繁，同步开销越大——这是混仿性能的第一影响因素。", {})]],
     13, INK)

# ---------------- Top-level structures ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：VCS + XA 常见顶层结构", "Verilog 作为顶层 / Analog (SPICE) 作为顶层，两种层次结构均受支持", "04")
VFILL, VLINE, AFILL, ALINE = "FBD3A6", "D08A3A", "A9DCE3", "2C8C99"


def node(x, y, w, h, name, kind, size):
    f, l = (VFILL, VLINE) if kind == "V" else (AFILL, ALINE)
    box(s, x, y, w, h, f, line=l)
    text(s, x, y, w, h, [name, "(Verilog)" if kind == "V" else "(Analog)"], size, NAVY,
         align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, margin=0.02)


def wire(x1, y1, x2, y2):
    arrow(s, x1, y1, x2, y2, MUTED, 1.25, tip=False)


def tree(px, pw, label, kinds, accent):
    box(s, px, 2.0, pw, 3.55, CARD, line="E2E8F0")
    box(s, px, 2.0, pw, 0.07, accent)
    text(s, px + 0.2, 2.1, pw - 0.4, 0.35, label, 14, NAVY, bold=True)
    cx = px + pw / 2
    tw_, th = 2.2, 0.6
    node(cx - tw_ / 2, 2.5, tw_, th, "Top Module", kinds[0], 12)
    lw_, lh = 1.9, 0.55
    l2 = [px + pw * 0.27, px + pw * 0.73]
    leaf_w, leaf_h = 1.2, 0.6
    wire(cx, 2.5 + th, cx, 3.3)
    wire(l2[0], 3.3, l2[1], 3.3)
    for j, mx_ in enumerate(l2):
        wire(mx_, 3.3, mx_, 3.45)
        node(mx_ - lw_ / 2, 3.45, lw_, lh, f"Module_{j + 1}", kinds[1 + j], 11)
        lx = [mx_ - 0.68, mx_ + 0.68]
        wire(mx_, 3.45 + lh, mx_, 4.2)
        wire(lx[0], 4.2, lx[1], 4.2)
        for k, x_ in enumerate(lx):
            wire(x_, 4.2, x_, 4.35)
            node(x_ - leaf_w / 2, 4.35, leaf_w, leaf_h, f"Module_{j + 1}_{k + 1}", kinds[1 + j], 9)
    return cx


pw = (SW - 2 * M - 0.4) / 2
tree(M, pw, "结构 A：Verilog 作为顶层（最常用）", ["V", "V", "A"], AMBER)
tree(M + pw + 0.4, pw, "结构 B：Analog (SPICE) 作为顶层", ["A", "A", "V"], TEAL)
text(s, M + 0.1, 5.65, pw - 0.2, 0.75, bullets([
    "Testbench / UVM 与数字 RTL 在顶层，模拟模块以 SPICE subckt 替换同名 Verilog 模块",
    "适合 SoC / 数字主导的系统级验证"]), 11, INK)
text(s, M + pw + 0.5, 5.65, pw - 0.2, 0.75, bullets([
    "顶层为 SPICE 网表（电源、偏置、激励在网表中），数字控制逻辑作为 Verilog 模块被实例化",
    "适合模拟 IP 级验证；在 vcsAD.init 中用 use_verilog 声明 Verilog 子模块"]), 11, INK)
text(s, M, 6.5, SW - 2 * M, 0.4,
     [[("要点：", {"bold": True, "color": TEAL}), ("每个 Verilog ↔ Analog 父子边界都会插入 A2D / D2A 接口元件；颜色相同的子树内部无需转换。", {})]], 12, INK)

# ---------------- 5 Flow ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：仿真流程与环境搭建", "以 VCS + XA 为例，五步完成从网表到联合波形", "05")
steps = [("1", "准备设计", "RTL / TB\nSPICE 网表\n工艺模型"),
         ("2", "划分边界", "use_spice /\nuse_verilog"),
         ("3", "编写配置", "vcsAD.init\nxa.cfg"),
         ("4", "编译运行", "vcs -ad=...\n./simv"),
         ("5", "联合调试", "Verdi 同屏\n数字+模拟波形")]
nw, gap = 2.0, 0.42
tot = len(steps) * nw + (len(steps) - 1) * gap
sx = (SW - tot) / 2
for i, (n, h, d) in enumerate(steps):
    x = sx + i * (nw + gap)
    c = TEAL if i % 2 == 0 else AMBER
    box(s, x, 2.15, nw, 2.3, CARD, line="E2E8F0")
    box(s, x, 2.15, nw, 0.08, c)
    o = box(s, x + nw / 2 - 0.3, 2.4, 0.6, 0.6, c, shape=MSO_SHAPE.OVAL)
    text(s, x + nw / 2 - 0.3, 2.4, 0.6, 0.6, n, 18, WHITE if c == TEAL else NAVY, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, margin=0)
    text(s, x, 3.08, nw, 0.4, h, 16, NAVY, bold=True, align=PP_ALIGN.CENTER)
    text(s, x + 0.1, 3.5, nw - 0.2, 0.9, d.split("\n"), 12, MUTED, align=PP_ALIGN.CENTER)
    if i < len(steps) - 1:
        arrow(s, x + nw + 0.04, 3.3, x + nw + gap - 0.04, 3.3, MUTED, 2)
code(s, M, 4.75, SW - 2 * M, 1.95, [
    "# 编译：-ad 指定混仿配置文件，开启 XA 联合仿真",
    "vcs -full64 -sverilog -debug_access+all -ad=./vcsAD.init -f tb.f -l comp.log",
    "# 运行：模拟结果按 xa.cfg 输出 (FSDB)，数字波形由 $fsdbDumpvars 输出",
    "./simv +UVM_TESTNAME=adc_cal_test -l run.log",
], 12, label="run.sh  (示意，具体选项以所用 VCS/XA 版本手册为准)")

# ---------------- cosim dir ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：cosim 目录结构", "配置、数字用例与混仿输出分目录存放，便于复用与排查", "05")
NW, NH = 1.18, 0.44
def node(cx, y, t, folder):
    if folder:
        box(s, cx - NW / 2, y, NW, NH, TEAL, shape=MSO_SHAPE.ROUNDED_RECTANGLE)
        text(s, cx - NW / 2, y, NW, NH, t, 12, WHITE, bold=True, mono=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, margin=0)
    else:
        box(s, cx - NW / 2, y, NW, NH, CARD, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE)
        text(s, cx - NW / 2, y, NW, NH, t, 11, NAVY, mono=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, margin=0)
def link(px, py, kids, ky):
    my = (py + NH + ky) / 2
    arrow(s, px, py + NH, px, my, TEAL, 1.5, tip=False)
    if len(kids) > 1:
        arrow(s, min(kids), my, max(kids), my, TEAL, 1.5, tip=False)
    for k in kids:
        arrow(s, k, my, k, ky, TEAL, 1.5, tip=False)
Y0, Y1, Y2, Y3, Y4 = 1.95, 2.85, 3.75, 4.65, 5.55
X = [M + 1.28 * (i + 0.5) for i in range(7)]
cfgX, simX, cosX = (X[0] + X[1]) / 2, (X[3] + X[4]) / 2, (X[5] + X[6]) / 2
TX = (cfgX + cosX) / 2
box(s, TX - 1.2, Y0, 2.4, NH, NAVY, shape=MSO_SHAPE.ROUNDED_RECTANGLE)
text(s, TX - 1.2, Y0, 2.4, NH, "cosim 目录结构", 14, WHITE, bold=True, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, margin=0)
link(TX, Y0, [cfgX, simX, cosX], Y1)
node(cfgX, Y1, "cfg", True); node(simX, Y1, "sim", True); node(cosX, Y1, "cosim", True)
link(cfgX, Y1, [X[0], X[1]], Y2)
node(X[0], Y2, "cfg.mk", False); node(X[1], Y2, "ana_cfg", True)
link(X[1], Y2, [X[0], X[1], X[2]], Y3)
node(X[0], Y3, "vcsAD.init", False); node(X[1], Y3, "netlist", True); node(X[2], Y3, "xa.cfg", False)
link(simX, Y1, [simX], Y2)
node(simX, Y2, "basefun", True)
link(simX, Y2, [X[3], X[4]], Y3)
node(X[3], Y3, "wave", True); node(X[4], Y3, "log", True)
link(X[3], Y3, [X[3]], Y4); link(X[4], Y3, [X[4]], Y4)
node(X[3], Y4, "sanity.fsdb", False); node(X[4], Y4, "sanity.log", False)
link(cosX, Y1, [X[5], X[6]], Y2)
node(X[5], Y2, "ana.fsdb", False); node(X[6], Y2, "ana.log", False)
notes = [("cfg/", "cfg.mk：编译/运行选项；ana_cfg/：混仿配置 vcsAD.init、xa.cfg 及 SPICE 网表 netlist/", TEAL),
         ("sim/", "数字用例目录，按用例（如 basefun）存放 wave/ 波形与 log/ 日志", AMBER),
         ("cosim/", "混仿输出：ana.fsdb 模拟侧波形，ana.log XA 日志", TEAL)]
nx = M + 1.28 * 7 + 0.35; nw2 = SW - M - nx
for i, (k, d, c) in enumerate(notes):
    y = 1.95 + i * 1.45
    box(s, nx, y, nw2, 1.3, CARD, line="E2E8F0")
    box(s, nx, y, 0.07, 1.3, c)
    text(s, nx + 0.2, y + 0.08, nw2 - 0.3, 0.38, k, 14, NAVY, bold=True, mono=True)
    text(s, nx + 0.2, y + 0.46, nw2 - 0.3, 0.8, d, 11, INK)
text(s, M, 6.45, SW - 2 * M, 0.4,
     [[("要点：", {"bold": True, "color": TEAL}), ("混仿配置集中在 cfg/ana_cfg，网表与 cfg 同处管理；数字回归与混仿输出分开，互不覆盖", {})]], 12, INK)

# ---------------- 6 vcsAD.init ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：核心配置 vcsAD.init", "一个文件描述“谁是模拟、怎么连、如何转换”", "06")
code(s, M, 2.05, 7.3, 4.75, [
    "// 1. 选择 XA、SPICE 网表、xa.cfg 与输出目录",
    "choose xa -hspice ./spice/adc_top.spi -c ./cfg/xa.cfg -o ./xa_out;",
    "// 2. 总线格式：SPICE 端口 data<3> <-> RTL data[3]",
    "bus_format <%d>;",
    "// 3. 指定走 SPICE 的子电路（默认按端口名对应）",
    "use_spice -cell adc_core;",
    "use_spice -cell ldo -inst tb.dut.u_ldo;",
    "// 注：端口名不一致时可做端口映射，语法见手册",
    "// 4. 指定保持 Verilog 的模块（如 PLL 用行为模型）",
    "use_verilog -module pll_top;",
    "// 5. 接口元件：D2A 输出电平 / A2D 判决阈值",
    "d2a hiv=0.9 lov=0.0 node=*;",
    "a2d loth=0.45 hith=0.55 node=*;",
    "// hiz_off 仅用于双向端口去 HiZ 毛刺，会掩盖真实问题，慎用",
    "// 6. 关闭穿透网络优化：运行时 simv -ad_runopt=noa2aopt+nod2dopt",
], 12, label="vcsAD.init  (示例，以版本手册为准)")
rx = M + 7.6; rw = SW - M - rx
items = [("choose xa", "-hspice/-nspectre 指定网表格式，-c 指 xa.cfg，-o 输出目录", TEAL),
         ("bus_format", "解决 SPICE 总线 <%d> 与 Verilog [%d] 命名不一致", AMBER),
         ("use_spice", "按 cell/inst 替换为 SPICE；端口默认按名对应，不一致时需映射（见手册）", TEAL),
         ("use_verilog", "在 SPICE 层次下指定仍用 Verilog 仿真的模块", AMBER),
         ("a2d / d2a · 报告", "阈值匹配电源域；查 interface_element.rpt / port.rpt / hierarchy.rpt", TEAL)]
for i, (k, d, c) in enumerate(items):
    y = 2.05 + i * 0.96
    box(s, rx, y, rw, 0.84, CARD, line="E2E8F0")
    box(s, rx, y, 0.07, 0.84, c)
    text(s, rx + 0.2, y + 0.05, rw - 0.3, 0.32, k, 14, NAVY, bold=True, mono=True)
    text(s, rx + 0.2, y + 0.38, rw - 0.3, 0.45, d, 11, MUTED)

# ---------------- xa.cfg ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：核心配置 xa.cfg", "XA 自身的控制文件：决定“算多准、网表怎么解析、看哪些波形、用多少资源”", "07")
code(s, M, 2.05, 7.3, 4.4, [
    "// 1. 仿真精度（3~7，默认 3，常用 4）",
    "!set_sim_level 4                    // 全局",
    "set_sim_level 6 -subckt chgpump    // 按 subckt",
    "set_sim_level 5 -inst xpll         // 按实例",
    "// 2. 网表解析",
    "set_duplicate_rule -select_subckt first   // 重复模块",
    "set_sim_case -case sensitive              // 区分大小写",
    "",
    "// 3. 波形输出：格式 + 探测范围",
    "!set_waveform_option -format fsdb",
    "set_waveform_option -flush 1u",
    "!probe_waveform_voltage -vsub tb.u_adc.* -level 3",
    "!probe_waveform_current -isub tb.u_ldo.* -level 2",
    "",
    "// 4. 资源与消息",
    "!set_multi_core -core 4",
    "set_message_option -limit 5000",
], 11, label="xa.cfg  (示例，以所用 XA/PrimeSim 版本 Command Reference 为准)")
rx = M + 7.6; rw = SW - M - rx
items = [("set_sim_level", "全局精度主旋钮，常用 4；-subckt / -inst 对关键模块单独提级", TEAL),
         ("set_duplicate_rule", "网表中 subckt 重复定义时选择哪一份，避免解析报错", AMBER),
         ("set_sim_case", "实例/节点名是否区分大小写，需与 Verilog 侧命名一致", TEAL),
         ("set_waveform_option / probe_*", "FSDB 可在 Verdi 与数字波形对齐；-vsub/-level 限定范围控制体积", AMBER),
         ("set_multi_core", "多核并行加速；set_message_option 限制告警数量", TEAL)]
for i, (k, d, c) in enumerate(items):
    y = 2.05 + i * 0.9
    box(s, rx, y, rw, 0.8, CARD, line="E2E8F0")
    box(s, rx, y, 0.07, 0.8, c)
    text(s, rx + 0.2, y + 0.04, rw - 0.3, 0.32, k, 13, NAVY, bold=True, mono=True)
    text(s, rx + 0.2, y + 0.36, rw - 0.3, 0.42, d, 10.5, MUTED)
box(s, M, 6.6, SW - 2 * M, 0.42, "E6F6F7")
text(s, M + 0.3, 6.6, SW - 2 * M - 0.6, 0.42,
     [[("关联方式：", {"bold": True, "color": TEAL}), ("vcsAD.init 中 choose xa ... -c xa.cfg 引用；vcsAD.init 管“边界与接口”，xa.cfg 管“模拟侧求解与输出”。", {})]],
     12, INK, anchor=MSO_ANCHOR.MIDDLE)

# ---------------- 7 Interface + XA accuracy ----------------
s = prs.slides.add_slide(BLANK)
title(s, "实践：接口元件与 XA 精度控制", "接口决定“信号能否正确穿越”，sim_level 决定“精度与速度的取舍”", "08")
# left: threshold diagram
lw = 5.6
box(s, M, 2.05, lw, 4.7, CARD, line="E2E8F0")
text(s, M + 0.25, 2.15, lw - 0.5, 0.4, "A2D 阈值与迟滞", 16, NAVY, bold=True)
gx, gy, gw, gh = M + 0.9, 2.75, lw - 1.3, 2.6
arrow(s, gx, gy + gh, gx + gw, gy + gh, MUTED, 1.25, tip=False)
arrow(s, gx, gy + gh, gx, gy - 0.05, MUTED, 1.25, tip=False)
for v, lab, c in [(0.9, "VDD 0.9V", MUTED), (0.63, "hith 0.63V", TEAL), (0.27, "loth 0.27V", AMBER)]:
    yy = gy + gh - v / 1.0 * gh
    ln = s.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(gx), Inches(yy), Inches(gx + gw), Inches(yy))
    ln.line.color.rgb = rgb(c); ln.line.width = Pt(1); ln.line.dash_style = 4
    text(s, M + 0.05, yy - 0.15, 0.85, 0.3, lab.split()[0], 10, c, bold=True, align=PP_ALIGN.RIGHT)
# ramp waveform
r = [(gx, gy + gh - 0.05), (gx + 0.6, gy + gh - 0.05), (gx + 1.6, gy + gh - 0.9 * gh), (gx + 2.4, gy + gh - 0.9 * gh), (gx + 3.4, gy + gh - 0.05), (gx + gw, gy + gh - 0.05)]
for a, b in zip(r[:-1], r[1:]):
    c = s.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(a[0]), Inches(a[1]), Inches(b[0]), Inches(b[1]))
    c.line.color.rgb = rgb(TEAL); c.line.width = Pt(2.5)
text(s, M + 0.25, 5.5, lw - 0.5, 1.2, bullets(["上升过 hith → 逻辑 1；下降过 loth → 逻辑 0", "介于两者之间保持原值，避免毛刺抖动", "阈值通常取 VDD 的 30% / 70%"]), 12, INK)
# right: table
rx = M + lw + 0.4; rw = SW - M - rx
text(s, rx, 2.05, rw, 0.4, "XA 仿真等级 set_sim_level（3~7，默认 3，常用 4）", 14, NAVY, bold=True)
rows = [("等级", "精度", "速度", "适用模块"),
        ("3", "低", "极快", "大规模数字/存储阵列"),
        ("4 – 5", "中", "快", "一般数模接口、电源开关"),
        ("6", "较高", "中", "比较器、ADC/DAC 主体"),
        ("7", "最高", "慢", "PLL/VCO、Bandgap、精密模拟")]
tbl = s.shapes.add_table(len(rows), 4, Inches(rx), Inches(2.55), Inches(rw), Inches(2.4)).table
widths = [1.0, 0.9, 0.9, rw - 2.8]
for ci, w_ in enumerate(widths):
    tbl.columns[ci].width = Inches(w_)
for ri, row in enumerate(rows):
    for ci, v in enumerate(row):
        cell = tbl.cell(ri, ci); cell.fill.solid()
        cell.fill.fore_color.rgb = rgb(NAVY if ri == 0 else (WHITE if ri % 2 else "EEF2F6"))
        tf = cell.text_frame; tf.paragraphs[0].text = ""
        run = tf.paragraphs[0].add_run(); run.text = v
        set_font(run, 12, WHITE if ri == 0 else INK, bold=(ri == 0))
code(s, rx, 5.15, rw, 1.6, [
    "set_sim_level 4                 // 全局默认",
    "set_sim_level 6 -subckt chgpump // 局部提级",
    "set_waveform_option -format fsdb",
], 11, label="xa.cfg  (示例)")

# ---------------- 8 Debug ----------------
s = prs.slides.add_slide(BLANK)
title(s, "常见问题与调试方法", "环境搭建易踩的坑 + 运行中的典型故障，大多出在数模“边界”上", "09")
probs = [("SPICE 网表单独设了结束时间", "数字部分还没跑完，仿真就提前结束", "仿真时长由 testbench / $finish 控制；网表中去掉 .tran 结束时间"),
         ("Cadence 导出网表格式不对", "非 HSPICE 格式，XA 无法识别网表", "导出时选择 HSPICE 格式，与 choose xa -hspice 保持一致"),
         ("网表顶层例化了 cell", "顶层带 X 实例，与 Verilog 侧例化重复或冲突", "导出时只保留 .subckt 定义，不在顶层例化；由 use_spice 替换实例"),
         ("SPICE 网表没有添加 lib 库", "器件模型找不到，编译或仿真报错", ".lib / .include 工艺模型库及对应 corner"),
         ("端口名不一致 / 方向错误", "端口悬空；或接口元件插错导致输出无驱动", "统一端口名或用 port_map 映射；查 port.rpt / interface_element.rpt"),
         ("bus_format / 大小写不对", "data[0] 与 data<0> 无法对应，总线悬空", "vcsAD.init 中 bus_format 与网表写法一致 + set_sim_case；查 port.rpt"),
         ("供电电压 / 阈值不对", "模拟侧电源未加或电压值错；1.8V 域用 0.9V 阈值", "核对电源电压与电源域；按电源域设置 a2d / d2a"),
         ("X / Z 传入模拟侧", "D2A 映射不确定，模拟节点浮空或处于中间电平", "复位前确保驱动确定值；必要时配置 X/Z 映射电平"),
         ("仿真极慢 / 不收敛", "接口过多、步长过小、关键节点浮空", "收缩分区、降低非关键模块 sim_level、检查浮空节点")]
y0 = 1.95; rh = 0.48
hdr = [("问题", 3.3), ("现象 / 根因", 4.6), ("排查与修复", SW - 2 * M - 7.9)]
xcur = M
for h, w_ in hdr:
    box(s, xcur, y0, w_, 0.4, NAVY)
    text(s, xcur + 0.15, y0, w_ - 0.2, 0.4, h, 13, WHITE, bold=True, anchor=MSO_ANCHOR.MIDDLE)
    xcur += w_
for i, (p, c_, f) in enumerate(probs):
    y = y0 + 0.4 + i * rh
    box(s, M, y, SW - 2 * M, rh, WHITE if i % 2 == 0 else "EEF2F6")
    box(s, M, y, 0.07, rh, TEAL if i % 2 == 0 else AMBER)
    text(s, M + 0.2, y, 3.05, rh, p, 12, NAVY, bold=True, anchor=MSO_ANCHOR.MIDDLE)
    text(s, M + 3.45, y, 4.4, rh, c_, 11, INK, anchor=MSO_ANCHOR.MIDDLE)
    text(s, M + 8.05, y, hdr[2][1] - 0.25, rh, f, 11, INK, anchor=MSO_ANCHOR.MIDDLE)
text(s, M, 6.78, SW - 2 * M, 0.4,
     [[("调试抓手：", {"bold": True, "color": TEAL}), ("comp.log 中的接口元件/分区报告  ·  XA 日志中的收敛告警  ·  Verdi 同屏对齐数字信号与模拟电压", {})]], 12, INK)

# ---------------- Debug files ----------------
s = prs.slides.add_slide(BLANK)
title(s, "排查文件：simv.msv 报告与 XA 日志", "编译后自动生成，接口/端口/网表问题先看这里", "09")
code(s, M, 2.05, 4.3, 4.35, [
    "Verilog_Top/",
    "├── vcsAD.init",
    "├── xa.cfg",
    "├── simv.daidir/",
    "├── !simv.msv/",
    "│   ├── hierarchy.rpt",
    "│   ├── interface_element.rpt",
    "│   ├── mview.rpt",
    "│   ├── port.rpt",
    "│   └── use_cell_view.rpt",
    "└── results/xa/",
    "    ├── !xa.log",
    "    └── xa.fsdb",
], 12, label="目录结构")
files = [("hierarchy.rpt", "混仿层次：哪些实例是 Verilog / SPICE（[..] 数字、<..> 模拟）", TEAL),
         ("interface_element.rpt", "插入的 a2d/d2a 数量及每个节点的阈值，核对电源域和方向", AMBER),
         ("mview.rpt", "各 cell 的视图选择（Verilog / Spice / Verilog-A）及顶层模块", TEAL),
         ("port.rpt", "use_spice 绑定的 cell 与端口；附 port_map 基本语法", AMBER),
         ("use_cell_view.rpt", "vcsAD.init 中每条命令实际划分到的实例，确认替换生效", TEAL),
         ("results/xa/xa.log", "XA 实际命令行、网表解析、收敛告警；xa.fsdb 为波形", AMBER)]
rx = M + 4.6; rw = SW - M - rx
for i, (k, d, c) in enumerate(files):
    y = 2.05 + i * 0.73
    box(s, rx, y, rw, 0.64, CARD, line="E2E8F0")
    box(s, rx, y, 0.07, 0.64, c)
    text(s, rx + 0.2, y, 2.6, 0.64, k, 13, NAVY, bold=True, mono=True, anchor=MSO_ANCHOR.MIDDLE)
    text(s, rx + 2.85, y, rw - 3.0, 0.64, d, 11, INK, anchor=MSO_ANCHOR.MIDDLE)
text(s, M, 6.6, SW - 2 * M, 0.4,
     [[("排查顺序：", {"bold": True, "color": TEAL}), ("use_cell_view / mview 确认划分  →  port / interface_element 核对端口与接口  →  xa.log 查网表与收敛", {})]], 12, INK)

# ---------------- 10 Closing ----------------
s = prs.slides.add_slide(BLANK)
s.background.fill.solid(); s.background.fill.fore_color.rgb = rgb(NAVY)
text(s, M + 0.2, 1.4, 8, 0.5, "KEY TAKEAWAYS", 14, TEAL, bold=True)
text(s, M + 0.2, 1.9, 10, 0.9, "总结", 40, WHITE, bold=True, head=True)
kt = ["主流方案：VCS+PrimeSim/XA、Xcelium+Spectre AMS、Questa+Symphony/AFS，思路相通",
      "按目标选层级：RNM 跑回归，FastSPICE 攻关键场景，SPICE 做签核与模型校验",
      "VCS+XA 两个配置：vcsAD.init 管边界与接口，xa.cfg 管精度、网表解析与波形",
      "常见问题：网表格式/顶层例化/lib/结束时间、端口与 bus_format、供电与阈值、X/Z"]
for i, t in enumerate(kt):
    y = 2.95 + i * 0.6
    box(s, M + 0.2, y + 0.12, 0.28, 0.28, TEAL if i % 2 == 0 else AMBER, shape=MSO_SHAPE.OVAL)
    text(s, M + 0.7, y, 11.5, 0.55, t, 17, "E2E8F0", anchor=MSO_ANCHOR.MIDDLE)
text(s, M + 0.2, 6.15, 10, 0.6, "Thanks  ·  Q & A", 22, AMBER, bold=True, head=True)

prs.save(OUT)
print("saved", OUT)

