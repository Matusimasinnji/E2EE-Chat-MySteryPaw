from __future__ import annotations

import argparse
from pathlib import Path

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_LINE_SPACING, WD_TAB_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt, RGBColor


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_DEFAULT = ROOT / "apps" / "flutter_app" / "assets" / "about" / "nikua_whitepaper.docx"

PAGE_WIDTH = 8.5
PAGE_HEIGHT = 11.0
MARGIN = 1.0
CONTENT_WIDTH = 6.5

FONT_CN = "SimSun"
FONT_CN_BOLD = "SimHei"
FONT_EN = "Arial"


def set_run_font(run, name=FONT_CN, size=None, bold=None, italic=None, color=None):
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


def set_paragraph_format(paragraph, before=0, after=6, line=1.15, align=WD_ALIGN_PARAGRAPH.LEFT, keep_with_next=False):
    pf = paragraph.paragraph_format
    pf.space_before = Pt(before)
    pf.space_after = Pt(after)
    pf.line_spacing_rule = WD_LINE_SPACING.MULTIPLE
    pf.line_spacing = line
    paragraph.alignment = align
    pf.keep_with_next = keep_with_next


def clear_paragraph(paragraph):
    for run in paragraph.runs:
        run._element.getparent().remove(run._element)


def add_paragraph(doc, text="", style=None, *, name=FONT_CN, size=11, bold=False, italic=False, color=None, before=0, after=6, line=1.15, align=WD_ALIGN_PARAGRAPH.LEFT, keep_with_next=False):
    p = doc.add_paragraph(style=style)
    if text:
        run = p.add_run(text)
        set_run_font(run, name=name, size=size, bold=bold, italic=italic, color=color)
    set_paragraph_format(p, before=before, after=after, line=line, align=align, keep_with_next=keep_with_next)
    return p


def set_cell_margins(cell, top=80, start=120, bottom=80, end=120):
    tc_pr = cell._tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for side, value in ("top", top), ("start", start), ("bottom", bottom), ("end", end):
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


def set_cell_border(cell, **kwargs):
    tc = cell._tc
    tc_pr = tc.get_or_add_tcPr()
    tc_borders = tc_pr.first_child_found_in("w:tcBorders")
    if tc_borders is None:
        tc_borders = OxmlElement("w:tcBorders")
        tc_pr.append(tc_borders)
    for edge in ("left", "top", "right", "bottom", "insideH", "insideV"):
        edge_data = kwargs.get(edge)
        if edge_data:
            tag = f"w:{edge}"
            element = tc_borders.find(qn(tag))
            if element is None:
                element = OxmlElement(tag)
                tc_borders.append(element)
            for key in ["val", "sz", "space", "color"]:
                if key in edge_data:
                    element.set(qn(f"w:{key}"), str(edge_data[key]))


def set_table_width(table, widths):
    table.autofit = False
    for row in table.rows:
        for idx, width in enumerate(widths):
            row.cells[idx].width = Inches(width)


def format_table(table, widths, header_fill="EDEDED", body_fill="FFFFFF"):
    set_table_width(table, widths)
    for r_idx, row in enumerate(table.rows):
        for cell in row.cells:
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
            set_cell_margins(cell)
            set_cell_border(
                cell,
                left={"val": "single", "sz": 8, "space": 0, "color": "D2D2D2"},
                right={"val": "single", "sz": 8, "space": 0, "color": "D2D2D2"},
                top={"val": "single", "sz": 8, "space": 0, "color": "D2D2D2"},
                bottom={"val": "single", "sz": 8, "space": 0, "color": "D2D2D2"},
            )
            set_cell_shading(cell, header_fill if r_idx == 0 else body_fill)


def add_table(doc, rows, widths, header_bold=True, font_size=9.5):
    table = doc.add_table(rows=len(rows), cols=len(rows[0]))
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.style = "Table Grid"
    for r_idx, row in enumerate(rows):
        for c_idx, value in enumerate(row):
            cell = table.cell(r_idx, c_idx)
            cell.text = ""
            p = cell.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT
            p.paragraph_format.space_before = Pt(0)
            p.paragraph_format.space_after = Pt(0)
            p.paragraph_format.line_spacing = 1.0
            for line_idx, part in enumerate(str(value).split("\n")):
                if line_idx:
                    p.add_run().add_break()
                run = p.add_run(part)
                set_run_font(
                    run,
                    name=FONT_CN_BOLD if (r_idx == 0 and header_bold) else FONT_CN,
                    size=font_size,
                    bold=(r_idx == 0 and header_bold),
                    color=RGBColor(0, 0, 0),
                )
    format_table(table, widths)
    return table


