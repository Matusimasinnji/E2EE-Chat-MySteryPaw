from __future__ import annotations

import argparse
import html
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, Sequence

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT, TA_CENTER, TA_RIGHT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    HRFlowable,
    ListFlowable,
    ListItem,
    NextPageTemplate,
    PageBreak,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
)
from reportlab.platypus.doctemplate import PageTemplate as _PageTemplate
from reportlab.platypus.flowables import Flowable
from reportlab.platypus.tableofcontents import TableOfContents
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.graphics.shapes import Drawing, Rect, String, Line, Polygon
from reportlab.graphics import renderPDF
from xml.sax.saxutils import escape as xml_escape


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_DEFAULT = ROOT / "apps" / "flutter_app" / "assets" / "about" / "nikua_whitepaper.pdf"

FONT_CN = "SimSun"
FONT_CN_BOLD = "SimHei"
FONT_CN_BOLD_ALT = "SimsunB"
FONT_EN = "Helvetica"
FONT_CODE = "Courier"


def register_fonts() -> None:
    font_map = {
        FONT_CN: r"C:\Windows\Fonts\simsun.ttc",
        FONT_CN_BOLD: r"C:\Windows\Fonts\simhei.ttf",
        FONT_CN_BOLD_ALT: r"C:\Windows\Fonts\simsunb.ttf",
    }
    for name, path in font_map.items():
        pdfmetrics.registerFont(TTFont(name, path))


def code(text: str) -> str:
    return f'<font face="{FONT_CODE}">{xml_escape(text)}</font>'


def para(text: str, style: ParagraphStyle) -> Paragraph:
    return Paragraph(text, style)


class SectionLabel(Flowable):
    def __init__(self, label: str):
        super().__init__()
        self.label = label

    def wrap(self, availWidth, availHeight):
        return 0, 0

    def draw(self):
        self.canv._doc.section_label = self.label


