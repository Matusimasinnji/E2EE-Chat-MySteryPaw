from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

from docx import Document
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_LINE_SPACING, WD_TAB_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt, RGBColor
from reportlab.graphics import renderPDF
from reportlab.graphics.shapes import Drawing, Line, Polygon, Rect, String
from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT, TA_RIGHT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    ListFlowable,
    ListItem,
    NextPageTemplate,
    PageBreak,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
)
from reportlab.platypus.flowables import Flowable

from whitepaper_multilang_content import LOCALES, build_zh_hant_locale


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_DIR = ROOT / "apps" / "flutter_app" / "assets" / "about"

PAGE_SIZE = A4
MARGIN_X = 18 * mm
MARGIN_TOP = 22 * mm
MARGIN_BOTTOM = 18 * mm

PDF_FONT_REGISTRY = {
    "en": {"body": "Helvetica", "bold": "Helvetica", "code": "Courier"},
    "ja": {"body": "YuGothR", "bold": "YuGothM", "code": "Courier"},
    "zh-Hans": {"body": "SimSun", "bold": "SimHei", "code": "Courier"},
    "zh-Hant": {"body": "msjh", "bold": "msjhbd", "code": "Courier"},
}

DOCX_FONT_REGISTRY = {
    "en": {"body": "Arial", "bold": "Arial", "code": "Courier New"},
    "ja": {"body": "Yu Gothic", "bold": "Yu Gothic", "code": "Courier New"},
    "zh-Hans": {"body": "SimSun", "bold": "SimHei", "code": "Courier New"},
    "zh-Hant": {"body": "Microsoft JhengHei", "bold": "Microsoft JhengHei", "code": "Courier New"},
}

FONT_PATHS = {
    "Arial": None,
    "YuGothR": r"C:\Windows\Fonts\YuGothR.ttc",
    "YuGothM": r"C:\Windows\Fonts\YuGothM.ttc",
    "SimSun": r"C:\Windows\Fonts\simsun.ttc",
    "SimHei": r"C:\Windows\Fonts\simhei.ttf",
    "msjh": r"C:\Windows\Fonts\msjh.ttc",
    "msjhbd": r"C:\Windows\Fonts\msjhbd.ttc",
    "Courier": None,
}


def register_fonts():
    for name, path in FONT_PATHS.items():
        if path and name not in pdfmetrics.getRegisteredFontNames():
            pdfmetrics.registerFont(TTFont(name, path))


def set_run_font(run, name, size=None, bold=None, italic=None, color=None):
    run.font.name = name
    run._element.rPr.rFonts.set(qn("w:ascii"), name)
    run._element.rPr.rFonts.set(qn("w:hAnsi"), name)
    run._element.rPr.rFonts.set(qn("w:eastAsia"), name)
    if size is not None:
        run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold
    if italic is not None:
        run.italic = italic
    if color is not None:
        run.font.color.rgb = color


def set_paragraph_format(p, before=0, after=6, line=1.15, align=WD_ALIGN_PARAGRAPH.LEFT, keep_with_next=False):
    pf = p.paragraph_format
    pf.space_before = Pt(before)
    pf.space_after = Pt(after)
    pf.line_spacing_rule = WD_LINE_SPACING.MULTIPLE
    pf.line_spacing = line
    p.alignment = align
    pf.keep_with_next = keep_with_next


def set_cell_margins(cell, top=80, start=120, bottom=80, end=120):
    tc_pr = cell._tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for side, value in (("top", top), ("start", start), ("bottom", bottom), ("end", end)):
        el = tc_mar.find(qn(f"w:{side}"))
        if el is None:
            el = OxmlElement(f"w:{side}")
            tc_mar.append(el)
        el.set(qn("w:w"), str(value))
        el.set(qn("w:type"), "dxa")