def add_note_box(doc, text):
    table = doc.add_table(rows=1, cols=1)
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.style = "Table Grid"
    cell = table.cell(0, 0)
    cell.text = ""
    cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
    set_cell_margins(cell, top=120, bottom=120, start=160, end=160)
    set_cell_shading(cell, "F5F5F5")
    p = cell.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.15
    run = p.add_run(text)
    set_run_font(run, size=11, name=FONT_CN, color=RGBColor(0, 0, 0))
    table.autofit = False
    table.rows[0].cells[0].width = Inches(CONTENT_WIDTH)
    return table


def set_page_number(paragraph):
    paragraph.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    run = paragraph.add_run()
    fld_char1 = OxmlElement("w:fldChar")
    fld_char1.set(qn("w:fldCharType"), "begin")
    instr_text = OxmlElement("w:instrText")
    instr_text.set(qn("xml:space"), "preserve")
    instr_text.text = " PAGE "
    fld_char2 = OxmlElement("w:fldChar")
    fld_char2.set(qn("w:fldCharType"), "separate")
    fld_text = OxmlElement("w:t")
    fld_text.text = "1"
    fld_char3 = OxmlElement("w:fldChar")
    fld_char3.set(qn("w:fldCharType"), "end")
    run._r.append(fld_char1)
    run._r.append(instr_text)
    run._r.append(fld_char2)
    run._r.append(fld_text)
    run._r.append(fld_char3)


def add_footer(section):
    def fill_footer(footer):
        footer_p = footer.paragraphs[0] if footer.paragraphs else footer.add_paragraph()
        footer_p.text = ""
        footer_p.paragraph_format.space_before = Pt(0)
        footer_p.paragraph_format.space_after = Pt(0)
        footer_p.paragraph_format.line_spacing = 1.0
        footer_p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        run = footer_p.add_run("匿爪 E2EE 白皮书")
        set_run_font(run, size=9, name=FONT_CN, color=RGBColor(128, 128, 128))
        footer_p.add_run("\t")
        set_page_number(footer_p)
        tabs = footer_p.paragraph_format.tab_stops
        tabs.add_tab_stop(Inches(CONTENT_WIDTH), alignment=WD_TAB_ALIGNMENT.RIGHT)

    fill_footer(section.footer)
    fill_footer(section.first_page_footer)


def add_header(section):
    header = section.header
    p = header.paragraphs[0] if header.paragraphs else header.add_paragraph()
    p.text = "匿爪 E2EE 白皮书"
    p.alignment = WD_ALIGN_PARAGRAPH.LEFT
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    run = p.runs[0]
    set_run_font(run, size=9, name=FONT_CN, color=RGBColor(128, 128, 128))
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


def set_document_defaults(doc):
    section = doc.sections[0]
    section.page_width = Inches(PAGE_WIDTH)
    section.page_height = Inches(PAGE_HEIGHT)
    section.top_margin = Inches(MARGIN)
    section.bottom_margin = Inches(MARGIN)
    section.left_margin = Inches(MARGIN)
    section.right_margin = Inches(MARGIN)
    section.header_distance = Inches(0.492)
    section.footer_distance = Inches(0.492)
    section.different_first_page_header_footer = True

    normal = doc.styles["Normal"]
    normal.font.name = FONT_CN
    normal._element.rPr.rFonts.set(qn("w:ascii"), FONT_CN)
    normal._element.rPr.rFonts.set(qn("w:hAnsi"), FONT_CN)
    normal._element.rPr.rFonts.set(qn("w:eastAsia"), FONT_CN)
    normal.font.size = Pt(11)
    normal.paragraph_format.space_after = Pt(6)
    normal.paragraph_format.line_spacing = 1.15

    heading1 = doc.styles["Heading 1"]
    heading1.font.name = FONT_CN_BOLD
    heading1._element.rPr.rFonts.set(qn("w:ascii"), FONT_CN_BOLD)
    heading1._element.rPr.rFonts.set(qn("w:hAnsi"), FONT_CN_BOLD)
    heading1._element.rPr.rFonts.set(qn("w:eastAsia"), FONT_CN_BOLD)
    heading1.font.size = Pt(16)
    heading1.font.bold = True
    heading1.font.color.rgb = RGBColor(0, 0, 0)
    heading1.paragraph_format.space_before = Pt(16)
    heading1.paragraph_format.space_after = Pt(8)
    heading1.paragraph_format.keep_with_next = True

    heading2 = doc.styles["Heading 2"]
    heading2.font.name = FONT_CN_BOLD
    heading2._element.rPr.rFonts.set(qn("w:ascii"), FONT_CN_BOLD)
    heading2._element.rPr.rFonts.set(qn("w:hAnsi"), FONT_CN_BOLD)
    heading2._element.rPr.rFonts.set(qn("w:eastAsia"), FONT_CN_BOLD)
    heading2.font.size = Pt(13)
    heading2.font.bold = True
    heading2.font.color.rgb = RGBColor(0, 0, 0)
    heading2.paragraph_format.space_before = Pt(12)
    heading2.paragraph_format.space_after = Pt(6)
    heading2.paragraph_format.keep_with_next = True


