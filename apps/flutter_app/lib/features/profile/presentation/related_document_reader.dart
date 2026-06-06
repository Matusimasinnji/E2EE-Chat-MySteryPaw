// ignore_for_file: unused_element, unused_element_parameter

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/app_language.dart';

const List<_RelatedDocumentEntry> _sharedRelatedDocumentEntries =
    <_RelatedDocumentEntry>[
  _RelatedDocumentEntry(
    title: '免责声明与服务边界',
    subtitle: '项目定位、非承诺事项、地区边界与使用前提',
    updatedAt: '2026-06-06',
    pdfAssetPath: null,
    docxAssetPath: null,
    sections: <_RelatedDocumentSection>[
      _RelatedDocumentSection(
        id: 'positioning',
        title: '1. 项目定位',
        summary: '说明项目当前阶段、适用范围和整体定位。',
      ),
      _RelatedDocumentSection(
        id: 'non_commitments',
        title: '2. 非承诺事项',
        summary: '列出不构成会员、客服、技术支持、功能承诺等边界。',
      ),
      _RelatedDocumentSection(
        id: 'regional_scope',
        title: '3. 地区服务边界',
        summary: '说明官方服务对中国大陆地区用户不承诺支持或可用性。',
      ),
      _RelatedDocumentSection(
        id: 'compliance',
        title: '4. 合规与自担风险',
        summary: '提醒用户确认自身行为合法合规，并自行承担相应责任。',
      ),
    ],
  ),
  _RelatedDocumentEntry(
    title: '匿爪白皮书',
    subtitle: '产品目标、架构原则、安全边界与后续规划',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/nikua_whitepaper.pdf',
    docxAssetPath: 'assets/about/nikua_whitepaper.docx',
    sections: <_RelatedDocumentSection>[
      _RelatedDocumentSection(
        id: 'vision',
        title: '1. 产品目标',
        summary: '说明产品想解决的问题、目标人群和设计取向。',
      ),
      _RelatedDocumentSection(
        id: 'architecture',
        title: '2. 架构与数据流',
        summary: '介绍 Flutter 客户端、Worker 后端与同步/附件机制。',
      ),
      _RelatedDocumentSection(
        id: 'security',
        title: '3. 安全边界',
        summary: '解释当前 E2EE 范围、服务端职责和不应过度承诺的部分。',
      ),
      _RelatedDocumentSection(
        id: 'roadmap',
        title: '4. 路线与限制',
        summary: '记录当前限制、已知问题和后续演进方向。',
      ),
    ],
  ),
];

String? _resolveSharedDocumentAssetPath(
    BuildContext context, String? assetPath) {
  if (assetPath == null || assetPath.isEmpty) return null;
  if (!assetPath.contains('assets/about/nikua_whitepaper.')) {
    return assetPath;
  }
  final locale = Localizations.localeOf(context);
  final suffix = switch (AppLanguage.resolve(locale)) {
    AppLanguage.simplifiedChinese => '',
    AppLanguage.traditionalChinese => '_zh-Hant',
    AppLanguage.english => '_en',
    AppLanguage.japanese => '_ja',
  };
  if (suffix.isEmpty) return assetPath;
  final dotIndex = assetPath.lastIndexOf('.');
  if (dotIndex <= 0) return assetPath;
  return '${assetPath.substring(0, dotIndex)}$suffix${assetPath.substring(dotIndex)}';
}

Color _sharedDocumentSurfaceColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1C1C1E)
      : Colors.white;
}

Future<void> openRelatedDocumentChapter(
  BuildContext context, {
  required int documentIndex,
  required String sectionId,
}) async {
  if (documentIndex < 0 ||
      documentIndex >= _sharedRelatedDocumentEntries.length) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => _RelatedDocumentReaderPageV2(
        document: _sharedRelatedDocumentEntries[documentIndex],
        initialSectionId: sectionId,
      ),
    ),
  );
}

class _RelatedDocumentReaderPage extends StatefulWidget {
  const _RelatedDocumentReaderPage({
    required this.document,
    this.initialSectionId,
  });

  final _RelatedDocumentEntry document;
  final String? initialSectionId;

  @override
  State<_RelatedDocumentReaderPage> createState() =>
      _RelatedDocumentReaderPageState();
}