class WhitepaperDocTemplate(BaseDocTemplate):
    def __init__(self, filename: str, **kwargs):
        super().__init__(filename, pagesize=A4, **kwargs)
        self.section_label = ""
        self._setup_frames()

    def _setup_frames(self):
        width, height = A4
        margin_x = 18 * mm
        margin_top = 22 * mm
        margin_bottom = 18 * mm
        frame = Frame(
            margin_x,
            margin_bottom,
            width - 2 * margin_x,
            height - margin_top - margin_bottom,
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
        if not isinstance(flowable, Paragraph):
            return
        style_name = getattr(flowable.style, "name", "")
        text = flowable.getPlainText().strip()
        if not text:
            return
        if style_name == "SectionHeading":
            label = text.split(maxsplit=1)[0]
            self.section_label = label
            self.notify("TOCEntry", (0, text, self.page))
        elif style_name == "SubHeading":
            self.notify("TOCEntry", (1, text, self.page))

    def draw_cover(self, canvas, doc):
        width, height = A4
        canvas.saveState()
        canvas.setFillColor(colors.white)
        canvas.rect(0, 0, width, height, fill=1, stroke=0)

        label_style = self.styles["CoverLabel"]
        small_style = self.styles["CoverSmall"]
        title_style = self.styles["CoverTitle"]
        subtitle_style = self.styles["CoverSubtitle"]
        quote_style = self.styles["CoverQuote"]
        card_label_style = self.styles["CoverCardLabel"]
        card_value_style = self.styles["CoverCardValue"]
        footer_style = self.styles["CoverFooter"]

        def draw_paragraph(text: str, style: ParagraphStyle, x: float, y: float, w: float):
            p = Paragraph(text, style)
            _, h = p.wrap(w, height)
            p.drawOn(canvas, x, y - h)
            return h

        left = 18 * mm
        right = width - 18 * mm
        top = height - 18 * mm
        top_line_y = height - 40 * mm

        draw_paragraph("SECURITY & PRIVACY WHITEPAPER", label_style, left, top - 7 * mm, 120 * mm)
        draw_paragraph("公开版", small_style, left, top - 13 * mm, 40 * mm)
        draw_paragraph("面向用户的安全透明说明", small_style, left, top - 19 * mm, 70 * mm)
        draw_paragraph("2026", small_style, left, top - 25 * mm, 30 * mm)

        e2ee_style = ParagraphStyle(
            "CoverE2EE",
            parent=label_style,
            fontName=FONT_CN_BOLD,
            fontSize=42,
            leading=44,
            alignment=TA_RIGHT,
        )
        draw_paragraph("E2EE", e2ee_style, width - 70 * mm, top - 8 * mm, 52 * mm)

        canvas.setStrokeColor(colors.black)
        canvas.setLineWidth(1.4)
        canvas.line(left, top_line_y, right, top_line_y)

        title_text = "匿爪\nE2EE 聊天白皮书"
        p = Paragraph(title_text, title_style)
        tw, th = p.wrap(150 * mm, 70 * mm)
        p.drawOn(canvas, left, top_line_y - 28 * mm - th)

        subtitle = (
            "本白皮书说明该项目如何在现阶段处理通信内容、设备密钥、附件与本地保护，"
            "并明确哪些风险无法被当前实现单独消除。"
        )
        p = Paragraph(subtitle, subtitle_style)
        sw, sh = p.wrap(135 * mm, 24 * mm)
        p.drawOn(canvas, left, top_line_y - 30 * mm - th - 10 * mm - sh)

        quote_text = (
            "隐私不是功能开关。它应该是系统默认的设计边界。"
        )
        p = Paragraph(quote_text, quote_style)
        qw, qh = p.wrap(140 * mm, 42 * mm)
        p.drawOn(canvas, left, top_line_y - 30 * mm - th - 30 * mm - sh - qh)

        # Info cards.
        cards = [
            ("PROJECT", "匿爪 / E2EE Chat\n端到端加密通信项目"),
            ("STATUS", "开源、实验性、MVP\n技术预览版本"),
            ("AUDIENCE", "极客用户、安全敏感用户\n隐私关注者、研究者"),
            ("PRINCIPLE", "少收集、少暴露、少信任\n可验证、可解释、可回滚"),
        ]
        card_w = 76 * mm
        card_h = 28 * mm
        card_gap_x = 10 * mm
        card_gap_y = 10 * mm
        card_y_top = 72 * mm
        card_x_positions = [left, left + card_w + card_gap_x]
        card_y_positions = [card_y_top + card_h + card_gap_y, card_y_top]
        index = 0
        for row_y in card_y_positions:
            for card_x in card_x_positions:
                label, value = cards[index]
                index += 1
                canvas.setStrokeColor(colors.HexColor("#D8D8D8"))
                canvas.setFillColor(colors.white)
                canvas.rect(card_x, row_y, card_w, card_h, fill=1, stroke=1)
                p = Paragraph(label, card_label_style)
                _, lh = p.wrap(card_w - 8 * mm, 8 * mm)
                p.drawOn(canvas, card_x + 4 * mm, row_y + card_h - 7 * mm - lh)
                p = Paragraph(value.replace("\n", "<br/>"), card_value_style)
                _, vh = p.wrap(card_w - 8 * mm, card_h - 10 * mm)
                p.drawOn(canvas, card_x + 4 * mm, row_y + card_h - 10 * mm - lh - vh)

        canvas.setStrokeColor(colors.HexColor("#E0E0E0"))
        canvas.setLineWidth(0.8)
        canvas.line(left, 14 * mm, right, 14 * mm)
        draw_paragraph("Whitepaper", footer_style, left, 11.5 * mm, 40 * mm)
        draw_paragraph("Security by design, not by promise.", footer_style, width - 66 * mm, 11.5 * mm, 55 * mm)
        canvas.restoreState()

    def draw_body(self, canvas, doc):
        width, height = A4
        canvas.saveState()
        section_label = self.section_label or ""
        top_y = height - 16 * mm
        bottom_y = 13 * mm
        left = 18 * mm
        right = width - 18 * mm

        footer_style = ParagraphStyle(
            "BodyFooter",
            parent=self.styles["BodyCaption"],
            fontName=FONT_CN,
            fontSize=9,
            leading=11,
            textColor=colors.HexColor("#808080"),
            alignment=TA_LEFT,
        )

        canvas.setStrokeColor(colors.black)
        canvas.setLineWidth(1.0)
        canvas.line(left, top_y - 6 * mm, right, top_y - 6 * mm)
        canvas.setFont(FONT_EN, 9)
        canvas.setFillColor(colors.HexColor("#808080"))
        if section_label:
            canvas.drawString(left, top_y, section_label)
        canvas.drawRightString(right, bottom_y, str(canvas.getPageNumber()))
        footer = Paragraph("匿爪 E2EE 白皮书", footer_style)
        _, fh = footer.wrap(60 * mm, 8 * mm)
        footer.drawOn(canvas, left, bottom_y - 1 * mm - (fh - 8 * mm))
        canvas.setStrokeColor(colors.HexColor("#E0E0E0"))
        canvas.setLineWidth(0.8)
        canvas.line(left, 9 * mm, right, 9 * mm)
        canvas.restoreState()


def build_styles():
    styles = getSampleStyleSheet()
    styles.add(
        ParagraphStyle(
            name="CoverLabel",
            parent=styles["Normal"],
            fontName=FONT_EN,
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
            fontName=FONT_CN,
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
            fontName=FONT_CN_BOLD,
            fontSize=33,
            leading=34,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverSubtitle",
            parent=styles["Normal"],
            fontName=FONT_CN,
            fontSize=14,
            leading=21,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverQuote",
            parent=styles["Normal"],
            fontName=FONT_CN,
            fontSize=22,
            leading=28,
            textColor=colors.black,
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="CoverCardLabel",
            parent=styles["Normal"],
            fontName=FONT_EN,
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
            fontName=FONT_CN,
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
            fontName=FONT_CN,
            fontSize=9,
            leading=11,
            textColor=colors.HexColor("#808080"),
            alignment=TA_LEFT,
        )
    )
    styles.add(
        ParagraphStyle(
            name="TOCHeading",
            parent=styles["Normal"],
            fontName=FONT_CN_BOLD,
            fontSize=24,
            leading=30,
            textColor=colors.black,
            alignment=TA_LEFT,
            spaceAfter=4,
        )
    )
    styles.add(
        ParagraphStyle(
            name="SectionHeading",
            parent=styles["Normal"],
            fontName=FONT_CN_BOLD,
            fontSize=22,
            leading=26,
            textColor=colors.black,
            alignment=TA_LEFT,
            spaceBefore=0,
            spaceAfter=4,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="SubHeading",
            parent=styles["Normal"],
            fontName=FONT_CN_BOLD,
            fontSize=13,
            leading=17,
            textColor=colors.black,
            alignment=TA_LEFT,
            spaceBefore=4,
            spaceAfter=2,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="BodyCN",
            parent=styles["Normal"],
            fontName=FONT_CN,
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
            name="BodyMuted",
            parent=styles["Normal"],
            fontName=FONT_CN,
            fontSize=9.8,
            leading=15,
            textColor=colors.HexColor("#555555"),
            alignment=TA_LEFT,
            spaceAfter=4,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="BodyCaption",
            parent=styles["Normal"],
            fontName=FONT_CN,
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
            name="TableHeader",
            parent=styles["Normal"],
            fontName=FONT_CN_BOLD,
            fontSize=9.5,
            leading=11,
            textColor=colors.black,
            alignment=TA_LEFT,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="TableCell",
            parent=styles["Normal"],
            fontName=FONT_CN,
            fontSize=8.8,
            leading=12,
            textColor=colors.black,
            alignment=TA_LEFT,
            wordWrap="CJK",
        )
    )
    styles.add(
        ParagraphStyle(
            name="Callout",
            parent=styles["Normal"],
            fontName=FONT_CN,
            fontSize=11,
            leading=16,
            textColor=colors.black,
            alignment=TA_LEFT,
            wordWrap="CJK",
        )
    )
    return styles


def make_bullets(items: Sequence[str], style: ParagraphStyle, bullet_char: str = "•") -> ListFlowable:
    return ListFlowable(
        [ListItem(Paragraph(xml_escape(item), style)) for item in items],
        bulletType="bullet",
        start=bullet_char,
        leftIndent=12,
        bulletFontName=FONT_CN_BOLD,
        bulletFontSize=10,
        bulletOffsetY=1,
    )


def make_numbered(items: Sequence[str], style: ParagraphStyle) -> ListFlowable:
    return ListFlowable(
        [ListItem(Paragraph(xml_escape(item), style)) for item in items],
        bulletType="1",
        leftIndent=12,
        bulletFontName=FONT_CN_BOLD,
        bulletFontSize=9.5,
        bulletOffsetY=1,
    )


def make_callout(text: str, styles, width: float = 170 * mm, fill: str = "#F5F5F5") -> Table:
    p = Paragraph(xml_escape(text), styles["Callout"])
    tbl = Table([[p]], colWidths=[width])
    tbl.setStyle(
        [
            ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor(fill)),
            ("BOX", (0, 0), (-1, -1), 0.8, colors.HexColor("#B8B8B8")),
            ("LEFTPADDING", (0, 0), (-1, -1), 10),
            ("RIGHTPADDING", (0, 0), (-1, -1), 10),
            ("TOPPADDING", (0, 0), (-1, -1), 8),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
        ]
    )
    return tbl