def add_cover(doc):
    add_paragraph(
        doc,
        "SECURITY & PRIVACY WHITEPAPER",
        size=10,
        name=FONT_EN,
        color=RGBColor(120, 120, 120),
        after=2,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "公开版",
        size=10,
        name=FONT_CN,
        color=RGBColor(120, 120, 120),
        after=2,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "面向用户的安全透明说明",
        size=10,
        name=FONT_CN,
        color=RGBColor(120, 120, 120),
        after=2,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "2026",
        size=10,
        name=FONT_EN,
        color=RGBColor(120, 120, 120),
        after=10,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "E2EE",
        size=36,
        name=FONT_CN_BOLD,
        color=RGBColor(120, 120, 120),
        after=0,
        align=WD_ALIGN_PARAGRAPH.RIGHT,
    )
    add_paragraph(
        doc,
        "匿爪 E2EE 聊天白皮书",
        size=30,
        name=FONT_CN_BOLD,
        after=18,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "本白皮书说明该项目如何在现阶段处理通信内容、设备密钥、附件与本地保护，并明确哪些风险无法被当前实现单独消除。",
        size=13,
        name=FONT_CN,
        after=18,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "隐私不是功能开关。它应该是系统默认的设计边界。",
        size=20,
        name=FONT_CN,
        after=18,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )

    cards = [
        ("PROJECT", "匿爪 / E2EE Chat\n端到端加密通信项目"),
        ("STATUS", "开源、实验性、MVP\n技术预览版本"),
        ("AUDIENCE", "极客用户、安全敏感用户\n隐私关注者、研究者"),
        ("PRINCIPLE", "少收集、少暴露、少信任\n可验证、可解释、可回滚"),
    ]
    table = doc.add_table(rows=2, cols=2)
    table.alignment = WD_TABLE_ALIGNMENT.LEFT
    table.style = "Table Grid"
    set_table_width(table, [3.15, 3.15])
    for idx, (label, value) in enumerate(cards):
        r = idx // 2
        c = idx % 2
        cell = table.cell(r, c)
        cell.text = ""
        cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
        set_cell_margins(cell, top=120, bottom=120, start=160, end=160)
        set_cell_border(
            cell,
            left={"val": "single", "sz": 8, "space": 0, "color": "D5D5D5"},
            right={"val": "single", "sz": 8, "space": 0, "color": "D5D5D5"},
            top={"val": "single", "sz": 8, "space": 0, "color": "D5D5D5"},
            bottom={"val": "single", "sz": 8, "space": 0, "color": "D5D5D5"},
        )
        set_cell_shading(cell, "FFFFFF")
        p = cell.paragraphs[0]
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = 1.1
        p.alignment = WD_ALIGN_PARAGRAPH.LEFT
        run1 = p.add_run(label + "\n")
        set_run_font(run1, size=8, name=FONT_EN, color=RGBColor(120, 120, 120))
        run2 = p.add_run(value)
        set_run_font(run2, size=11, name=FONT_CN, color=RGBColor(0, 0, 0))
    doc.add_paragraph("")
    add_paragraph(
        doc,
        "Whitepaper",
        size=9,
        name=FONT_CN,
        color=RGBColor(140, 140, 140),
        after=0,
        align=WD_ALIGN_PARAGRAPH.LEFT,
    )
    add_paragraph(
        doc,
        "Security by design, not by promise.",
        size=9,
        name=FONT_EN,
        color=RGBColor(140, 140, 140),
        after=0,
        align=WD_ALIGN_PARAGRAPH.RIGHT,
    )
    doc.add_page_break()


def add_heading(doc, text, level=1):
    p = doc.add_paragraph(style=f"Heading {level}")
    p.add_run(text)
    return p


def add_body_paragraph(doc, text):
    return add_paragraph(doc, text, size=11, name=FONT_CN, after=6, line=1.15)


def add_callout(doc, text):
    doc.add_paragraph("")
    add_note_box(doc, text)
    doc.add_paragraph("")


