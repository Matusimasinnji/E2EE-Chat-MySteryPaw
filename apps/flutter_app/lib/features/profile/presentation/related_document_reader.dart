import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const List<_RelatedDocumentEntry> _sharedRelatedDocumentEntries =
    <_RelatedDocumentEntry>[
  _RelatedDocumentEntry(
    title: '免责声明与服务边界',
    subtitle: '项目定位、非承诺事项、地区边界与使用前提',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/disclaimer_service_boundary.pdf',
    docxAssetPath: 'assets/about/disclaimer_service_boundary.docx',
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

Future<void> openRelatedDocumentChapter(
  BuildContext context, {
  required int documentIndex,
  required String sectionId,
}) async {
  if (documentIndex < 0 || documentIndex >= _sharedRelatedDocumentEntries.length) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => _RelatedDocumentReaderPage(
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

class _RelatedDocumentReaderPageState extends State<_RelatedDocumentReaderPage> {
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
                    assetPath: document.pdfAssetPath,
                    fileName: document.pdfFileName,
                    formatLabel: 'PDF',
                  );
                case _RelatedDocumentDownloadType.word:
                  _saveAssetFile(
                    assetPath: document.docxAssetPath,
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
  final String pdfAssetPath;
  final String docxAssetPath;
  final List<_RelatedDocumentSection> sections;

  String get pdfFileName => pdfAssetPath.split('/').last;
  String get docxFileName => docxAssetPath.split('/').last;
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