def make_table(rows: Sequence[Sequence[str]], styles, col_widths: Sequence[float]) -> Table:
    data = []
    for r_idx, row in enumerate(rows):
        row_cells = []
        for c_idx, cell in enumerate(row):
            style = styles["TableHeader"] if r_idx == 0 else styles["TableCell"]
            row_cells.append(Paragraph(xml_escape(cell).replace("\n", "<br/>"), style))
        data.append(row_cells)
    tbl = Table(data, colWidths=list(col_widths), repeatRows=1)
    tbl.setStyle(
        [
            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#EFEFEF")),
            ("TEXTCOLOR", (0, 0), (-1, 0), colors.black),
            ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#D2D2D2")),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
            ("LEFTPADDING", (0, 0), (-1, -1), 6),
            ("RIGHTPADDING", (0, 0), (-1, -1), 6),
            ("TOPPADDING", (0, 0), (-1, -1), 5),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ]
    )
    return tbl


def make_card_grid(cards: Sequence[tuple[str, str]], styles, width: float = 170 * mm) -> Table:
    col_w = width / 2 - 3 * mm
    rows = []
    for row_idx in range(0, len(cards), 2):
        row = []
        for col_idx in range(2):
            if row_idx + col_idx >= len(cards):
                row.append("")
                continue
            title, body = cards[row_idx + col_idx]
            cell = Paragraph(
                f'<font face="{FONT_EN}" size="8" color="#666666">{xml_escape(title)}</font><br/><br/>'
                f'<font face="{FONT_CN_BOLD}" size="11">{xml_escape(body).replace(chr(10), "<br/>")}</font>',
                styles["BodyCN"],
            )
            row.append(cell)
        rows.append(row)
    tbl = Table(rows, colWidths=[col_w, col_w], hAlign="LEFT")
    tbl.setStyle(
        [
            ("BACKGROUND", (0, 0), (-1, -1), colors.white),
            ("BOX", (0, 0), (-1, -1), 0.6, colors.HexColor("#D5D5D5")),
            ("INNERGRID", (0, 0), (-1, -1), 0.6, colors.HexColor("#D5D5D5")),
            ("LEFTPADDING", (0, 0), (-1, -1), 10),
            ("RIGHTPADDING", (0, 0), (-1, -1), 10),
            ("TOPPADDING", (0, 0), (-1, -1), 10),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 10),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ]
    )
    return tbl


def architecture_diagram(width: float = 170 * mm, height: float = 70 * mm) -> Drawing:
    d = Drawing(width, height)
    d.add(Rect(0, 0, width, height, fillColor=colors.white, strokeColor=colors.HexColor("#D0D0D0")))

    def box(x, y, w, h, fill, title, lines):
        d.add(Rect(x, y, w, h, rx=8, ry=8, fillColor=colors.HexColor(fill), strokeColor=colors.HexColor("#7A7A7A")))
        d.add(String(x + 8, y + h - 16, title, fontName=FONT_CN_BOLD, fontSize=11, fillColor=colors.black))
        for idx, line in enumerate(lines):
            d.add(String(x + 8, y + h - 32 - idx * 11, line, fontName=FONT_CN, fontSize=8.5, fillColor=colors.HexColor("#222222")))

    def arrow(x1, y1, x2, y2):
        d.add(Line(x1, y1, x2, y2, strokeColor=colors.black, strokeWidth=1.1))
        # simple arrow head
        if x2 > x1:
            head = Polygon(points=[x2, y2, x2 - 5, y2 + 3, x2 - 5, y2 - 3], fillColor=colors.black, strokeColor=colors.black)
        else:
            head = Polygon(points=[x2, y2, x2 + 5, y2 + 3, x2 + 5, y2 - 3], fillColor=colors.black, strokeColor=colors.black)
        d.add(head)

    box(10, 38, 44, 20, "#F3F3F3", "Flutter Client", ["UI、同步、加密", "安全存储、通知"])
    box(62, 38, 44, 20, "#F3F3F3", "Cloudflare Worker", ["Hono、Zod、", "JWT? no, HttpOnly Cookie"])
    box(114, 52, 46, 18, "#F3F3F3", "D1", ["用户、会话、消息", "群组、事件、设置"])
    box(114, 28, 46, 18, "#F3F3F3", "R2 / DO", ["附件对象、房间协调", "WebSocket 事件广播"])

    arrow(54, 48, 62, 48)
    arrow(106, 48, 114, 48)
    arrow(106, 44, 114, 36)
    return d


def data_flow_diagram(width: float = 170 * mm, height: float = 62 * mm) -> Drawing:
    d = Drawing(width, height)
    d.add(Rect(0, 0, width, height, fillColor=colors.white, strokeColor=colors.HexColor("#D0D0D0")))

    def box(x, y, w, h, title, lines):
        d.add(Rect(x, y, w, h, rx=8, ry=8, fillColor=colors.HexColor("#F6F6F6"), strokeColor=colors.HexColor("#8A8A8A")))
        d.add(String(x + 8, y + h - 16, title, fontName=FONT_CN_BOLD, fontSize=10.5, fillColor=colors.black))
        for idx, line in enumerate(lines):
            d.add(String(x + 8, y + h - 30 - idx * 10, line, fontName=FONT_CN, fontSize=8.2, fillColor=colors.HexColor("#222222")))

    def arrow(x1, y1, x2, y2):
        d.add(Line(x1, y1, x2, y2, strokeColor=colors.black, strokeWidth=1))
        d.add(Polygon(points=[x2, y2, x2 - 4, y2 + 2.5, x2 - 4, y2 - 2.5], fillColor=colors.black, strokeColor=colors.black))

    box(8, 34, 46, 18, "发送", ["本地生成密钥", "X25519 + HKDF", "ChaCha20-Poly1305"])
    box(62, 34, 46, 18, "服务端", ["只保存密文", "元数据、事件", "预签名 URL"])
    box(116, 34, 46, 18, "接收", ["轮询 / WebSocket", "本地私钥解密", "失败即失败闭合"])
    arrow(54, 43, 62, 43)
    arrow(108, 43, 116, 43)
    return d


def add_paragraphs(story, style, paragraphs: Sequence[str]):
    for text in paragraphs:
        story.append(Paragraph(xml_escape(text).replace("\n", "<br/>"), style))
        story.append(Spacer(1, 2 * mm))


