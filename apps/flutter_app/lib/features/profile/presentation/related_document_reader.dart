import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import '../../../i18n/app_language.dart';

const List<RelatedDocumentDefinition> relatedDocumentDefinitions =
    <RelatedDocumentDefinition>[
  RelatedDocumentDefinition(
    id: 'disclaimer_service_boundary',
    title: '免责声明与服务边界',
    subtitle: '项目定位、非承诺事项、地区边界与使用前提',
    updatedAt: '2026-06-06',
    pdfAssetPath: null,
    docxAssetPath: 'assets/about/mysterypaw_disclaimer_service_boundary.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'positioning',
        keywords: <String>['项目定位', 'projectpositioning'],
        fallbackHeadingIndex: 0,
      ),
      RelatedDocumentAnchor(
        id: 'non_commitments',
        keywords: <String>['非承诺', 'noncommitments'],
        fallbackHeadingIndex: 0,
      ),
      RelatedDocumentAnchor(
        id: 'regional_scope',
        keywords: <String>['地区服务边界', 'regionalscope'],
        fallbackHeadingIndex: 0,
      ),
      RelatedDocumentAnchor(
        id: 'compliance',
        keywords: <String>['合规', 'compliance'],
        fallbackHeadingIndex: 0,
      ),
    ],
  ),
  RelatedDocumentDefinition(
    id: 'nikua_whitepaper',
    title: '匿爪白皮书',
    subtitle: '产品目标、架构边界、安全说明与路线图',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/nikua_whitepaper.pdf',
    docxAssetPath: 'assets/about/nikua_whitepaper.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'vision',
        keywords: <String>['摘要', '产品目标', 'vision'],
        fallbackHeadingIndex: 0,
      ),
      RelatedDocumentAnchor(
        id: 'architecture',
        keywords: <String>['系统总览', '架构', 'architecture'],
        fallbackHeadingIndex: 3,
      ),
      RelatedDocumentAnchor(
        id: 'security',
        keywords: <String>['隐私保护', '安全', 'security'],
        fallbackHeadingIndex: 8,
      ),
      RelatedDocumentAnchor(
        id: 'roadmap',
        keywords: <String>['路线图', 'roadmap'],
        fallbackHeadingIndex: 15,
      ),
    ],
  ),
  RelatedDocumentDefinition(
    id: 'user_whitepaper',
    title: '普通用户版白皮书',
    subtitle: '面向普通用户的安全与隐私说明',
    updatedAt: '2026-06-06',
    pdfAssetPath: null,
    docxAssetPath: 'assets/about/MySteryPaw_E2EE_普通用户版安全与隐私白皮书.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'user_overview',
        keywords: <String>['普通用户', '安全与隐私', '用户版'],
        fallbackHeadingIndex: 0,
      ),
    ],
  ),
  RelatedDocumentDefinition(
    id: 'partial_security_risks',
    title: '部分安全风险提示',
    subtitle: '邮箱模式、自定义后端 API 与部分使用风险提示',
    updatedAt: '2026-06-06',
    pdfAssetPath: null,
    docxAssetPath: 'assets/about/部分安全风险提示.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'risk_overview',
        keywords: <String>['安全风险', '风险提示', '邮箱模式', '后端 API', 'API'],
        fallbackHeadingIndex: 0,
      ),
    ],
  ),
];