class _RelatedDocumentReaderPageState
    extends State<_RelatedDocumentReaderPage> {
  late final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{
    for (final section in widget.document.sections)
      section.id: GlobalKey(debugLabel: section.id),
  };

  @override
  void initState() {
    super.initState();
    final initialSectionId = widget.initialSectionId;
    if (initialSectionId != null && initialSectionId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToSection(initialSectionId);
        }
      });
    }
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
        dialogTitle: '下载$fileName',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$formatLabel已保存到：$savedPath')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未找到文件资源：$assetPath')),
      );
    }
  }

  void _jumpToSection(String sectionId) {
    final key = _sectionKeys[sectionId];
    final targetContext = key?.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.08,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final document = widget.document;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: Text(document.title),
        actions: [
          PopupMenuButton<_RelatedDocumentDownloadType>(
            tooltip: '更多',
            onSelected: (type) {
              switch (type) {
                case _RelatedDocumentDownloadType.pdf:
                  _saveAssetFile(
                    assetPath: document.pdfAssetPath ?? '',
                    fileName: document.pdfFileName,
                    formatLabel: 'PDF',
                  );
                case _RelatedDocumentDownloadType.word:
                  _saveAssetFile(
                    assetPath: document.docxAssetPath ?? '',
                    fileName: document.docxFileName,
                    formatLabel: 'Word',
                  );
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem<_RelatedDocumentDownloadType>(
                value: _RelatedDocumentDownloadType.pdf,
                child: Text('PDF下载'),
              ),
              PopupMenuItem<_RelatedDocumentDownloadType>(
                value: _RelatedDocumentDownloadType.word,
                child: Text('Word下载'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    document.title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    document.subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '目录',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final section in document.sections)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.subdirectory_arrow_right),
                      title: Text(section.title),
                      subtitle: Text(section.summary),
                      onTap: () => _jumpToSection(section.id),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final section in document.sections) ...[
            Card(
              key: _sectionKeys[section.id],
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      section.summary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.6,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _SharedDocumentSurfacePanel extends StatelessWidget {
  const _SharedDocumentSurfacePanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _sharedDocumentSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

class _RelatedDocumentReaderPageV2 extends StatefulWidget {
  const _RelatedDocumentReaderPageV2({
    required this.document,
    this.initialSectionId,
  });

  final _RelatedDocumentEntry document;
  final String? initialSectionId;

  @override
  State<_RelatedDocumentReaderPageV2> createState() =>
      _RelatedDocumentReaderPageV2State();
}

class _RelatedDocumentReaderPageV2State
    extends State<_RelatedDocumentReaderPageV2> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{
    for (final section in widget.document.sections)
      section.id: GlobalKey(debugLabel: 'shared_${section.id}'),
  };

  @override
  void initState() {
    super.initState();
    final initialSectionId = widget.initialSectionId;
    if (initialSectionId != null && initialSectionId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToSection(initialSectionId);
        }
      });
    }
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
        dialogTitle: '涓嬭浇$fileName',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$formatLabel宸蹭繚瀛樺埌锛?savedPath')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('鏈壘鍒版枃浠惰祫婧愶細$assetPath')),
      );
    }
  }

  void _jumpToSection(String sectionId) {
    final targetContext = _sectionKeys[sectionId]?.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.08,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _openSectionFromSidebar(String sectionId) {
    Navigator.of(context).maybePop();
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) {
        _jumpToSection(sectionId);
      }
    });
  }

  Widget _buildSectionSidebar(
    BuildContext context,
    _RelatedDocumentEntry document, {
    bool forDrawer = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final panel = _SharedDocumentSurfacePanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.toc_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Text(
                '鐩綍',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.separated(
              itemCount: document.sections.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final section = document.sections[index];
                return ListTile(
                  tileColor: colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: const Icon(Icons.subdirectory_arrow_right),
                  title: Text(section.title),
                  subtitle: Text(
                    section.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => forDrawer
                      ? _openSectionFromSidebar(section.id)
                      : _jumpToSection(section.id),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (forDrawer) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox.expand(child: panel),
        ),
      );
    }
    return panel;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final document = widget.document;
    final resolvedPdfAssetPath =
        _resolveSharedDocumentAssetPath(context, document.pdfAssetPath);
    final resolvedDocxAssetPath =
        _resolveSharedDocumentAssetPath(context, document.docxAssetPath);
    final isWideLayout = MediaQuery.sizeOf(context).width >= 960;

    final contentChildren = <Widget>[
      _SharedDocumentSurfacePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              document.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              document.subtitle,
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
                if (resolvedPdfAssetPath != null)
                  _SharedMetaChip(
                    label: 'PDF: ${resolvedPdfAssetPath.split('/').last}',
                  ),
                if (resolvedDocxAssetPath != null)
                  _SharedMetaChip(
                    label: 'Word: ${resolvedDocxAssetPath.split('/').last}',
                  ),
                if (resolvedPdfAssetPath == null &&
                    resolvedDocxAssetPath == null)
                  const _SharedMetaChip(label: '暂无可下载文件'),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (!isWideLayout) ...[
        _SharedDocumentSurfacePanel(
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
        const SizedBox(height: 14),
      ],
    ];

    for (final section in document.sections) {
      contentChildren.add(
        Container(
          key: _sectionKeys[section.id],
          child: _SharedDocumentSurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  section.summary,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.6,
                    color: colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      contentChildren.add(const SizedBox(height: 14));
    }

    final contentList = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: contentChildren,
    );

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      endDrawer: isWideLayout
          ? null
          : Drawer(
              backgroundColor:
                  theme.brightness == Brightness.dark ? Colors.black : null,
              child: _buildSectionSidebar(context, document, forDrawer: true),
            ),
      appBar: AppBar(
        title: Text(document.title),
        actions: [
          if (!isWideLayout)
            IconButton(
              tooltip: '目录',
              onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
              icon: const Icon(Icons.toc_outlined),
            ),
          if (resolvedPdfAssetPath != null || resolvedDocxAssetPath != null)
            PopupMenuButton<_RelatedDocumentDownloadType>(
              tooltip: '更多',
              onSelected: (type) {
                switch (type) {
                  case _RelatedDocumentDownloadType.pdf:
                    if (resolvedPdfAssetPath == null) return;
                    _saveAssetFile(
                      assetPath: resolvedPdfAssetPath,
                      fileName: resolvedPdfAssetPath.split('/').last,
                      formatLabel: 'PDF',
                    );
                  case _RelatedDocumentDownloadType.word:
                    if (resolvedDocxAssetPath == null) return;
                    _saveAssetFile(
                      assetPath: resolvedDocxAssetPath,
                      fileName: resolvedDocxAssetPath.split('/').last,
                      formatLabel: 'Word',
                    );
                }
              },
              itemBuilder: (context) => [
                if (resolvedPdfAssetPath != null)
                  const PopupMenuItem<_RelatedDocumentDownloadType>(
                    value: _RelatedDocumentDownloadType.pdf,
                    child: Text('PDF下载'),
                  ),
                if (resolvedDocxAssetPath != null)
                  const PopupMenuItem<_RelatedDocumentDownloadType>(
                    value: _RelatedDocumentDownloadType.word,
                    child: Text('Word下载'),
                  ),
              ],
            ),
        ],
      ),
      body: isWideLayout
          ? Row(
              children: [
                Expanded(child: contentList),
                SizedBox(
                  width: 300,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                    child: _buildSectionSidebar(context, document),
                  ),
                ),
              ],
            )
          : contentList,
    );
  }
}

class _SharedMetaChip extends StatelessWidget {
  const _SharedMetaChip({required this.label});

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

enum _RelatedDocumentDownloadType { pdf, word }

class _RelatedDocumentEntry {
  const _RelatedDocumentEntry({
    required this.title,
    required this.subtitle,
    required this.updatedAt,
    required this.pdfAssetPath,
    required this.docxAssetPath,
    required this.sections,
  });

  final String title;
  final String subtitle;
  final String updatedAt;
  final String? pdfAssetPath;
  final String? docxAssetPath;
  final List<_RelatedDocumentSection> sections;

  String get pdfFileName => (pdfAssetPath ?? '').split('/').last;
  String get docxFileName => (docxAssetPath ?? '').split('/').last;
}

class _RelatedDocumentSection {
  const _RelatedDocumentSection({
    required this.id,
    required this.title,
    required this.summary,
  });

  final String id;
  final String title;
  final String summary;
}