def add_block(story, block, styles):
    kind = block["type"]
    if kind == "paragraph":
        story.append(Paragraph(xml_escape(block["text"]).replace("\n", "<br/>"), styles[block.get("style", "BodyCN")]))
        story.append(Spacer(1, 2 * mm))
    elif kind == "callout":
        story.append(make_callout(block["text"], styles, width=block.get("width", 170 * mm), fill=block.get("fill", "#F5F5F5")))
        story.append(Spacer(1, 3 * mm))
    elif kind == "bullets":
        story.append(make_bullets(block["items"], styles[block.get("style", "BodyCN")]))
        story.append(Spacer(1, 2 * mm))
    elif kind == "numbered":
        story.append(make_numbered(block["items"], styles[block.get("style", "BodyCN")]))
        story.append(Spacer(1, 2 * mm))
    elif kind == "table":
        story.append(make_table(block["rows"], styles, block["widths"]))
        story.append(Spacer(1, 3 * mm))
    elif kind == "card_grid":
        story.append(make_card_grid(block["cards"], styles))
        story.append(Spacer(1, 3 * mm))
    elif kind == "diagram":
        story.append(block["drawing"])
        story.append(Spacer(1, 3 * mm))
        if block.get("caption"):
            story.append(Paragraph(xml_escape(block["caption"]), styles["BodyCaption"]))
            story.append(Spacer(1, 2 * mm))
    elif kind == "subtitle":
        story.append(Paragraph(xml_escape(block["text"]), styles["BodyMuted"]))
        story.append(Spacer(1, 2 * mm))
    elif kind == "subheading":
        story.append(Paragraph(xml_escape(block["text"]), styles["SubHeading"]))
        story.append(Spacer(1, 1.5 * mm))
    elif kind == "spacer":
        story.append(Spacer(1, block.get("height", 4) * mm))
    else:
        raise ValueError(f"Unknown block type: {kind}")


def section_heading(label: str, title: str, styles) -> Paragraph:
    return Paragraph(xml_escape(f"{label} {title}"), styles["SectionHeading"])