const List<RelatedDocumentDefinition> legacyRelatedDocumentDefinitions =
    <RelatedDocumentDefinition>[
  RelatedDocumentDefinition(
    id: 'disclaimer_service_boundary',
    title: '免责声明与服务边界',
    subtitle: '项目定位、非承诺事项、地区边界与使用前提',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/disclaimer_service_boundary.pdf',
    docxAssetPath: 'assets/about/disclaimer_service_boundary.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'positioning',
        keywords: <String>['项目定位', '項目定位', 'projectpositioning'],
        fallbackHeadingIndex: 1,
      ),
      RelatedDocumentAnchor(
        id: 'non_commitments',
        keywords: <String>['非承诺', '非承諾', 'noncommitments'],
        fallbackHeadingIndex: 2,
      ),
      RelatedDocumentAnchor(
        id: 'regional_scope',
        keywords: <String>['地区服务边界', '地區服務邊界', 'regionalscope'],
        fallbackHeadingIndex: 3,
      ),
      RelatedDocumentAnchor(
        id: 'compliance',
        keywords: <String>['合规', '合規', 'compliance'],
        fallbackHeadingIndex: 4,
      ),
    ],
  ),
  RelatedDocumentDefinition(
    id: 'nikua_whitepaper',
    title: '匿爪白皮书',
    subtitle: '产品目标、架构边界、安全说明与路线图',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/nikua_whitepaper.pdf',
    docxAssetPath: 'assets/about/nikua_whitepaper.docx',
    anchors: <RelatedDocumentAnchor>[
      RelatedDocumentAnchor(
        id: 'vision',
        keywords: <String>['摘要', '產品目標', '产品目标', 'vision'],
        fallbackHeadingIndex: 0,
      ),
      RelatedDocumentAnchor(
        id: 'architecture',
        keywords: <String>['系统架构', '系統架構', 'architecture'],
        fallbackHeadingIndex: 3,
      ),
      RelatedDocumentAnchor(
        id: 'security',
        keywords: <String>['隐私保护', '隱私保護', '安全', 'security'],
        fallbackHeadingIndex: 8,
      ),
      RelatedDocumentAnchor(
        id: 'roadmap',
        keywords: <String>['路线图', '路線圖', 'roadmap'],
        fallbackHeadingIndex: 15,
      ),
    ],
  ),
];

Future<void> openRelatedDocumentsHome(BuildContext context) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const RelatedDocumentsHomePage(),
    ),
  );
}

Future<void> openRelatedDocumentChapter(
  BuildContext context, {
  required int documentIndex,
  required String sectionId,
}) async {
  if (documentIndex < 0 || documentIndex >= relatedDocumentDefinitions.length) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => RelatedDocumentPage(
        definition: relatedDocumentDefinitions[documentIndex],
        initialSectionId: sectionId,
      ),
    ),
  );
}

class RelatedDocumentsHomePage extends StatelessWidget {
  const RelatedDocumentsHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('相关文档')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '文档中心',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '页面正文会直接读取文档资源中的 Word 内容，目录也会根据 Word 标题自动生成。右上角菜单可下载 PDF 或 Word。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (var index = 0;
              index < relatedDocumentDefinitions.length;
              index++)
            Padding(
              padding: EdgeInsets.only(
                bottom: index == relatedDocumentDefinitions.length - 1 ? 0 : 14,
              ),
              child: _RelatedDocumentCard(
                definition: relatedDocumentDefinitions[index],
              ),
            ),
        ],
      ),
    );
  }
}

class RelatedDocumentPage extends StatefulWidget {
  const RelatedDocumentPage({
    super.key,
    required this.definition,
    this.initialSectionId,
  });

  final RelatedDocumentDefinition definition;
  final String? initialSectionId;

  @override
  State<RelatedDocumentPage> createState() => _RelatedDocumentPageState();
}