def build_sections(doc):
    sections = [
        (
            "摘要",
            [
                "这份白皮书面向普通用户、技术读者和安全敏感用户，目的不是推销“绝对安全”，而是把当前产品到底做了什么、由谁负责什么、服务器能看到什么、以及哪些风险仍然存在，尽可能讲清楚。",
                "匿爪（E2EE Chat）是一个开源、实验性、MVP / 技术预览版本的端到端加密聊天项目。它支持 Android、iOS 和 Web，前端采用 Flutter，后端采用 Cloudflare Workers、D1、R2 与 Durable Objects。",
                "当前实现覆盖账号与设备管理、联系人搜索、1:1 与群组聊天、消息轮询同步、附件预签名上传/下载、临时房间、应用锁、截图与录屏防护、通知隐私控制、密钥备份、公钥包导入导出、邮箱模式、OTA 更新与多语言界面等能力，但这些能力应被理解为 MVP 级实现，而不是生产级保密通信承诺。",
            ],
            "核心边界：服务端只保存加密后消息、必要的元数据和对象存储引用，不应接收、保存或打印明文消息、用户私钥、共享秘密或密钥备份原文。",
        ),
        (
            "项目定位与发布边界",
            [
                "匿爪的定位非常明确：它是一个面向全球开源社区的端到端加密聊天项目原型，目标是把“默认加密、默认最小暴露、默认本地保护”做成可运行的产品体验，而不是先做一个复杂但难以解释的封闭系统。",
                "它面向的是愿意理解系统边界、愿意自己验证安全状态的技术用户，而不是以“合规交付、法务保全、审计留痕、企业级连续性承诺”为主要诉求的机构用户。当前版本不应被用于高风险通信、生产级保密通信、商业合规通信、医疗、法律、金融、政务或其他对稳定性、可用性和取证要求极高的场景。",
                "项目不是 Signal、不是 Double Ratchet、不是 X3DH，也不是 MLS。白皮书必须把现阶段能力写清楚，而不是把未来目标写成已经完成的承诺。",
            ],
            None,
        ),
        (
            "产品能力总览",
            [
                "从用户视角看，匿爪已经不是一个单纯的“聊天界面”，而是一套围绕身份、设备、会话、附件、通知、备份和本地隐私保护拼出来的最小闭环。下面的表格把当前已实现或已预留的能力按业务层级拆开。",
            ],
            None,
        ),
        (
            "系统架构与部署边界",
            [
                "系统分为 Flutter 客户端、Cloudflare Worker 后端、D1 数据库、R2 对象存储和 Durable Objects 房间协调层五个核心面。客户端负责 UI、同步策略、设备密钥、本地缓存和大部分加密动作；Worker 负责认证、校验、密文存储、成员管理和对象签名 URL；D1 保存关系型元数据；R2 保存附件密文；Durable Objects 只做房间级协调，不承担全局在线状态。",
                "Web、Android、iOS 三个平台共享同一套业务后端，但平台细节并不对称：Web 使用 Cookie 与浏览器网络栈，原生端使用安全存储、通知、本机文件访问和屏幕保护能力。因而白皮书不能把三个平台一概而论为同一“安全姿势”，只能说它们共享同一产品逻辑。",
            ],
            None,
        ),
        (
            "后端实现：认证、路由、校验与存储",
            [
                "后端以 `apps/worker/src/app.ts` 为入口，Hono 应用挂载了请求 ID、CORS、安全响应头、请求体大小限制、CSRF 保护和会话认证等中间件。所有公开输入都先过 Zod schema，再进入业务逻辑；所有 SQL 查询都走参数化预编译，避免把用户输入直接拼接进 SQL。",
                "后端存储层由 D1 SQLite 承担。核心表包括 users、sessions、devices、identity_keys、prekeys、device_keys、conversations、conversation_members、messages、attachments，以及群组/临时房间扩展表。日志采用结构化 JSON 输出，并刻意避开敏感数据字段。",
            ],
            None,
        ),
        (
            "Flutter 客户端：路由、状态与用户体验",
            [
                "Flutter 客户端是产品体验的中心。它使用 Riverpod 管状态、go_router 管路由、Dio 管网络、flutter_secure_storage 管敏感数据，并以 Material 3 主题构建跨平台外观。应用启动时会尝试恢复会话、恢复 API 基地址、恢复本地密钥状态和同步策略，然后决定跳转到聊天、登录还是引导页。",
                "路由结构分成聊天、联系人、邮箱和我的四个主分支，并额外挂出设置、通知设置、设备密钥、截图二维码扫描、应用锁和更新页。也就是说，匿爪不是只有“发消息”这一条线，而是把账号管理、密钥管理、隐私设置和分发更新都纳入了主产品。",
            ],
            None,
        ),
        (
            "身份、设备与密钥管理",
            [
                "客户端在本地生成 Ed25519 身份签名密钥和 X25519 加密密钥，并将私钥保存在安全存储中。服务端保存的是设备公钥历史、活跃标记和必要的签名信息，而不是用户私钥。设备密钥会被写入带前缀的 keyring 结构，支持多版本并保留旧版本以便继续解密历史消息。",
                "安全码并不是“魔法验证”。它只是让双方可以把身份指纹、设备指纹和签名关系做一次可读、可比对的人工确认。它能提高信任建立的可解释性，但不能替代完整的安全通信生态或第三方审计。",
            ],
            None,
        ),
        (
            "消息、群组、同步与附件",
            [
                "一对一消息采用 X25519 ECDH 派生共享秘密，再经 HKDF-SHA256 派生消息密钥，最后用 ChaCha20-Poly1305 对正文加密。消息头部会放入 AAD，服务端保存 ciphertext、nonce 和 headerJson，但不会得到明文。客户端解密失败时会明确显示“消息无法解密”，而不是把损坏数据伪装成内容。",
                "群聊不是把所有人塞进同一个长久不变的密钥里，而是使用群组密钥版本和成员设备信封来做管理。成员增减、所有权转移、退出保留历史、截图保护开启/关闭等操作都会产生事件和密钥轮换痕迹。附件加密在客户端完成，服务端通过预签名 URL 只负责把对象放进 R2。消息同步当前以轮询为主，间隔可在 5、10、30、60 秒及关闭之间切换。",
            ],
            None,
        ),
        (
            "隐私保护、应用锁与本地安全",
            [
                "匿爪的本地安全不是单一开关，而是一组叠层防护：应用锁、屏幕防窥、截图/录屏感知、通知隐私模式、对话级 privacy blur、以及安全存储中的会话和密钥缓存。用户可以把这些开关分别作用到全局或单个对话。",
                "应用在后台时可自动模糊遮罩，返回前台后按配置恢复；当系统检测到截图或屏幕录制时，也会触发本地遮罩，并尽力向会话发送截图通知事件。本地消息缓存、附件缓存和部分设置缓存尽量走安全存储或受控缓存路径，而不是简单把敏感内容写进明文数据库。",
            ],
            None,
        ),
        (
            "邮箱模式、更新与多语言",
            [
                "邮箱模式不是普通聊天的别名，而是一个独立的“加密包 + 邮件传输”辅助通道。客户端可以把公钥包导出为二维码或文件，把加密消息包装成 `.e2eepkg` 附件，然后通过 SMTP/IMAP 直接投递与拉取。这个模式主要存在于原生端，Web 端不支持直接 SMTP/IMAP 连接。",
                "更新能力则采用 manifest 拉取、APK 下载、缓存保存和手动安装的方式实现。它不是一个云端商店式分发系统，而是面向实验项目的轻量 OTA 管道。多语言支持目前包含简体中文、繁体中文、英文和日文四个语系，说明这是一款面向更广泛社区的公开项目，而不是只面向单一地区的封闭产品。",
            ],
            None,
        ),
        (
            "数据模型与接口概览",
            [
                "数据模型集中在 D1 SQLite 中，通过多次迁移逐步扩展。除了初始的用户、会话、设备、消息和附件表之外，后续迁移又加入了联系码、群组密钥版本、事件日志、临时房间、退出保留历史、截图保护和截图保护禁用审批等结构。",
                "响应格式统一为 `{ ok, data, error }`，错误对象携带 code、message 与 requestId。公开接口包括注册、登录、访客、logout、/me、/users/resolve、/devices、/keys/prekeys、/conversations、/messages、/attachments、/sync 和 /ws。这里最值得强调的不是“接口多”，而是每个接口都只暴露它需要暴露的最小元数据。",
            ],
            None,
        ),
        (
            "当前限制与已知缺口",
            [
                "这部分必须写得比营销文案更直接。匿爪不是 Signal、不是 Double Ratchet、不是 X3DH、不是 MLS，也没有完整的前向安全、自动密钥轮换、后量子迁移或全量审计证明。它只是一套目前能运行、能解释、能逐步迭代的 E2EE MVP。",
                "如果用户删除了旧私钥，旧消息可能无法再解密。WebSocket 房间目前更像事件通知与协调层，而不是完整实时消息协议。邮箱模式依赖外部 SMTP / IMAP 与邮件环境，Web 端无法直接承担这一链路。",
            ],
            None,
        ),
        (
            "开源、贡献与第三方边界",
            [
                "代码以开源方式发布，但开源不代表项目方为所有 fork、镜像、第三方构建或第三方服务器背书。贡献者提交代码也不代表自动承担运营责任。项目方可根据安全、质量、架构一致性和发布策略拒绝、回滚、修改或移除任何贡献。",
                "第三方若使用项目名称、图标或构建包，必须避免让用户误以为它就是官方服务。这个要求不是“品牌挑剔”，而是防止混淆、误导与责任边界不清。",
            ],
            None,
        ),
        (
            "中国大陆特别声明",
            [
                "本节不逐条解释法律法规或监管框架，而是只给出必须明确写出的边界性声明。该项目面向全球开源社区，不专门面向中国大陆用户提供服务。",
                "项目方不向中国大陆用户承诺可访问性、可用性、适配性、合规性、备案状态或官方技术支持。",
                "如用户位于中国大陆，访问、部署、分发、修改、使用、连接官方或第三方服务器前，应自行确认其行为是否符合所在地法律法规、监管要求、单位/学校/网络环境规则。",
                "项目方不鼓励、不协助、不承诺支持任何规避网络监管、规避审查、规避实名、规避备案、规避平台规则、规避执法或违法用途。",
                "项目方不提供面向中国大陆的运营性互联网信息服务承诺。官方服务器如因地区法律、网络政策、云服务政策、滥用、风控、合规审查或不可抗力而不可访问、被限制、被关闭，项目方不承担保证恢复义务。",
                "白皮书不能写“本项目完全符合中国大陆法律”，只能写“用户和部署者应自行承担合规责任，必要时咨询律师”。",
            ],
            None,
        ),
        (
            "用户责任与禁止用途",
            [
                "用户不得使用本项目从事违法犯罪、诈骗、勒索、侵犯隐私、传播恶意软件、传播违法有害内容、骚扰、威胁、跟踪、人肉搜索、侵犯知识产权、绕过访问控制、攻击服务器或滥用资源，以及任何违反所在地法律法规的行为。",
                "项目不应被当作真实攻击、未授权测试或绕过第三方系统访问控制的工具。如果你在某个环境中部署或使用它，你就对自己的使用场景、通信内容、数据存放位置、访问控制和合规结论负有主要责任。",
            ],
            None,
        ),
        (
            "安全披露与响应预期",
            [
                "项目方鼓励通过仓库维护页或项目公告中公布的安全联系邮箱报告漏洞。当前代码中可见的开发者联系邮箱占位为 `dev@example.com`，但若后续正式发布公告更新了安全联系渠道，应以后续公告为准。",
                "项目方不承诺漏洞奖励，不承诺修复时限，也不鼓励公开利用细节。任何真实攻击、未授权测试或绕过第三方系统的行为都不应以本项目为名进行。",
            ],
            None,
        ),
        (
            "免责声明",
            [
                "本白皮书不是法律意见。本项目不提供任何明示或默示担保，不保证适销性、特定用途适用性、准确性、完整性、连续性、安全性、合法性、无错误、无漏洞。",
                "在法律允许的最大范围内，项目方、维护者、贡献者不对用户或第三方因使用、无法使用、部署、分发、修改、连接服务器、数据丢失、密钥丢失、账号丢失、服务中断、法律风险、监管风险、第三方索赔承担责任。某些司法辖区不允许完全排除部分责任，因此本声明在适用法律允许的最大范围内生效。",
            ],
            "请把本项目理解为“开源、实验性、可讨论的实现”，而不是“已经替你承担完所有责任的通信基础设施”。",
        ),
        (
            "路线图与结语",
            [
                "如果要继续把这套系统往前推进，值得优先做的事情包括：更清晰的安全码验证流程、更强的本地持久化设计、完整的 push 通知策略、群组和附件流程的进一步硬化、第三方安全审计、以及更明确的恢复与迁移方案。",
                "真正重要的不是把系统宣传成“绝对安全”，而是在功能可用的前提下，尽可能把通信控制权和风险知情权还给用户本人。匿爪现在所做的，正是尽量把这些边界写成产品，而不是写成口号。",
            ],
            "真正可信的安全，不是绝对化承诺，而是清楚说明保护范围、风险边界和用户可验证机制。",
        ),
    ]

    for title, paragraphs, note in sections:
        add_heading(doc, title, level=1)
        for text in paragraphs:
            add_body_paragraph(doc, text)
        if note:
            add_callout(doc, note)

        if title == "产品能力总览":
            add_table(
                doc,
                [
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
                ],
                [1.55, 1.75, 1.0, 2.2],
                font_size=9.0,
            )
        elif title == "系统架构与部署边界":
            add_note_box(
                doc,
                "图示理解：前端只拿必要本地数据，Worker 只做认证、校验和密文投递，D1 只保存结构化元数据，R2 只保存附件对象，Durable Objects 只做房间级协调。",
            )
            add_table(
                doc,
                [
                    ["层", "实现内容", "边界说明"],
                    ["Flutter 客户端", "路由、状态管理、加密、通知、应用锁、UI", "负责本地体验与加密前处理，不等于可信执行环境"],
                    ["Worker", "Hono 路由、Zod 验证、认证、会话、群组与附件元数据", "不接收明文，也不应保存私钥或共享秘密"],
                    ["D1", "用户、会话、设备、对话、消息、附件、群组版本与事件", "只保存结构化元数据与密文指针"],
                    ["R2", "附件对象", "默认私有，按预签名 URL 访问"],
                    ["Durable Objects", "房间 WebSocket 升级、事件广播、断连协调", "是协调层，不是全局在线状态系统"],
                ],
                [1.6, 2.95, 1.95],
                font_size=9.0,
            )
        elif title == "后端实现：认证、路由、校验与存储":
            add_table(
                doc,
                [
                    ["中间件", "作用", "实现意义"],
                    ["request-id", "为每个请求生成追踪 ID", "便于错误关联与排障，响应也返回 requestId"],
                    ["cors", "基于白名单的 Origin 允许策略", "允许同源与环境变量白名单，不做无边界放行"],
                    ["security-headers", "nosniff、no-referrer、permissions-policy、CORP", "减小浏览器侧信息暴露面"],
                    ["rate-limit", "体积限制和敏感路径固定窗口限流", "防止注册、登录和 prekey 消耗被刷爆"],
                    ["csrf", "根据 Origin / Sec-Fetch-Site 判定跨站请求", "Cookie 会话不等于自动安全"],
                    ["auth", "HttpOnly Cookie 会话校验，兼容 Bearer token 回退", "Web 不存 token 到 localStorage"],
                ],
                [1.8, 2.8, 1.9],
                font_size=9.0,
            )
            add_table(
                doc,
                [
                    ["核心路由", "说明"],
                    ["/auth", "注册、登录、访客、登出、会话管理"],
                    ["/me", "个人资料、邮箱、密码、设备、设备密钥上传"],
                    ["/users /devices /keys", "用户解析、设备列表、prekey、设备密钥包"],
                    ["/conversations", "对话、成员、密钥版本、临时房间、截图保护、事件日志"],
                    ["/messages", "加密消息发送、消息列表、撤回"],
                    ["/attachments", "R2 预签名上传/下载、附件完成确认"],
                    ["/sync", "增量轮询同步"],
                    ["/ws", "WebSocket 到 Durable Object 的房间升级"],
                ],
                [1.6, 4.9],
                font_size=9.0,
            )
        elif title == "Flutter 客户端：路由、状态与用户体验":
            add_table(
                doc,
                [
                    ["模块", "能力", "用户可感知结果"],
                    ["路由层", "聊天、联系人、邮箱、我的、设置、更新、设备密钥、应用锁、验证码扫描", "一个 App 内覆盖多个工作流"],
                    ["状态层", "会话、语言、主题、同步、隐私、应用锁", "设置能跨页面生效并持久化"],
                    ["网络层", "Cookie 存储、平台适配、API 响应封装", "Web / 原生的网络行为不同但一致性尽量可控"],
                    ["本地存储", "安全密钥、联系人、缓存、同步设置", "敏感数据尽量不落到明文文件系统"],
                ],
                [1.6, 2.1, 2.8],
                font_size=9.0,
            )
        elif title == "身份、设备与密钥管理":
            add_table(
                doc,
                [
                    ["能力", "实现", "安全意义"],
                    ["设备密钥生成", "本地生成 Ed25519 + X25519 密钥对", "身份签名与消息加密职责分离"],
                    ["设备密钥上传", "POST /me/device-keys，附带 keySignature", "让服务端知道这个公钥确实来自该本地 keyring"],
                    ["安全码 / QR", "生成双人安全码和可签名 QR 描述", "给用户一个轻量级的人工验证工具"],
                    ["密钥备份", "PBKDF2-HMAC-SHA256 + AES-256-GCM", "把本地 keyring 以二次加密形式导出"],
                    ["多设备保留", "同一账号可保存多个 keyId", "旧消息不必因为新设备加入而立刻失效"],
                ],
                [1.3, 3.1, 2.1],
                font_size=9.0,
            )
        elif title == "消息、群组、同步与附件":
            add_note_box(doc, "服务器只做密文投递与元数据协调；真正的消息内容只有在本地解密成功后才会出现。")
            add_table(
                doc,
                [
                    ["场景", "流程", "说明"],
                    ["1:1 消息", "发送方加密 -> Worker 保存密文 -> 接收方轮询/通知取回 -> 本地解密", "服务端不看正文"],
                    ["群聊", "群组密钥版本 -> 每设备信封 -> 成员本地解封 -> 群消息加密", "成员变化触发轮换"],
                    ["附件", "客户端加密 -> R2 预签名上传 -> 完成确认 -> 下载后本地解密", "对象存储只见密文对象"],
                    ["同步", "轮询 /sync 获取对话、消息、事件增量", "WebSocket 只是协调补充，不是完整实时协议"],
                ],
                [1.4, 2.9, 2.2],
                font_size=9.0,
            )
        elif title == "隐私保护、应用锁与本地安全":
            add_table(
                doc,
                [
                    ["机制", "实现", "说明"],
                    ["应用锁", "PIN、图案、密码、生物识别、危机密码、失败擦除", "用于防止他人拿到设备后的随手访问"],
                    ["屏幕安全", "原生 secure screen + Flutter 遮罩", "iOS / Android 可用，Web 端依赖浏览器环境"],
                    ["截图与录屏", "系统事件监听 + 事件广播", "检测到后可记录并通知会话"],
                    ["通知隐私", "隐藏全部 / 只显示会话 / 显示预览 / 自定义内容", "避免锁屏暴露正文"],
                    ["对话本地设置", "备注、置顶、是否自动解密、是否保留明文缓存等", "每个用户独立存储"],
                ],
                [1.45, 2.85, 2.0],
                font_size=9.0,
            )
        elif title == "邮箱模式、更新与多语言":
            add_table(
                doc,
                [
                    ["邮箱模式能力", "实现", "说明"],
                    ["公钥包导入导出", "粘贴、文件、二维码、分享", "便于离线配对或跨通道分发"],
                    ["邮件发送/接收", "直接 SMTP / IMAP 会话", "以原生端为主，Web 不支持直接连线"],
                    ["加密包格式", "v4 采用 X25519 + HKDF + ChaCha20-Poly1305", "内层消息和外层包都带签名/哈希字段"],
                    ["收件箱轮询", "定时拉取最近邮件", "用于显示经邮件传递的加密包消息"],
                ],
                [1.55, 2.15, 2.8],
                font_size=9.0,
            )
        elif title == "数据模型与接口概览":
            add_table(
                doc,
                [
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
                ],
                [1.6, 2.0, 2.9],
                font_size=8.8,
            )
        elif title == "开源、贡献与第三方边界":
            add_table(
                doc,
                [
                    ["边界项", "声明", "用户应理解"],
                    ["fork / mirror", "不是官方服务", "名称、图标、域名或包名不得误导用户"],
                    ["第三方构建", "不是官方发布物", "不保证安全性、可用性、连续性或兼容性"],
                    ["第三方服务器", "不受项目方运营", "数据处理、风控、内容策略与地区政策均由第三方负责"],
                    ["贡献代码", "不等于运营承诺", "贡献者可参与实现，不等于承担客服或 SLA"],
                ],
                [1.3, 3.25, 1.95],
                font_size=9.0,
            )
        elif title == "安全披露与响应预期":
            add_table(
                doc,
                [
                    ["项目态度", "说明", "不应期待"],
                    ["鼓励报告", "欢迎私下报告漏洞与安全风险", "不应默认公开利用细节"],
                    ["无奖励承诺", "不承诺漏洞赏金", "不应把项目当成有 bounty 的平台"],
                    ["无修复时限", "不承诺修复 SLA", "不应把未修复等同于不重视"],
                    ["禁止滥用", "不允许真实攻击、未授权测试或绕过第三方系统", "不应拿本项目当靶场"],
                ],
                [1.3, 2.85, 2.35],
                font_size=9.0,
            )
        elif title == "免责声明":
            add_callout(doc, "请把本项目理解为“开源、实验性、可讨论的实现”，而不是“已经替你承担完所有责任的通信基础设施”。")
        elif title == "路线图与结语":
            add_callout(doc, "真正可信的安全，不是绝对化承诺，而是清楚说明保护范围、风险边界和用户可验证机制。")

    add_heading(doc, "附录：接口与数据简表", level=1)
    add_body_paragraph(doc, "以下两张表用最简方式把接口与数据层再收束一次，便于读者把“软件做了什么”与“数据存在在哪里”对应起来。")
    add_table(
        doc,
        [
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
        ],
        [1.5, 5.0],
        font_size=9.0,
    )
    add_table(
        doc,
        [
            ["核心数据结构", "位置", "用途"],
            ["用户、会话、设备", "D1", "账号身份、登录状态、设备清单"],
            ["消息与附件元数据", "D1", "密文与对象引用、时间戳、状态"],
            ["群组密钥版本、事件", "D1", "轮换记录与成员变化审计"],
            ["附件密文对象", "R2", "客户端加密后的文件载荷"],
            ["密钥、联系人、缓存、设置", "Flutter 安全存储", "本地隐私与离线体验"],
        ],
        [1.65, 1.3, 3.55],
        font_size=9.0,
    )


def build_docx(output: Path):
    doc = Document()
    set_document_defaults(doc)
    add_footer(doc.sections[0])
    add_header(doc.sections[0])
    add_cover(doc)
    build_sections(doc)
    doc.core_properties.title = "匿爪白皮书"
    doc.core_properties.author = "Codex"
    doc.core_properties.subject = "E2EE Chat public whitepaper"
    doc.core_properties.creator = "Codex / python-docx"
    output.parent.mkdir(parents=True, exist_ok=True)
    doc.save(output)
    return output


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=OUTPUT_DEFAULT)
    args = parser.parse_args()
    result = build_docx(args.output)
    print(result)


if __name__ == "__main__":
    main()