def build_story(styles) -> list:
    story: list = []

    # Cover page.
    story.append(Spacer(1, 1 * mm))
    story.append(SectionLabel("00"))
    story.append(NextPageTemplate("Body"))
    story.append(PageBreak())

    # Abstract page.
    story.append(section_heading("00", "摘要", styles))
    add_paragraphs(
        story,
        styles["BodyCN"],
        [
            "这份白皮书面向普通用户、技术读者和安全敏感用户，目的不是推销“绝对安全”，而是把当前产品到底做了什么、由谁负责什么、服务器能看到什么、以及哪些风险仍然存在，尽可能讲清楚。",
            "匿爪（E2EE Chat）是一个开源、实验性、MVP / 技术预览版本的端到端加密聊天项目。它支持 Android、iOS 和 Web，前端采用 Flutter，后端采用 Cloudflare Workers、D1、R2 与 Durable Objects。",
            "本项目当前实现了账号与设备管理、联系人搜索、1:1 与群组聊天、消息轮询同步、附件预签名上传/下载、临时房间、应用锁、截图与录屏防护、通知隐私控制、密钥备份、公钥包导入导出、邮箱模式、OTA 更新与多语言界面等能力，但这些能力应被理解为 MVP 级实现，而不是生产级保密通信承诺。",
        ],
    )
    story.append(make_callout(
        "核心边界：服务端只保存加密后消息、必要的元数据和对象存储引用，不应接收、保存或打印明文消息、用户私钥、共享秘密或密钥备份原文。",
        styles,
    ))
    story.append(make_card_grid(
        [
            ("READ ME FIRST", "这是开源项目，不是商业 SLA 产品"),
            ("SAFETY", "当前实现不是 Signal、Double Ratchet、X3DH 或 MLS"),
            ("SERVER", "只做投递、协调、存储密文，不做明文阅读"),
            ("USER", "使用前请先理解本白皮书的边界与限制"),
        ],
        styles,
    ))
    story.append(SectionLabel("TOC"))
    story.append(PageBreak())

    # TOC page.
    story.append(Paragraph("TOC 目录", styles["TOCHeading"]))
    story.append(
        Paragraph(
            "本目录按用户关心的问题组织，而不是按代码目录组织。",
            styles["BodyMuted"],
        )
    )
    toc = TableOfContents()
    toc.levelStyles = [
        ParagraphStyle(
            name="TOCLevel0",
            fontName=FONT_CN_BOLD,
            fontSize=11,
            leading=14,
            leftIndent=0,
            firstLineIndent=0,
            spaceBefore=2,
            textColor=colors.black,
        ),
        ParagraphStyle(
            name="TOCLevel1",
            fontName=FONT_CN,
            fontSize=9.5,
            leading=12,
            leftIndent=14,
            firstLineIndent=0,
            spaceBefore=1,
            textColor=colors.HexColor("#444444"),
        ),
    ]
    story.append(Spacer(1, 4 * mm))
    story.append(toc)
    story.append(SectionLabel("1"))
    story.append(PageBreak())

    sections = [
        {
            "label": "1",
            "title": "项目定位与发布边界",
            "blocks": [
                {"type": "subtitle", "text": "开源、实验性、MVP / 技术预览，不应被理解为生产级保密通信系统。"},
                {"type": "paragraph", "text": "匿爪的定位非常明确：它是一个面向全球开源社区的端到端加密聊天项目原型，目标是把“默认加密、默认最小暴露、默认本地保护”做成可运行的产品体验，而不是先做一个复杂但难以解释的封闭系统。"},
                {"type": "paragraph", "text": "它面向的是愿意理解系统边界、愿意自己验证安全状态的技术用户，而不是以“合规交付、法务保全、审计留痕、企业级连续性承诺”为主要诉求的机构用户。当前版本不应被用于高风险通信、生产级保密通信、商业合规通信、医疗、法律、金融、政务或其他对稳定性、可用性和取证要求极高的场景。"},
                {"type": "callout", "text": "项目目标不是让用户“盲目信任平台”，而是让平台在架构上尽量没有能力读取用户核心明文内容。"},
                {"type": "table", "widths": [45 * mm, 55 * mm, 70 * mm], "rows": [
                    ["维度", "当前描述", "白皮书口径"],
                    ["项目形态", "开源软件", "代码公开不等于生产保证，也不等于对 fork 或第三方服务器背书"],
                    ["技术阶段", "实验性 MVP", "功能可用，但边界、性能和安全能力仍在演进"],
                    ["服务承诺", "无 SLA / 无强可用承诺", "不承诺地区可访问性、稳定性、适配性或官方支持时限"],
                ]},
            ],
        },
        {
            "label": "2",
            "title": "产品能力总览",
            "blocks": [
                {"type": "paragraph", "text": "从用户视角看，匿爪已经不是一个单纯的“聊天界面”，而是一套围绕身份、设备、会话、附件、通知、备份和本地隐私保护拼出来的最小闭环。下面的表格把当前已实现或已预留的能力按业务层级拆开。"},
                {"type": "table", "widths": [28 * mm, 42 * mm, 45 * mm, 50 * mm], "rows": [
                    ["能力域", "主要功能", "实现状态", "备注"],
                    ["账号与认证", "注册、登录、访客、登出、修改邮箱/密码、HttpOnly 会话 Cookie", "已实现", "Web 不使用 localStorage 保存 token"],
                    ["设备与密钥", "设备注册、设备公钥上传、设备密钥版本、密钥备份、二维码导入导出", "已实现", "支持多密钥记录与本地 keyring"],
                    ["联系人与搜索", "按 contact code / email 解析用户、联系人本地保存、备注与阻止", "已实现", "生产响应默认更偏向 contact code"],
                    ["聊天与群组", "1:1 聊天、群聊、群组密钥版本、成员增减、所有权转移、消息撤回", "已实现", "保留历史是显式策略，不是默认赠送"],
                    ["临时房间", "10 位房间码、30 分钟有效、人数上限", "已实现", "面向临时协作场景"],
                    ["附件", "预签名上传/下载、R2 对象存储、客户端附件加密", "已实现", "服务端只见对象键与元数据"],
                    ["同步与通知", "轮询同步、通知透传、前后台同步策略", "已实现", "不是完整 push 方案"],
                    ["隐私与防窥", "应用锁、截图/录屏检测、屏幕模糊、通知隐私模式", "已实现", "原生安全屏幕仅在 iOS/Android 生效"],
                    ["扩展模式", "邮箱模式、OTA 更新、多语言、相关文档", "已实现", "属于增强体验和分发能力"],
                ]},
                {"type": "callout", "text": "请把这张表理解为“软件已做到什么”，而不是“软件已经达到什么安全等级”。"},
            ],
        },
        {
            "label": "3",
            "title": "系统架构与部署边界",
            "blocks": [
                {"type": "paragraph", "text": "系统分为前端 Flutter 客户端、Cloudflare Worker 后端、D1 数据库、R2 对象存储和 Durable Objects 房间协调层五个核心面。客户端负责 UI、同步策略、设备密钥、本地缓存和大部分加密动作；Worker 负责认证、校验、密文存储、成员管理和对象签名 URL；D1 保存关系型元数据；R2 保存附件密文；Durable Objects 只做房间级协调，不承担全局在线状态。"},
                {"type": "diagram", "drawing": architecture_diagram(), "caption": "图 1  运行时架构概览。可见的重点不是“所有东西都在线”，而是“每一层只拿到它必须拿到的最小信息”。"},
                {"type": "paragraph", "text": "Web、Android、iOS 三个平台共享同一套业务后端，但平台细节并不对称：Web 使用 Cookie 与浏览器网络栈，原生端使用安全存储、通知、本机文件访问和屏幕保护能力。因而白皮书不能把三个平台一概而论为同一“安全姿势”，只能说它们共享同一产品逻辑。"},
                {"type": "table", "widths": [40 * mm, 70 * mm, 50 * mm], "rows": [
                    ["层", "实现内容", "边界说明"],
                    ["Flutter 客户端", "路由、状态管理、加密、通知、应用锁、UI", "负责本地体验与加密前处理，不等于可信执行环境"],
                    ["Worker", "Hono 路由、Zod 验证、认证、会话、群组与附件元数据", "不接收明文，也不应保存私钥或共享秘密"],
                    ["D1", "用户、会话、设备、对话、消息、附件、群组版本与事件", "只保存结构化元数据与密文指针"],
                    ["R2", "附件对象", "默认私有，按预签名 URL 访问"],
                    ["Durable Objects", "房间 WebSocket 升级、事件广播、断连协调", "是协调层，不是全局在线状态系统"],
                ]},
            ],
        },
        {
            "label": "4",
            "title": "后端实现：认证、路由、校验与存储",
            "blocks": [
                {"type": "paragraph", "text": "后端以 `apps/worker/src/app.ts` 为入口，Hono 应用挂载了请求 ID、CORS、安全响应头、请求体大小限制、CSRF 保护和会话认证等中间件。所有公开输入都先过 Zod schema，再进入业务逻辑；所有 SQL 查询都走参数化预编译，避免把用户输入直接拼接进 SQL。"},
                {"type": "callout", "text": "Worker 的一条核心原则是：能验证的先验证，能拒绝的先拒绝，绝不把不可信输入直接推进数据库或对象存储。"},
                {"type": "table", "widths": [34 * mm, 58 * mm, 68 * mm], "rows": [
                    ["中间件", "作用", "实现意义"],
                    ["request-id", "为每个请求生成追踪 ID", "便于错误关联与排障，响应也返回 requestId"],
                    ["cors", "基于白名单的 Origin 允许策略", "允许同源与环境变量白名单，不做无边界放行"],
                    ["security-headers", "nosniff、no-referrer、permissions-policy、CORP", "减小浏览器侧信息暴露面"],
                    ["rate-limit", "体积限制和敏感路径固定窗口限流", "防止注册、登录和 prekey 消耗被刷爆"],
                    ["csrf", "根据 Origin / Sec-Fetch-Site 判定跨站请求", "Cookie 会话不等于自动安全"],
                    ["auth", "HttpOnly Cookie 会话校验，兼容 Bearer token 回退", "Web 不存 token 到 localStorage"],
                ]},
                {"type": "table", "widths": [42 * mm, 126 * mm], "rows": [
                    ["核心路由", "说明"],
                    [code("/auth"), "注册、登录、访客、登出、会话管理"],
                    [code("/me"), "个人资料、邮箱、密码、设备、设备密钥上传"],
                    [code("/users /devices /keys"), "用户解析、设备列表、prekey、设备密钥包"],
                    [code("/conversations"), "对话、成员、密钥版本、临时房间、截图保护、事件日志"],
                    [code("/messages"), "加密消息发送、消息列表、撤回"],
                    [code("/attachments"), "R2 预签名上传/下载、附件完成确认"],
                    [code("/sync"), "增量轮询同步"],
                    [code("/ws"), "WebSocket 到 Durable Object 的房间升级"],
                ]},
                {"type": "paragraph", "text": "后端存储层由 D1 SQLite 承担。核心表包括 users、sessions、devices、identity_keys、prekeys、device_keys、conversations、conversation_members、messages、attachments，以及 group/temporary room 扩展表。日志采用结构化 JSON 输出，并刻意避开敏感数据字段。"},
            ],
        },
        {
            "label": "5",
            "title": "Flutter 客户端：路由、状态与用户体验",
            "blocks": [
                {"type": "paragraph", "text": "Flutter 客户端是产品体验的中心。它使用 Riverpod 管状态、go_router 管路由、Dio 管网络、flutter_secure_storage 管敏感数据，并以 Material 3 主题构建跨平台外观。应用启动时会尝试恢复会话、恢复 API 基地址、恢复本地密钥状态和同步策略，然后决定跳转到聊天、登录还是引导页。"},
                {"type": "table", "widths": [38 * mm, 54 * mm, 72 * mm], "rows": [
                    ["模块", "能力", "用户可感知结果"],
                    ["路由层", "聊天、联系人、邮箱、我的、设置、更新、设备密钥、应用锁、验证码扫描", "一个 App 内覆盖多个工作流"],
                    ["状态层", "会话、语言、主题、同步、隐私、应用锁", "设置能跨页面生效并持久化"],
                    ["网络层", "Cookie 存储、平台适配、API 响应封装", "Web / 原生的网络行为不同但一致性尽量可控"],
                    ["本地存储", "安全密钥、联系人、缓存、同步设置", "敏感数据尽量不落到明文文件系统"],
                ]},
                {"type": "paragraph", "text": "路由结构分成聊天、联系人、邮箱和我的四个主分支，并额外挂出设置、通知设置、设备密钥、截图二维码扫描、应用锁和更新页。也就是说，匿爪不是只有“发消息”这一条线，而是把账号管理、密钥管理、隐私设置和分发更新都纳入了主产品。"},
                {"type": "paragraph", "text": "主题不是标准默认蓝色模板，而是偏中性、低刺激的黑白灰配色。这一点与白皮书的视觉语言一致：不做花哨科技感包装，而是尽量让用户把注意力放在边界与操作上。"},
            ],
        },
        {
            "label": "6",
            "title": "身份、设备与密钥管理",
            "blocks": [
                {"type": "paragraph", "text": "客户端在本地生成 Ed25519 身份签名密钥和 X25519 加密密钥，并将私钥保存在安全存储中。服务端保存的是设备公钥历史、活跃标记和必要的签名信息，而不是用户私钥。设备密钥会被写入带前缀的 keyring 结构，支持多版本并保留旧版本以便继续解密历史消息。"},
                {"type": "callout", "text": "设备公钥可以公开，但私钥不能出设备。备份文件可以被导出，但必须经过用户口令再次加密。"},
                {"type": "table", "widths": [40 * mm, 52 * mm, 70 * mm], "rows": [
                    ["能力", "实现", "安全意义"],
                    ["设备密钥生成", "本地生成 Ed25519 + X25519 密钥对", "身份签名与消息加密职责分离"],
                    ["设备密钥上传", "POST /me/device-keys，附带 keySignature", "让服务端知道这个公钥确实来自该本地 keyring"],
                    ["安全码 / QR", "生成双人安全码和可签名 QR 描述", "给用户一个轻量级的人工验证工具"],
                    ["密钥备份", "PBKDF2-HMAC-SHA256 + AES-256-GCM", "把本地 keyring 以二次加密形式导出"],
                    ["多设备保留", "同一账号可保存多个 keyId", "旧消息不必因为新设备加入而立刻失效"],
                ]},
                {"type": "paragraph", "text": "安全码并不是“魔法验证”。它只是让双方可以把身份指纹、设备指纹和签名关系做一次可读、可比对的人工确认。它能提高信任建立的可解释性，但不能替代完整的安全通信生态或第三方审计。"},
            ],
        },
        {
            "label": "7",
            "title": "消息、群组、同步与附件",
            "blocks": [
                {"type": "paragraph", "text": "一对一消息采用 X25519 ECDH 派生共享秘密，再经 HKDF-SHA256 派生消息密钥，最后用 ChaCha20-Poly1305 对正文加密。消息头部会放入 AAD，服务端保存 ciphertext、nonce 和 headerJson，但不会得到明文。客户端解密失败时会明确显示“消息无法解密”，而不是把损坏数据伪装成内容。"},
                {"type": "paragraph", "text": "群聊不是把所有人塞进同一个长久不变的密钥里，而是使用群组密钥版本和成员设备信封来做管理。成员增减、所有权转移、退出保留历史、截图保护开启/关闭等操作都会产生事件和密钥轮换痕迹。这样做的目的是把“谁在什么版本上能看到什么”说清楚。"},
                {"type": "diagram", "drawing": data_flow_diagram(), "caption": "图 2  消息投递与解密流。服务器只处理密文投递，客户端负责最终解密和失败闭合。"},
                {"type": "table", "widths": [39 * mm, 52 * mm, 70 * mm], "rows": [
                    ["场景", "流程", "说明"],
                    ["1:1 消息", "发送方加密 -> Worker 保存密文 -> 接收方轮询/通知取回 -> 本地解密", "服务端不看正文"],
                    ["群聊", "群组密钥版本 -> 每设备信封 -> 成员本地解封 -> 群消息加密", "成员变化触发轮换"],
                    ["附件", "客户端加密 -> R2 预签名上传 -> 完成确认 -> 下载后本地解密", "对象存储只见密文对象"],
                    ["同步", "轮询 /sync 获取对话、消息、事件增量", "WebSocket 只是协调补充，不是完整实时协议"],
                ]},
                {"type": "paragraph", "text": "附件加密在客户端完成，服务端通过预签名 URL 只负责把对象放进 R2。消息同步现在以轮询为主，间隔可在 5、10、30、60 秒及关闭之间切换；应用在前后台切换时会调整同步节奏。"},
            ],
        },
        {
            "label": "8",
            "title": "隐私保护、应用锁与本地安全",
            "blocks": [
                {"type": "paragraph", "text": "匿爪的本地安全不是单一开关，而是一组叠层防护：应用锁、屏幕防窥、截图/录屏感知、通知隐私模式、对话级 privacy blur、以及安全存储中的会话和密钥缓存。用户可以把这些开关分别作用到全局或单个对话。"},
                {"type": "callout", "text": "应用在后台时可自动模糊遮罩，返回前台后按配置恢复；当系统检测到截图或屏幕录制时，也会触发本地遮罩，并尽力向会话发送截图通知事件。"},
                {"type": "table", "widths": [42 * mm, 56 * mm, 63 * mm], "rows": [
                    ["机制", "实现", "说明"],
                    ["应用锁", "PIN、图案、密码、生物识别、危机密码、失败擦除", "用于防止他人拿到设备后的随手访问"],
                    ["屏幕安全", "原生 secure screen + Flutter 遮罩", "iOS / Android 可用，Web 端依赖浏览器环境"],
                    ["截图与录屏", "系统事件监听 + 事件广播", "检测到后可记录并通知会话"],
                    ["通知隐私", "隐藏全部 / 只显示会话 / 显示预览 / 自定义内容", "避免锁屏暴露正文"],
                    ["对话本地设置", "备注、置顶、是否自动解密、是否保留明文缓存等", "每个用户独立存储"],
                ]},
                {"type": "paragraph", "text": "本地消息缓存、附件缓存和部分设置缓存尽量走安全存储或受控缓存路径，而不是简单把敏感内容写进明文数据库。与此同时，代码里也明确保留了现实边界：某些缓存实现仍然偏轻量，不能被描述成“已完成的企业级存储子系统”。"},
            ],
        },
        {
            "label": "9",
            "title": "邮箱模式、更新与多语言",
            "blocks": [
                {"type": "paragraph", "text": "邮箱模式不是普通聊天的别名，而是一个独立的“加密包 + 邮件传输”辅助通道。客户端可以把公钥包导出为二维码或文件，把加密消息包装成 .e2eepkg 附件，然后通过 SMTP/IMAP 直接投递与拉取。这个模式主要存在于原生端，Web 端不支持直接 SMTP/IMAP 连接。"},
                {"type": "table", "widths": [42 * mm, 56 * mm, 63 * mm], "rows": [
                    ["邮箱模式能力", "实现", "说明"],
                    ["公钥包导入导出", "粘贴、文件、二维码、分享", "便于离线配对或跨通道分发"],
                    ["邮件发送/接收", "直接 SMTP / IMAP 会话", "以原生端为主，Web 不支持直接连线"],
                    ["加密包格式", "v4 采用 X25519 + HKDF + ChaCha20-Poly1305", "内层消息和外层包都带签名/哈希字段"],
                    ["收件箱轮询", "定时拉取最近邮件", "用于显示经邮件传递的加密包消息"],
                ]},
                {"type": "paragraph", "text": "更新能力则采用 manifest 拉取、APK 下载、缓存保存和手动安装的方式实现。它不是一个云端商店式分发系统，而是面向实验项目的轻量 OTA 管道。多语言支持目前包含简体中文、繁体中文、英文和日文四个语系，说明这是一款面向更广泛社区的公开项目，而不是只面向单一地区的封闭产品。"},
            ],
        },
        {
            "label": "10",
            "title": "数据模型与接口概览",
            "blocks": [
                {"type": "paragraph", "text": "数据模型集中在 D1 SQLite 中，通过多次迁移逐步扩展。除了初始的用户、会话、设备、消息和附件表之外，后续迁移又加入了联系码、群组密钥版本、事件日志、临时房间、退出保留历史、截图保护和截图保护禁用审批等结构。"},
                {"type": "table", "widths": [40 * mm, 52 * mm, 68 * mm], "rows": [
                    ["表 / 结构", "用途", "说明"],
                    ["users / sessions", "账号与会话", "邮箱、显示名、联系码、访客标识、会话哈希"],
                    ["devices / device_keys / identity_keys", "设备与密钥历史", "保存设备公钥和活跃版本，不保存私钥"],
                    ["prekeys", "一次性 prekey", "用于接收方设备初始化握手"],
                    ["conversations / conversation_members", "对话与成员", "支持 direct、group、temporary、retain history"],
                    ["conversation_key_versions / envelopes / events", "群组密钥版本与审计事件", "把轮换过程显式化"],
                    ["messages", "密文消息", "含 header_json、nonce、ciphertext、key_version"],
                    ["attachments", "附件元数据", "保存 R2 object key 与哈希"],
                    ["temporary_rooms", "临时房间", "房间码哈希、关闭时间、人数上限"],
                    ["screenshot_disable_approvals", "截图保护关闭审批", "direct 会话中的双向协商记录"],
                ]},
                {"type": "paragraph", "text": "响应格式统一为 { ok, data, error }，错误对象携带 code、message 与 requestId。公开接口包括注册、登录、访客、logout、/me、/users/resolve、/devices、/keys/prekeys、/conversations、/messages、/attachments、/sync 和 /ws。这里最值得强调的不是“接口多”，而是每个接口都只暴露它需要暴露的最小元数据。"},
                {"type": "callout", "text": "服务端可以看到账号 ID、设备 ID、设备公钥、会话与消息元数据、附件对象键、时间戳和有限风控信息，但不应看到明文消息、用户私钥、共享秘密或备份口令。"},
            ],
        },
        {
            "label": "11",
            "title": "当前限制与已知缺口",
            "blocks": [
                {"type": "paragraph", "text": "这部分必须写得比营销文案更直接。匿爪不是 Signal、不是 Double Ratchet、不是 X3DH、不是 MLS，也没有完整的前向安全、自动密钥轮换、后量子迁移或全量审计证明。它只是一套目前能运行、能解释、能逐步迭代的 E2EE MVP。"},
                {"type": "numbered", "items": [
                    "如果用户删除了旧私钥，旧消息可能无法再解密。",
                    "WebSocket 房间目前更像事件通知与协调层，而不是完整实时消息协议。",
                    "部分本地缓存仍然是轻量实现，不能被写成“成熟的企业级离线存储系统”。",
                    "邮箱模式依赖外部 SMTP / IMAP 与邮件环境，Web 端无法直接承担这一链路。",
                    "安全码与 QR 只是信任辅助工具，不是绝对防伪凭证。",
                ]},
                {"type": "paragraph", "text": "安全态度上，最重要的不是把缺口藏起来，而是把缺口说清楚：哪里是可用的，哪里是未来工作，哪里不能被宣传成已经完成。这样做会让产品看起来不那么“全能”，但这正是白皮书应该承担的责任。"},
            ],
        },
        {
            "label": "12",
            "title": "开源、贡献与第三方边界",
            "blocks": [
                {"type": "paragraph", "text": "代码以开源方式发布，但开源不代表项目方为所有 fork、镜像、第三方构建或第三方服务器背书。贡献者提交代码也不代表自动承担运营责任。项目方可根据安全、质量、架构一致性和发布策略拒绝、回滚、修改或移除任何贡献。"},
                {"type": "table", "widths": [44 * mm, 54 * mm, 62 * mm], "rows": [
                    ["边界项", "声明", "用户应理解"],
                    ["fork / mirror", "不是官方服务", "名称、图标、域名或包名不得误导用户"],
                    ["第三方构建", "不是官方发布物", "不保证安全性、可用性、连续性或兼容性"],
                    ["第三方服务器", "不受项目方运营", "数据处理、风控、内容策略与地区政策均由第三方负责"],
                    ["贡献代码", "不等于运营承诺", "贡献者可参与实现，不等于承担客服或 SLA"],
                ]},
                {"type": "paragraph", "text": "第三方若使用项目名称、图标或构建包，必须避免让用户误以为它就是官方服务。这个要求不是“品牌挑剔”，而是防止混淆、误导与责任边界不清。"},
            ],
        },
        {
            "label": "13",
            "title": "中国大陆特别声明",
            "blocks": [
                {"type": "paragraph", "text": "本节不逐条解释法律法规或监管框架，而是只给出必须明确写出的边界性声明。该项目面向全球开源社区，不专门面向中国大陆用户提供服务。"},
                {"type": "callout", "text": "项目方不向中国大陆用户承诺可访问性、可用性、适配性、合规性、备案状态或官方技术支持。"},
                {"type": "numbered", "items": [
                    "如用户位于中国大陆，访问、部署、分发、修改、使用、连接官方或第三方服务器前，应自行确认其行为是否符合所在地法律法规、监管要求、单位/学校/网络环境规则。",
                    "项目方不鼓励、不协助、不承诺支持任何规避网络监管、规避审查、规避实名、规避备案、规避平台规则、规避执法或违法用途。",
                    "项目方不提供面向中国大陆的运营性互联网信息服务承诺。",
                    "官方服务器如因地区法律、网络政策、云服务政策、滥用、风控、合规审查或不可抗力而不可访问、被限制、被关闭，项目方不承担保证恢复义务。",
                    "白皮书不能写“本项目完全符合中国大陆法律”，只能写“用户和部署者应自行承担合规责任，必要时咨询律师”。",
                ]},
                {"type": "paragraph", "text": "这不是法律意见，也不是对任何司法辖区合规状态的保证。用户和部署者必须自己判断其行为是否合法、是否需要备案、是否需要额外许可，以及是否需要咨询专业律师。"},
            ],
        },
        {
            "label": "14",
            "title": "用户责任与禁止用途",
            "blocks": [
                {"type": "paragraph", "text": "用户不得使用本项目从事违法犯罪、诈骗、勒索、侵犯隐私、传播恶意软件、传播违法有害内容、骚扰、威胁、跟踪、人肉搜索、侵犯知识产权、绕过访问控制、攻击服务器或滥用资源，以及任何违反所在地法律法规的行为。"},
                {"type": "callout", "text": "项目不应被当作真实攻击、未授权测试或绕过第三方系统访问控制的工具。"},
                {"type": "paragraph", "text": "如果你在某个环境中部署或使用它，你就对自己的使用场景、通信内容、数据存放位置、访问控制和合规结论负有主要责任。开源代码可以被复制，但责任不能被自动复制给项目方。"},
            ],
        },
        {
            "label": "15",
            "title": "安全披露与响应预期",
            "blocks": [
                {"type": "paragraph", "text": "项目方鼓励通过仓库维护页或项目公告中公布的安全联系邮箱报告漏洞。当前代码中可见的开发者联系邮箱占位为 dev@example.com，但若后续正式发布公告更新了安全联系渠道，应以后续公告为准。"},
                {"type": "table", "widths": [42 * mm, 60 * mm, 58 * mm], "rows": [
                    ["项目态度", "说明", "不应期待"],
                    ["鼓励报告", "欢迎私下报告漏洞与安全风险", "不应默认公开利用细节"],
                    ["无奖励承诺", "不承诺漏洞赏金", "不应把项目当成有 bounty 的平台"],
                    ["无修复时限", "不承诺修复 SLA", "不应把未修复等同于不重视"],
                    ["禁止滥用", "不允许真实攻击、未授权测试或绕过第三方系统", "不应拿本项目当靶场"],
                ]},
            ],
        },
        {
            "label": "16",
            "title": "免责声明",
            "blocks": [
                {"type": "paragraph", "text": "本白皮书不是法律意见。本项目不提供任何明示或默示担保，不保证适销性、特定用途适用性、准确性、完整性、连续性、安全性、合法性、无错误、无漏洞。"},
                {"type": "paragraph", "text": "在法律允许的最大范围内，项目方、维护者、贡献者不对用户或第三方因使用、无法使用、部署、分发、修改、连接服务器、数据丢失、密钥丢失、账号丢失、服务中断、法律风险、监管风险、第三方索赔承担责任。某些司法辖区不允许完全排除部分责任，因此本声明在适用法律允许的最大范围内生效。"},
                {"type": "callout", "text": "请把本项目理解为“开源、实验性、可讨论的实现”，而不是“已经替你承担完所有责任的通信基础设施”。"},
            ],
        },
        {
            "label": "17",
            "title": "路线图与结语",
            "blocks": [
                {"type": "paragraph", "text": "如果要继续把这套系统往前推进，值得优先做的事情包括：更清晰的安全码验证流程、更强的本地持久化设计、完整的 push 通知策略、群组和附件流程的进一步硬化、第三方安全审计、以及更明确的恢复与迁移方案。"},
                {"type": "paragraph", "text": "真正重要的不是把系统宣传成“绝对安全”，而是在功能可用的前提下，尽可能把通信控制权和风险知情权还给用户本人。匿爪现在所做的，正是尽量把这些边界写成产品，而不是写成口号。"},
                {"type": "callout", "text": "真正可信的安全，不是绝对化承诺，而是清楚说明保护范围、风险边界和用户可验证机制。"},
            ],
        },
        {
            "label": "18",
            "title": "附录：接口与数据简表",
            "blocks": [
                {"type": "paragraph", "text": "以下两张表用最简方式把接口与数据层再收束一次，便于读者把“软件做了什么”与“数据存在哪里”对应起来。"},
                {"type": "table", "widths": [40 * mm, 130 * mm], "rows": [
                    ["接口域", "代表性端点"],
                    ["认证", "/auth/register, /auth/login, /auth/guest, /auth/logout"],
                    ["个人资料", "/me, /me/profile, /me/email, /me/password, /me/devices, /me/device-keys"],
                    ["用户与设备", "/users/search, /users/resolve, /users/:userId/devices/public, /users/:userId/device-keys/public"],
                    ["Prekey", "/keys/prekeys, /keys/prekeys/consume, /keys/prekeys/:userId"],
                    ["对话", "/conversations, /conversations/:conversationId, /conversations/:conversationId/members, /conversations/:conversationId/key-versions, /conversations/:conversationId/events"],
                    ["临时房间", "/conversations/temporary-rooms, /conversations/temporary-rooms/join"],
                    ["消息", "/messages, /messages/:conversationId, /messages/:messageId"],
                    ["附件", "/attachments/create-upload-url, /attachments/complete, /attachments/:attachmentId/download-url"],
                    ["同步与房间", "/sync, /ws/rooms/:conversationId"],
                ]},
                {"type": "table", "widths": [46 * mm, 42 * mm, 82 * mm], "rows": [
                    ["核心数据结构", "位置", "用途"],
                    ["用户、会话、设备", "D1", "账号身份、登录状态、设备清单"],
                    ["消息与附件元数据", "D1", "密文与对象引用、时间戳、状态"],
                    ["群组密钥版本、事件", "D1", "轮换记录与成员变化审计"],
                    ["附件密文对象", "R2", "客户端加密后的文件载荷"],
                    ["密钥、联系人、缓存、设置", "Flutter 安全存储", "本地隐私与离线体验"],
                ]},
            ],
        },
    ]

    for idx, section in enumerate(sections):
        story.append(section_heading(section["label"], section["title"], styles))
        story.append(Spacer(1, 2 * mm))
        for block in section["blocks"]:
            add_block(story, block, styles)
        if idx < len(sections) - 1:
            next_label = sections[idx + 1]["label"]
            story.append(SectionLabel(next_label))
            story.append(PageBreak())

    return story


def build_pdf(output: Path) -> Path:
    register_fonts()
    styles = build_styles()
    doc = WhitepaperDocTemplate(
        str(output),
        leftMargin=18 * mm,
        rightMargin=18 * mm,
        topMargin=20 * mm,
        bottomMargin=16 * mm,
        title="匿爪白皮书",
        author="Codex",
        subject="E2EE Chat public whitepaper",
        creator="Codex / reportlab",
    )
    doc.styles = styles
    story = build_story(styles)
    doc.multiBuild(story)
    return output


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=OUTPUT_DEFAULT,
        help="Output PDF path",
    )
    args = parser.parse_args()
    output = args.output
    output.parent.mkdir(parents=True, exist_ok=True)
    result = build_pdf(output)
    print(result)


if __name__ == "__main__":
    main()