class _RelatedDocumentPageState extends State<RelatedDocumentPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};
  Future<ResolvedRelatedDocument>? _future;
  String? _localeCacheKey;
  bool _didJumpToInitialSection = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final localeCacheKey =
        '${widget.definition.id}:${locale.languageCode}:${locale.scriptCode ?? ''}:${locale.countryCode ?? ''}';
    if (_future == null || _localeCacheKey != localeCacheKey) {
      _localeCacheKey = localeCacheKey;
      _future = _loadResolvedDocument(context, widget.definition);
      _didJumpToInitialSection = false;
      _sectionKeys.clear();
    }
  }

  GlobalKey _keyForSection(String sectionId) {
    return _sectionKeys.putIfAbsent(
      sectionId,
      () => GlobalKey(debugLabel: 'doc_section_$sectionId'),
    );
  }

  void _jumpToSection(String sectionId, {bool allowRetry = true}) {
    final targetContext = _sectionKeys[sectionId]?.currentContext;
    if (targetContext == null) {
      if (!allowRetry) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToSection(sectionId, allowRetry: false);
        }
      });
      return;
    }
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.08,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _scheduleInitialJump(ResolvedRelatedDocument document) {
    final initialSectionId = widget.initialSectionId;
    if (_didJumpToInitialSection ||
        initialSectionId == null ||
        initialSectionId.isEmpty ||
        document.sections.every((section) => section.id != initialSectionId)) {
      return;
    }
    _didJumpToInitialSection = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _jumpToSection(initialSectionId);
      }
    });
  }

  Future<void> _saveAssetFile({
    required String assetPath,
    required String fileName,
    required String formatLabel,
  }) async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '下载 $fileName',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$formatLabel 已保存到：$savedPath')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未找到文件资源：$assetPath')),
      );
    }
  }

  Widget _buildSidebar(ResolvedRelatedDocument document,
      {bool forDrawer = false}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final child = _SurfacePanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.toc_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Text(
                '目录',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: document.sections.isEmpty
                ? Center(
                    child: Text(
                      '当前文档没有识别到标题结构',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: document.sections.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final section = document.sections[index];
                      final indent = ((section.level - 1).clamp(0, 3)) * 10.0;
                      return Padding(
                        padding: EdgeInsets.only(left: indent),
                        child: ListTile(
                          tileColor: colorScheme.surfaceContainerHighest,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          leading: const Icon(Icons.subdirectory_arrow_right),
                          title: Text(_normalizeSectionTitle(section.title)),
                          onTap: () {
                            if (forDrawer) {
                              Navigator.of(context).maybePop();
                              Future.delayed(
                                const Duration(milliseconds: 180),
                                () {
                                  if (mounted) {
                                    _jumpToSection(section.id);
                                  }
                                },
                              );
                            } else {
                              _jumpToSection(section.id);
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    if (!forDrawer) return child;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Material(
            color: _surfaceColor(context),
            child: SizedBox.expand(child: child),
          ),
        ),
      ),
    );
  }

  List<PopupMenuEntry<_RelatedDownloadType>> _buildDownloadMenuItems(
    ResolvedRelatedDocument document,
  ) {
    return <PopupMenuEntry<_RelatedDownloadType>>[
      if (document.resolvedPdfAssetPath != null)
        const PopupMenuItem<_RelatedDownloadType>(
          value: _RelatedDownloadType.pdf,
          child: Text('PDF下载'),
        ),
      if (document.resolvedDocxAssetPath != null)
        const PopupMenuItem<_RelatedDownloadType>(
          value: _RelatedDownloadType.word,
          child: Text('Word下载'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<ResolvedRelatedDocument>(
      future: _future,
      builder: (context, snapshot) {
        final document = snapshot.data;
        if (document != null) {
          _scheduleInitialJump(document);
        }
        final isWideLayout = MediaQuery.sizeOf(context).width >= 960;
        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: theme.brightness == Brightness.dark
              ? Colors.black
              : const Color(0xFFF2F2F7),
          endDrawer: document == null || isWideLayout
              ? null
              : Drawer(
                  backgroundColor: _surfaceColor(context),
                  child: _buildSidebar(document, forDrawer: true),
                ),
          appBar: AppBar(
            title: Text(widget.definition.title),
            actions: [
              if (document != null && !isWideLayout)
                IconButton(
                  tooltip: '目录',
                  onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
                  icon: const Icon(Icons.toc_outlined),
                ),
              if (document != null &&
                  (document.resolvedPdfAssetPath != null ||
                      document.resolvedDocxAssetPath != null))
                PopupMenuButton<_RelatedDownloadType>(
                  tooltip: '更多',
                  onSelected: (type) {
                    switch (type) {
                      case _RelatedDownloadType.pdf:
                        final path = document.resolvedPdfAssetPath;
                        if (path == null) return;
                        _saveAssetFile(
                          assetPath: path,
                          fileName: path.split('/').last,
                          formatLabel: 'PDF',
                        );
                      case _RelatedDownloadType.word:
                        final path = document.resolvedDocxAssetPath;
                        if (path == null) return;
                        _saveAssetFile(
                          assetPath: path,
                          fileName: path.split('/').last,
                          formatLabel: 'Word',
                        );
                    }
                  },
                  itemBuilder: (context) => _buildDownloadMenuItems(document),
                ),
            ],
          ),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : snapshot.hasError
                  ? _DocumentLoadError(
                      title: widget.definition.title,
                      message: '文档解析失败，请检查 Word 文件是否损坏。',
                    )
                  : document == null
                      ? _DocumentLoadError(
                          title: widget.definition.title,
                          message: '未加载到文档内容。',
                        )
                      : _DocumentView(
                          document: document,
                          keyForSection: _keyForSection,
                          sidebar:
                              isWideLayout ? _buildSidebar(document) : null,
                        ),
        );
      },
    );
  }
}

class _DocumentView extends StatelessWidget {
  const _DocumentView({
    required this.document,
    required this.keyForSection,
    this.sidebar,
  });

  final ResolvedRelatedDocument document;
  final GlobalKey Function(String sectionId) keyForSection;
  final Widget? sidebar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final groupedSections = _groupDocumentBlocks(document);
    final contentChildren = <Widget>[
      _SurfacePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              document.definition.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              document.definition.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MetaChip(label: '更新时间 ${document.definition.updatedAt}'),
                if (document.resolvedPdfAssetPath != null)
                  _MetaChip(
                    label:
                        'PDF: ${document.resolvedPdfAssetPath!.split('/').last}',
                  ),
                if (document.resolvedDocxAssetPath != null)
                  _MetaChip(
                    label:
                        'Word: ${document.resolvedDocxAssetPath!.split('/').last}',
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (sidebar == null)
        _SurfacePanel(
          child: Row(
            children: [
              Icon(Icons.toc_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '可以点击右上角的目录按钮，快速定位到想看的章节。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (sidebar == null) const SizedBox(height: 14),
      if (!document.hasRenderableContent)
        _SurfacePanel(
          child: Text(
            document.missingDocx
                ? '当前没有可读取的 Word 文件。把对应的 .docx 放到资源目录后，这里会自动展示真实正文。'
                : '文档中没有解析出可展示的正文内容。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.7,
            ),
          ),
        ),
    ];

    for (final section in groupedSections) {
      final key =
          section.sectionId == null ? null : keyForSection(section.sectionId!);
      contentChildren.add(
        Container(
          key: key,
          child: _SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section.title != null) ...[
                  Text(
                    section.title!,
                    style: _paragraphTextStyle(
                      theme,
                      headingLevel: section.headingLevel,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                for (var index = 0; index < section.blocks.length; index++) ...[
                  if (section.blocks[index]
                      case final RelatedDocumentParagraphBlock paragraph)
                    Text(
                      paragraph.text,
                      style: _paragraphTextStyle(theme, headingLevel: null),
                    )
                  else if (section.blocks[index]
                      case final RelatedDocumentTableBlock table)
                    _DocumentTable(block: table),
                  if (index < section.blocks.length - 1)
                    const SizedBox(height: 14),
                ],
              ],
            ),
          ),
        ),
      );
      contentChildren.add(const SizedBox(height: 14));
    }

    final contentList = SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: contentChildren,
        ),
      ),
    );

    if (sidebar == null) return contentList;
    return Row(
      children: [
        Expanded(child: contentList),
        SizedBox(
          width: 300,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
            child: sidebar,
          ),
        ),
      ],
    );
  }
}

class _DocumentLoadError extends StatelessWidget {
  const _DocumentLoadError({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _SurfacePanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.description_outlined,
                size: 40,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RelatedDocumentCard extends StatelessWidget {
  const _RelatedDocumentCard({required this.definition});

  final RelatedDocumentDefinition definition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return FutureBuilder<ResolvedRelatedDocumentAssets>(
      future: _resolveDocumentAssets(context, definition),
      builder: (context, snapshot) {
        final assets = snapshot.data;
        final supportLabel = switch ((
          assets?.resolvedPdfAssetPath != null,
          assets?.resolvedDocxAssetPath != null
        )) {
          (true, true) => '支持 PDF / Word',
          (true, false) => '支持 PDF',
          (false, true) => '支持 Word',
          _ => '等待资源文件',
        };
        return DecoratedBox(
          decoration: BoxDecoration(
            color: _surfaceColor(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => RelatedDocumentPage(definition: definition),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.menu_book_outlined,
                          color: colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          definition.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    definition.subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MetaChip(label: '更新时间 ${definition.updatedAt}'),
                      _MetaChip(label: supportLabel),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DocumentTable extends StatelessWidget {
  const _DocumentTable({required this.block});

  final RelatedDocumentTableBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxColumns = block.rows.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    final normalizedRows = block.rows
        .map(
          (row) => row.length == maxColumns
              ? row
              : <String>[
                  ...row,
                  ...List<String>.filled(maxColumns - row.length, '')
                ],
        )
        .toList(growable: false);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 520),
        child: Table(
          border: TableBorder.all(
            color: colorScheme.outlineVariant,
            borderRadius: BorderRadius.circular(12),
          ),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: {
            for (var index = 0; index < maxColumns; index++)
              index: const IntrinsicColumnWidth(),
          },
          children: [
            for (var rowIndex = 0; rowIndex < normalizedRows.length; rowIndex++)
              TableRow(
                decoration: BoxDecoration(
                  color: rowIndex == 0
                      ? colorScheme.surfaceContainerHighest
                      : Colors.transparent,
                ),
                children: [
                  for (final cell in normalizedRows[rowIndex])
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        cell,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight:
                              rowIndex == 0 ? FontWeight.w700 : FontWeight.w500,
                          height: 1.55,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SurfacePanel extends StatelessWidget {
  const _SurfacePanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _surfaceColor(context),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class RelatedDocumentDefinition {
  const RelatedDocumentDefinition({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.updatedAt,
    required this.pdfAssetPath,
    required this.docxAssetPath,
    this.anchors = const <RelatedDocumentAnchor>[],
  });

  final String id;
  final String title;
  final String subtitle;
  final String updatedAt;
  final String? pdfAssetPath;
  final String? docxAssetPath;
  final List<RelatedDocumentAnchor> anchors;
}

class RelatedDocumentAnchor {
  const RelatedDocumentAnchor({
    required this.id,
    this.keywords = const <String>[],
    this.fallbackHeadingIndex,
  });

  final String id;
  final List<String> keywords;
  final int? fallbackHeadingIndex;
}

class ResolvedRelatedDocumentAssets {
  const ResolvedRelatedDocumentAssets({
    required this.resolvedPdfAssetPath,
    required this.resolvedDocxAssetPath,
  });

  final String? resolvedPdfAssetPath;
  final String? resolvedDocxAssetPath;
}

class ResolvedRelatedDocument extends ResolvedRelatedDocumentAssets {
  const ResolvedRelatedDocument({
    required super.resolvedPdfAssetPath,
    required super.resolvedDocxAssetPath,
    required this.definition,
    required this.blocks,
    required this.sections,
  });

  final RelatedDocumentDefinition definition;
  final List<RelatedDocumentBlock> blocks;
  final List<RelatedDocumentSection> sections;

  bool get missingDocx => resolvedDocxAssetPath == null;
  bool get hasRenderableContent => blocks.isNotEmpty;
}

class RelatedDocumentSection {
  const RelatedDocumentSection({
    required this.id,
    required this.title,
    required this.level,
  });

  final String id;
  final String title;
  final int level;
}

class _GroupedDocumentSection {
  const _GroupedDocumentSection({
    required this.title,
    required this.sectionId,
    required this.headingLevel,
    required this.blocks,
  });

  final String? title;
  final String? sectionId;
  final int? headingLevel;
  final List<RelatedDocumentBlock> blocks;
}

sealed class RelatedDocumentBlock {
  const RelatedDocumentBlock();
}

class RelatedDocumentParagraphBlock extends RelatedDocumentBlock {
  const RelatedDocumentParagraphBlock({
    required this.text,
    this.headingLevel,
    this.sectionId,
  });

  final String text;
  final int? headingLevel;
  final String? sectionId;
}

class RelatedDocumentTableBlock extends RelatedDocumentBlock {
  const RelatedDocumentTableBlock({required this.rows});

  final List<List<String>> rows;
}

enum _RelatedDownloadType { pdf, word }

const String _wordNamespace =
    'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

Future<ResolvedRelatedDocument> _loadResolvedDocument(
  BuildContext context,
  RelatedDocumentDefinition definition,
) async {
  final assets = await _resolveDocumentAssets(context, definition);
  final resolvedDocxAssetPath = assets.resolvedDocxAssetPath;
  if (resolvedDocxAssetPath == null) {
    return ResolvedRelatedDocument(
      resolvedPdfAssetPath: assets.resolvedPdfAssetPath,
      resolvedDocxAssetPath: null,
      definition: definition,
      blocks: const <RelatedDocumentBlock>[],
      sections: const <RelatedDocumentSection>[],
    );
  }

  final data = await rootBundle.load(resolvedDocxAssetPath);
  final bytes = data.buffer.asUint8List();
  final parsed = _parseDocx(bytes, definition);
  return ResolvedRelatedDocument(
    resolvedPdfAssetPath: assets.resolvedPdfAssetPath,
    resolvedDocxAssetPath: resolvedDocxAssetPath,
    definition: definition,
    blocks: parsed.blocks,
    sections: parsed.sections,
  );
}

Future<ResolvedRelatedDocumentAssets> _resolveDocumentAssets(
  BuildContext context,
  RelatedDocumentDefinition definition,
) async {
  final language = AppLanguage.resolve(Localizations.localeOf(context));
  return ResolvedRelatedDocumentAssets(
    resolvedPdfAssetPath:
        await _resolveLocalizedAssetPath(language, definition.pdfAssetPath),
    resolvedDocxAssetPath:
        await _resolveLocalizedAssetPath(language, definition.docxAssetPath),
  );
}

Future<String?> _resolveLocalizedAssetPath(
  AppLanguage language,
  String? baseAssetPath,
) async {
  if (baseAssetPath == null || baseAssetPath.isEmpty) return null;
  final assetKeys = await _loadAssetManifestKeys();
  final suffix = switch (language) {
    AppLanguage.simplifiedChinese => '',
    AppLanguage.traditionalChinese => '_zh-Hant',
    AppLanguage.english => '_en',
    AppLanguage.japanese => '_ja',
  };
  final candidates = <String>[
    if (suffix.isNotEmpty) _appendAssetSuffix(baseAssetPath, suffix),
    baseAssetPath,
  ];
  if (assetKeys.isNotEmpty) {
    for (final candidate in candidates) {
      if (assetKeys.contains(candidate)) {
        return candidate;
      }
    }
  }
  for (final candidate in candidates) {
    if (await _assetCanLoad(candidate)) {
      return candidate;
    }
  }
  return null;
}

Future<bool> _assetCanLoad(String assetPath) async {
  try {
    await rootBundle.load(assetPath);
    return true;
  } catch (_) {
    return false;
  }
}

Future<Set<String>> _loadAssetManifestKeys() async {
  if (_assetManifestKeysFuture != null) {
    return _assetManifestKeysFuture!;
  }
  _assetManifestKeysFuture = () async {
    try {
      final raw = await rootBundle.loadString('AssetManifest.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded.keys.toSet();
      }
    } catch (_) {}
    return <String>{};
  }();
  return _assetManifestKeysFuture!;
}

Future<Set<String>>? _assetManifestKeysFuture;

String _appendAssetSuffix(String path, String suffix) {
  if (path.contains('_zh-Hant.') ||
      path.contains('_en.') ||
      path.contains('_ja.')) {
    return path;
  }
  final dotIndex = path.lastIndexOf('.');
  if (dotIndex <= 0) return path;
  return '${path.substring(0, dotIndex)}$suffix${path.substring(dotIndex)}';
}

_ParsedDocx _parseDocx(
  List<int> bytes,
  RelatedDocumentDefinition definition,
) {
  final archive = ZipDecoder().decodeBytes(bytes, verify: false);
  final documentFile = archive.files.firstWhere(
    (file) => file.name == 'word/document.xml',
    orElse: () => throw StateError('word/document.xml not found'),
  );
  final xmlBytes = documentFile.content as List<int>;
  final xml = utf8.decode(xmlBytes);
  final doc = XmlDocument.parse(xml);
  final body = doc.rootElement
      .findAllElements(
        'body',
        namespace: _wordNamespace,
      )
      .first;

  final blocks = <RelatedDocumentBlock>[];
  final sections = <RelatedDocumentSection>[];
  final usedSectionIds = <String>{};
  var headingIndex = 0;

  for (final child in body.childElements) {
    if (child.name.local == 'p') {
      final paragraphText = _extractParagraphText(child);
      if (paragraphText.isEmpty) continue;
      final headingLevel = _extractHeadingLevel(child);
      String? sectionId;
      if (headingLevel != null) {
        sectionId = _resolveSectionId(
          definition,
          paragraphText,
          headingIndex,
          usedSectionIds,
        );
        sections.add(
          RelatedDocumentSection(
            id: sectionId,
            title: _normalizeSectionTitle(paragraphText),
            level: headingLevel,
          ),
        );
        headingIndex += 1;
      }
      blocks.add(
        RelatedDocumentParagraphBlock(
          text: paragraphText,
          headingLevel: headingLevel,
          sectionId: sectionId,
        ),
      );
      continue;
    }

    if (child.name.local == 'tbl') {
      final rows = _extractTableRows(child);
      if (rows.isEmpty) continue;
      blocks.add(RelatedDocumentTableBlock(rows: rows));
    }
  }

  if (sections.isEmpty && blocks.isNotEmpty) {
    final sectionId = definition.anchors.isEmpty
        ? 'document_start'
        : definition.anchors.first.id;
    return _ParsedDocx(
      blocks: <RelatedDocumentBlock>[
        RelatedDocumentParagraphBlock(
          text: definition.title,
          headingLevel: 1,
          sectionId: sectionId,
        ),
        ...blocks,
      ],
      sections: <RelatedDocumentSection>[
        RelatedDocumentSection(
          id: sectionId,
          title: '全文',
          level: 1,
        ),
      ],
    );
  }

  return _ParsedDocx(blocks: blocks, sections: sections);
}

String _extractParagraphText(XmlElement paragraph) {
  final buffer = StringBuffer();
  for (final node in paragraph.descendants.whereType<XmlNode>()) {
    if (node is! XmlElement) continue;
    if (node.name.local == 't') {
      buffer.write(node.innerText);
    } else if (node.name.local == 'tab') {
      buffer.write('  ');
    } else if (node.name.local == 'br' || node.name.local == 'cr') {
      buffer.write('\n');
    }
  }
  return _normalizeBlockText(buffer.toString());
}

List<List<String>> _extractTableRows(XmlElement table) {
  final rows = <List<String>>[];
  for (final row in table.findElements('tr', namespace: _wordNamespace)) {
    final cells = <String>[];
    for (final cell in row.findElements('tc', namespace: _wordNamespace)) {
      final paragraphs = cell
          .findElements('p', namespace: _wordNamespace)
          .map(_extractParagraphText)
          .where((text) => text.isNotEmpty)
          .toList(growable: false);
      final text = paragraphs.join('\n');
      cells.add(text);
    }
    if (cells.any((cell) => cell.trim().isNotEmpty)) {
      rows.add(cells);
    }
  }
  return rows;
}

int? _extractHeadingLevel(XmlElement paragraph) {
  final styleElement = paragraph
      .findAllElements('pStyle', namespace: _wordNamespace)
      .cast<XmlElement?>()
      .firstWhere((_) => true, orElse: () => null);
  final styleValue = styleElement?.getAttribute(
    'val',
    namespace: _wordNamespace,
  );
  if (styleValue == null) return null;
  final match = RegExp(r'heading([1-6])', caseSensitive: false).firstMatch(
    styleValue,
  );
  return match == null ? null : int.tryParse(match.group(1)!);
}

String _resolveSectionId(
  RelatedDocumentDefinition definition,
  String headingText,
  int headingIndex,
  Set<String> usedSectionIds,
) {
  final normalizedHeading = _normalizeLookupKey(headingText);
  for (final anchor in definition.anchors) {
    final matchedByKeyword = anchor.keywords.any(
      (keyword) => normalizedHeading.contains(_normalizeLookupKey(keyword)),
    );
    final matchedByOrder = anchor.fallbackHeadingIndex == headingIndex;
    if (matchedByKeyword || matchedByOrder) {
      return _dedupeSectionId(anchor.id, usedSectionIds);
    }
  }
  return _dedupeSectionId('section_${headingIndex + 1}', usedSectionIds);
}

String _dedupeSectionId(String baseId, Set<String> usedSectionIds) {
  if (!usedSectionIds.contains(baseId)) {
    usedSectionIds.add(baseId);
    return baseId;
  }
  var suffix = 2;
  while (usedSectionIds.contains('${baseId}_$suffix')) {
    suffix += 1;
  }
  final nextId = '${baseId}_$suffix';
  usedSectionIds.add(nextId);
  return nextId;
}

String _normalizeLookupKey(String value) {
  return value.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9\u4e00-\u9fff\u3040-\u30ff]+'),
        '',
      );
}

String _normalizeBlockText(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);
  return lines.join('\n');
}

String _normalizeSectionTitle(String text) {
  return text.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

TextStyle? _paragraphTextStyle(
  ThemeData theme, {
  required int? headingLevel,
}) {
  if (headingLevel == null) {
    return theme.textTheme.bodyMedium?.copyWith(height: 1.7);
  }
  return switch (headingLevel) {
    1 => theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
    2 => theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    _ => theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
  };
}

Color _surfaceColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1C1C1E)
      : Colors.white;
}

class _ParsedDocx {
  const _ParsedDocx({
    required this.blocks,
    required this.sections,
  });

  final List<RelatedDocumentBlock> blocks;
  final List<RelatedDocumentSection> sections;
}

List<_GroupedDocumentSection> _groupDocumentBlocks(
  ResolvedRelatedDocument document,
) {
  final grouped = <_GroupedDocumentSection>[];
  String? currentTitle;
  String? currentSectionId;
  int? currentHeadingLevel;
  var currentBlocks = <RelatedDocumentBlock>[];

  void flush() {
    if (currentTitle == null && currentBlocks.isEmpty) return;
    grouped.add(
      _GroupedDocumentSection(
        title: currentTitle,
        sectionId: currentSectionId,
        headingLevel: currentHeadingLevel,
        blocks: List<RelatedDocumentBlock>.from(currentBlocks),
      ),
    );
    currentTitle = null;
    currentSectionId = null;
    currentHeadingLevel = null;
    currentBlocks = <RelatedDocumentBlock>[];
  }

  for (final block in document.blocks) {
    if (block is RelatedDocumentParagraphBlock && block.headingLevel != null) {
      flush();
      currentTitle = _normalizeSectionTitle(block.text);
      currentSectionId = block.sectionId;
      currentHeadingLevel = block.headingLevel;
      continue;
    }
    currentBlocks.add(block);
  }
  flush();
  return grouped;
}