def set_cell_shading(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.first_child_found_in("w:shd")
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_cell_border(cell, color="D2D2D2", width=8):
    tc_pr = cell._tc.get_or_add_tcPr()
    borders = tc_pr.first_child_found_in("w:tcBorders")
    if borders is None:
        borders = OxmlElement("w:tcBorders")
        tc_pr.append(borders)
    for edge in ("left", "top", "right", "bottom"):
        el = borders.find(qn(f"w:{edge}"))
        if el is None:
            el = OxmlElement(f"w:{edge}")
            borders.append(el)
        el.set(qn("w:val"), "single")
        el.set(qn("w:sz"), str(width))
        el.set(qn("w:space"), "0")
        el.set(qn("w:color"), color)


def add_docx_table(doc, rows, widths, font_name, font_size=9.0):
    table = doc.add_table(rows=len(rows), cols=len(rows[0]))
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.style = "Table Grid"
    table.autofit = False
    total = float(sum(widths)) if widths else 1.0
    scaled_widths = [(w / total) * 6.5 for w in widths]
    for row in table.rows:
        for idx, width in enumerate(scaled_widths):
            row.cells[idx].width = Inches(width)
    for r_idx, row in enumerate(rows):
        for c_idx, value in enumerate(row):
            cell = table.cell(r_idx, c_idx)
            cell.text = ""
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
            set_cell_margins(cell)
            set_cell_border(cell)
            set_cell_shading(cell, "EDEDED" if r_idx == 0 else "FFFFFF")
            p = cell.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_before = Pt(0)
            p.paragraph_format.space_after = Pt(0)
            p.paragraph_format.line_spacing = 1.0
            for line_idx, part in enumerate(str(value).split("\n")):
                if line_idx:
                    p.add_run().add_break()
                run = p.add_run(part)
                set_run_font(run, font_name, size=font_size, bold=(r_idx == 0), color=RGBColor(0, 0, 0))
    return table


def add_docx_callout(doc, text, font_name):
    table = doc.add_table(rows=1, cols=1)
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.style = "Table Grid"
    table.autofit = False
    table.rows[0].cells[0].width = Inches(6.5)
    cell = table.cell(0, 0)
    cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
    set_cell_margins(cell, top=120, bottom=120, start=160, end=160)
    set_cell_border(cell, color="B8B8B8")
    set_cell_shading(cell, "F4F4F4")
    p = cell.paragraphs[0]
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.15
    run = p.add_run(text)
    set_run_font(run, font_name, size=11, color=RGBColor(0, 0, 0))
    return table


def set_page_number(paragraph):
    paragraph.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    run = paragraph.add_run()
    fld_begin = OxmlElement("w:fldChar")
    fld_begin.set(qn("w:fldCharType"), "begin")
    instr = OxmlElement("w:instrText")
    instr.set(qn("xml:space"), "preserve")
    instr.text = " PAGE "
    fld_sep = OxmlElement("w:fldChar")
    fld_sep.set(qn("w:fldCharType"), "separate")
    fld_text = OxmlElement("w:t")
    fld_text.text = "1"
    fld_end = OxmlElement("w:fldChar")
    fld_end.set(qn("w:fldCharType"), "end")
    run._r.append(fld_begin)
    run._r.append(instr)
    run._r.append(fld_sep)
    run._r.append(fld_text)
    run._r.append(fld_end)


class SectionLabel(Flowable):
    def __init__(self, label: str):
        super().__init__()
        self.label = label

    def wrap(self, availWidth, availHeight):
        return 0, 0

    def draw(self):
        self.canv._doc.section_label = self.label


class WhitepaperDocTemplate(BaseDocTemplate):
    def __init__(self, filename: str, font_name: str, **kwargs):
        super().__init__(filename, pagesize=PAGE_SIZE, **kwargs)
        self.section_label = ""
        self.font_name = font_name
        self._setup_frames()

    def _setup_frames(self):
        width, height = PAGE_SIZE
        frame = Frame(
            MARGIN_X,
            MARGIN_BOTTOM,
            width - 2 * MARGIN_X,
            height - MARGIN_TOP - MARGIN_BOTTOM,
            id="body",
            leftPadding=0,
            rightPadding=0,
            topPadding=0,
            bottomPadding=0,
            showBoundary=0,
        )
        self.addPageTemplates(
            [
                PageTemplate(id="Cover", frames=[frame], onPage=self.draw_cover),
                PageTemplate(id="Body", frames=[frame], onPage=self.draw_body),
            ]
        )

    def afterFlowable(self, flowable):
        if isinstance(flowable, Paragraph):
            style_name = getattr(flowable.style, "name", "")
            text = flowable.getPlainText().strip()
            if style_name == "SectionHeading":
                label = text.split(maxsplit=1)[0]
                self.section_label = label
            elif style_name == "SectionSub":
                self.section_label = self.section_label or ""

    def draw_cover(self, canvas, doc):
        width, height = PAGE_SIZE
        canvas.saveState()
        canvas.setFillColor(colors.white)
        canvas.rect(0, 0, width, height, fill=1, stroke=0)
        left = MARGIN_X
        right = width - MARGIN_X
        top = height - 18 * mm
        label_style = self.styles["CoverLabel"]
        small_style = self.styles["CoverSmall"]
        title_style = self.styles["CoverTitle"]
        subtitle_style = self.styles["CoverSubtitle"]
        quote_style = self.styles["CoverQuote"]
        card_label_style = self.styles["CoverCardLabel"]
        card_value_style = self.styles["CoverCardValue"]
        footer_style = self.styles["CoverFooter"]

        def draw_para(text, style, x, y, w):
            p = Paragraph(text, style)
            _, h = p.wrap(w, height)
            p.drawOn(canvas, x, y - h)
            return h

        draw_para(self.cover["kicker"], label_style, left, top - 7 * mm, 120 * mm)
        draw_para(self.cover["status"], small_style, left, top - 13 * mm, 50 * mm)
        draw_para(self.cover["subtitle"], small_style, left, top - 19 * mm, 80 * mm)
        draw_para(self.cover["year"], small_style, left, top - 25 * mm, 30 * mm)

        e2ee_style = ParagraphStyle(
            "CoverE2EE",
            parent=label_style,
            fontName=self.font_name["bold"],
            fontSize=42,
            leading=44,
            alignment=TA_RIGHT,
        )
        draw_para("E2EE", e2ee_style, width - 72 * mm, top - 8 * mm, 54 * mm)
        rule_y = height - 43 * mm
        canvas.setStrokeColor(colors.black)
        canvas.setLineWidth(1.3)
        canvas.line(left, rule_y, right, rule_y)

        title_p = Paragraph(self.cover["title"], title_style)
        tw, th = title_p.wrap(150 * mm, 70 * mm)
        title_p.drawOn(canvas, left, rule_y - 28 * mm - th)
        subtitle_p = Paragraph(self.cover["summary"], subtitle_style)
        sw, sh = subtitle_p.wrap(140 * mm, 28 * mm)
        subtitle_p.drawOn(canvas, left, rule_y - 28 * mm - th - 10 * mm - sh)
        quote_p = Paragraph(self.cover["quote"], quote_style)
        qw, qh = quote_p.wrap(145 * mm, 42 * mm)
        quote_p.drawOn(canvas, left, rule_y - 28 * mm - th - 30 * mm - sh - qh)

        cards = self.cover["cards"]
        card_w = 76 * mm
        card_h = 28 * mm
        gap_x = 10 * mm
        gap_y = 10 * mm
        card_top = 72 * mm
        xs = [left, left + card_w + gap_x]
        ys = [card_top + card_h + gap_y, card_top]
        idx = 0
        for row_y in ys:
            for card_x in xs:
                label, body = cards[idx]
                idx += 1
                canvas.setStrokeColor(colors.HexColor("#D8D8D8"))
                canvas.setFillColor(colors.white)
                canvas.rect(card_x, row_y, card_w, card_h, fill=1, stroke=1)
                p = Paragraph(label, card_label_style)
                _, lh = p.wrap(card_w - 8 * mm, 8 * mm)
                p.drawOn(canvas, card_x + 4 * mm, row_y + card_h - 7 * mm - lh)
                p = Paragraph(body.replace("\n", "<br/>"), card_value_style)
                _, vh = p.wrap(card_w - 8 * mm, card_h - 10 * mm)
                p.drawOn(canvas, card_x + 4 * mm, row_y + card_h - 10 * mm - lh - vh)

        canvas.setStrokeColor(colors.HexColor("#E0E0E0"))
        canvas.setLineWidth(0.8)
        canvas.line(left, 14 * mm, right, 14 * mm)
        draw_para(self.cover["footer_left"], footer_style, left, 11.5 * mm, 45 * mm)
        draw_para(self.cover["footer_right"], footer_style, right - 65 * mm, 11.5 * mm, 65 * mm)
        canvas.restoreState()

    def draw_body(self, canvas, doc):
        width, height = PAGE_SIZE
        canvas.saveState()
        left = MARGIN_X
        right = width - MARGIN_X
        top = height - 16 * mm
        bottom = 13 * mm
        canvas.setStrokeColor(colors.black)
        canvas.setLineWidth(1.0)
        canvas.line(left, top - 6 * mm, right, top - 6 * mm)
        canvas.setFont(self.font_name["body"], 9)
        canvas.setFillColor(colors.HexColor("#808080"))
        if self.section_label:
            canvas.drawString(left, top, self.section_label)
        canvas.drawRightString(right, bottom, str(canvas.getPageNumber()))
        footer = Paragraph(
            self.footer_text,
            ParagraphStyle(
                "BodyFooter",
                parent=self.styles["BodyCaption"],
                fontName=self.font_name["body"],
                fontSize=9,
                leading=11,
                textColor=colors.HexColor("#808080"),
            ),
        )
        _, fh = footer.wrap(70 * mm, 8 * mm)
        footer.drawOn(canvas, left, bottom - 1 * mm - (fh - 8 * mm))
        canvas.setStrokeColor(colors.HexColor("#E0E0E0"))
        canvas.setLineWidth(0.8)
        canvas.line(left, 9 * mm, right, 9 * mm)
        canvas.restoreState()


def build_pdf(locale: str, output: Path):
    register_fonts()
    spec = build_zh_hant_locale(LOCALES["zh-Hans"]) if locale == "zh-Hant" else LOCALES[locale]
    font_name = PDF_FONT_REGISTRY[locale]
    doc = WhitepaperDocTemplate(
        str(output),
        font_name=font_name,
        leftMargin=MARGIN_X,
        rightMargin=MARGIN_X,
        topMargin=20 * mm,
        bottomMargin=16 * mm,
        title=spec["cover"]["title"],
        author="Codex",
        subject=spec["cover"]["summary"],
        creator="Codex / reportlab",
    )
    doc.styles = build_styles(font_name)
    doc.cover = spec["cover"]
    doc.footer_text = spec["footer"]
    story = []
    story.append(Spacer(1, 1 * mm))
    story.append(SectionLabel("00"))
    story.append(NextPageTemplate("Body"))
    story.append(PageBreak())
    for idx, section in enumerate(spec["sections"]):
        story.append(Paragraph(f'{section["label"]} {section["title"]}', doc.styles["SectionHeading"]))
        story.append(Spacer(1, 2 * mm))
        for para_text in section.get("paragraphs", []):
            story.append(Paragraph(para_text, doc.styles["BodyCN"]))
            story.append(Spacer(1, 2 * mm))
        if section.get("note"):
            story.append(make_callout(section["note"], doc.styles, font_name))
            story.append(Spacer(1, 3 * mm))
        for table in section.get("tables", []):
            story.append(make_table(table["rows"], table["widths"], doc.styles, font_name, table.get("font_size", 9)))
            story.append(Spacer(1, 3 * mm))
        if idx < len(spec["sections"]) - 1:
            story.append(SectionLabel(spec["sections"][idx + 1]["label"]))
            story.append(PageBreak())
    doc.multiBuild(story)
    return output


def build_styles(font_name):
    styles = getSampleStyleSheet()
    styles.add(
        ParagraphStyle(
            name="CoverLabel",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=10,
            leading=12,
            textColor=colors.HexColor("#777777"),
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverSmall",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=9.5,
            leading=12,
            textColor=colors.HexColor("#777777"),
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverTitle",
            parent=styles["Normal"],
            fontName=font_name["bold"],
            fontSize=30,
            leading=32,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverSubtitle",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=13,
            leading=19,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverQuote",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=20,
            leading=26,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverCardLabel",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=8,
            leading=10,
            textColor=colors.HexColor("#808080"),
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverCardValue",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=10.5,
            leading=14,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverFooter",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=9,
            leading=11,
            textColor=colors.HexColor("#808080"),
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="SectionHeading",
            parent=styles["Normal"],
            fontName=font_name["bold"],
            fontSize=22,
            leading=26,
            textColor=colors.black,
            alignment=TA_LEFT,
            spaceAfter=4,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="BodyCN",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=10.5,
            leading=16,
            textColor=colors.black,
            alignment=TA_LEFT,
            spaceAfter=4,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="BodyCaption",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=8.8,
            leading=12,
            textColor=colors.HexColor("#666666"),
            alignment=TA_LEFT,
            spaceAfter=3,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="Callout",
            parent=styles["Normal"],
            fontName=font_name["body"],
            fontSize=11,
            leading=16,
            textColor=colors.black,
            alignment=TA_LEFT,
            wordWrap="CJK",
        )
    )
    return styles


def make_callout(text, styles, font_name):
    p = Paragraph(text, styles["Callout"])
    tbl = Table([[p]], colWidths=[170 * mm])
    tbl.setStyle(
        [
            ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#F4F4F4")),
            ("BOX", (0, 0), (-1, -1), 0.8, colors.HexColor("#B8B8B8")),
            ("LEFTPADDING", (0, 0), (-1, -1), 10),
            ("RIGHTPADDING", (0, 0), (-1, -1), 10),
            ("TOPPADDING", (0, 0), (-1, -1), 8),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
        ]
    )
    return tbl


def make_table(table_data, widths, styles, font_name, font_size=9):
    rows = []
    for r_idx, row in enumerate(table_data):
        cells = []
        for cell in row:
            style = styles["BodyCaption"] if r_idx == 0 else styles["BodyCN"]
            cells.append(Paragraph(str(cell).replace("\n", "<br/>"), style))
        rows.append(cells)
    total = float(sum(widths)) if widths else 1.0
    scaled_widths = [(w / total) * 170 * mm for w in widths]
    tbl = Table(rows, colWidths=scaled_widths, repeatRows=1)
    tbl.setStyle(
        [
            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#EDEDED")),
            ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#D2D2D2")),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
            ("LEFTPADDING", (0, 0), (-1, -1), 6),
            ("RIGHTPADDING", (0, 0), (-1, -1), 6),
            ("TOPPADDING", (0, 0), (-1, -1), 5),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ]
    )
    return tbl


def docx_section(doc, section, font_name):
    p = doc.add_paragraph(style="Heading 1")
    run = p.add_run(f'{section["label"]} {section["title"]}')
    set_run_font(run, font_name["bold"], size=16, bold=True, color=RGBColor(0, 0, 0))
    set_paragraph_format(p, before=16, after=8, line=1.1, keep_with_next=True)
    for para_text in section.get("paragraphs", []):
        p = doc.add_paragraph()
        run = p.add_run(para_text)
        set_run_font(run, font_name["body"], size=11, color=RGBColor(0, 0, 0))
        set_paragraph_format(p, before=0, after=6, line=1.15)
    if section.get("note"):
        add_docx_callout(doc, section["note"], font_name["body"])
    for table in section.get("tables", []):
        add_docx_table(doc, table["rows"], table["widths"], font_name["body"], table.get("font_size", 9))
        doc.add_paragraph("")


def add_docx_cover(doc, spec, font_name):
    def add_paragraph(text, size, bold=False, align=WD_ALIGN_PARAGRAPH.LEFT, after=6, color=None, font=font_name["body"]):
        p = doc.add_paragraph()
        r = p.add_run(text)
        set_run_font(r, font, size=size, bold=bold, color=color or RGBColor(0, 0, 0))
        set_paragraph_format(p, before=0, after=after, line=1.15, align=align)
        return p

    add_paragraph(spec["cover"]["kicker"], 10, after=2, color=RGBColor(120, 120, 120))
    add_paragraph(spec["cover"]["status"], 10, after=2, color=RGBColor(120, 120, 120))
    add_paragraph(spec["cover"]["subtitle"], 10, after=2, color=RGBColor(120, 120, 120))
    add_paragraph(spec["cover"]["year"], 10, after=12, color=RGBColor(120, 120, 120))
    add_paragraph("E2EE", 34, bold=False, align=WD_ALIGN_PARAGRAPH.RIGHT, after=0, color=RGBColor(120, 120, 120), font=font_name["bold"])
    add_paragraph(spec["cover"]["title"], 28, bold=True, after=18, font=font_name["bold"])
    add_paragraph(spec["cover"]["summary"], 13, after=18)
    add_paragraph(spec["cover"]["quote"], 20, after=18)
    table = doc.add_table(rows=2, cols=2)
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.autofit = False
    for cell in table.rows[0].cells + table.rows[1].cells:
        set_cell_margins(cell, top=120, bottom=120, start=160, end=160)
        set_cell_border(cell)
        set_cell_shading(cell, "FFFFFF")
        cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
    for idx, (label, value) in enumerate(spec["cover"]["cards"]):
        r = idx // 2
        c = idx % 2
        cell = table.cell(r, c)
        cell.text = ""
        p = cell.paragraphs[0]
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = 1.1
        r1 = p.add_run(label + "\n")
        set_run_font(r1, font_name["body"], size=8, color=RGBColor(120, 120, 120))
        r2 = p.add_run(value)
        set_run_font(r2, font_name["body"], size=11)
    doc.add_paragraph("")
    footer_p = doc.add_paragraph()
    footer_p.add_run(spec["cover"]["footer_left"])
    set_paragraph_format(footer_p, after=0)
    footer_p2 = doc.add_paragraph()
    footer_p2.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    footer_p2.add_run(spec["cover"]["footer_right"])
    set_paragraph_format(footer_p2, after=0)


def add_docx_footer(section, font_name, footer_text):
    footer = section.footer
    p = footer.paragraphs[0] if footer.paragraphs else footer.add_paragraph()
    p.text = ""
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    r = p.add_run(footer_text)
    set_run_font(r, font_name["body"], size=9, color=RGBColor(128, 128, 128))
    p.add_run("\t")
    tabs = p.paragraph_format.tab_stops
    tabs.add_tab_stop(Inches(6.5), alignment=WD_TAB_ALIGNMENT.RIGHT)
    set_page_number(p)


def add_docx_header(section, font_name, title):
    header = section.header
    p = header.paragraphs[0] if header.paragraphs else header.add_paragraph()
    p.text = title
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    r = p.runs[0]
    set_run_font(r, font_name["body"], size=9, color=RGBColor(120, 120, 120))
    pPr = p._p.get_or_add_pPr()
    pBdr = pPr.first_child_found_in("w:pBdr")
    if pBdr is None:
        pBdr = OxmlElement("w:pBdr")
        pPr.append(pBdr)
    bottom = pBdr.find(qn("w:bottom"))
    if bottom is None:
        bottom = OxmlElement("w:bottom")
        pBdr.append(bottom)
    bottom.set(qn("w:val"), "single")
    bottom.set(qn("w:sz"), "8")
    bottom.set(qn("w:space"), "2")
    bottom.set(qn("w:color"), "D0D0D0")


def build_docx(locale: str, output: Path):
    spec = build_zh_hant_locale(LOCALES["zh-Hans"]) if locale == "zh-Hant" else LOCALES[locale]
    font_name = DOCX_FONT_REGISTRY[locale]
    doc = Document()
    section = doc.sections[0]
    section.page_width = Inches(8.5)
    section.page_height = Inches(11.0)
    section.top_margin = Inches(1.0)
    section.bottom_margin = Inches(1.0)
    section.left_margin = Inches(1.0)
    section.right_margin = Inches(1.0)
    section.header_distance = Inches(0.492)
    section.footer_distance = Inches(0.492)
    section.different_first_page_header_footer = True

    style = doc.styles["Normal"]
    style.font.name = font_name["body"]
    style._element.rPr.rFonts.set(qn("w:ascii"), font_name["body"])
    style._element.rPr.rFonts.set(qn("w:hAnsi"), font_name["body"])
    style._element.rPr.rFonts.set(qn("w:eastAsia"), font_name["body"])
    style.font.size = Pt(11)
    style.paragraph_format.space_after = Pt(6)

    add_docx_header(section, font_name, spec["footer"])
    add_docx_footer(section, font_name, spec["footer"])
    add_docx_cover(doc, spec, font_name)
    doc.add_page_break()
    for idx, section_data in enumerate(spec["sections"]):
        docx_section(doc, section_data, font_name)
        if idx < len(spec["sections"]) - 1:
            doc.add_page_break()
    doc.core_properties.title = spec["cover"]["title"]
    doc.core_properties.author = "Codex"
    doc.core_properties.subject = spec["cover"]["summary"]
    output.parent.mkdir(parents=True, exist_ok=True)
    doc.save(output)
    return output


def make_body_run(run, font_name, size=11, bold=False, color=None):
    set_run_font(run, font_name, size=size, bold=bold, color=color or RGBColor(0, 0, 0))


def make_pdf(locale: str, output: Path):
    return build_pdf(locale, output)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--locale", choices=sorted(LOCALES.keys()) + ["zh-Hant"], required=True)
    parser.add_argument("--format", choices=["pdf", "docx"], required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.format == "pdf":
        make_pdf(args.locale, args.output)
    else:
        build_docx(args.locale, args.output)
    print(args.output)


if __name__ == "__main__":
    main()
