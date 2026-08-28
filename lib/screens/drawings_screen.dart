import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdfx/pdfx.dart';
import '../providers/project_provider.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';

/// 図面PDFの複数読み込み・一覧・プレビュー画面
class DrawingsScreen extends StatelessWidget {
  const DrawingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final pdfs = provider.currentPdfs;

    return Scaffold(
      appBar: AppBar(title: const Text('図面PDF')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final skipped = await context.read<ProjectProvider>().pickAndAddPdfs();
          if (skipped.isNotEmpty && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '容量が大きすぎるため取り込めませんでした(上限50MB): ${skipped.join('、')}',
                ),
                backgroundColor: Colors.redAccent,
              ),
            );
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('PDFを追加'),
      ),
      body: pdfs.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.picture_as_pdf_outlined,
                      size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text('図面PDFがまだありません',
                      style: TextStyle(color: Colors.grey.shade600)),
                  const SizedBox(height: 6),
                  Text('右下の「PDFを追加」から複数選択できます',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: pdfs.length,
              itemBuilder: (context, index) {
                final pdf = pdfs[index];
                final markerCount = provider.markersForPdf(pdf.id).length;
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 32),
                    title: Text(pdf.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '追加日: ${pdf.addedAt.year}/${pdf.addedAt.month}/${pdf.addedAt.day}'
                      '  ・${pdf.sizeLabel}'
                      '${markerCount > 0 ? '  ・指摘 $markerCount件' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('削除確認'),
                            content: Text('「${pdf.fileName}」を削除しますか?\n(配置した指摘番号も削除されます)'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
                              ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          await context.read<ProjectProvider>().removePdf(pdf.id);
                        }
                      },
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => _PdfPreviewScreen(pdf: pdf)),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}

/// PDFプレビュー画面。ページをタップすると番号付きの指摘マーカーを配置できる。
class _PdfPreviewScreen extends StatefulWidget {
  final DrawingPdf pdf;
  const _PdfPreviewScreen({required this.pdf});

  @override
  State<_PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<_PdfPreviewScreen> {
  PdfDocument? _document;
  int _pageIndex = 1; // 1始まり
  bool _loading = true;
  String? _error;
  bool _markerMode = true; // true: タップでマーカー追加 / false: 表示のみ(拡大縮小優先)

  final Map<int, PdfPageImage> _renderedPages = {};

  @override
  void initState() {
    super.initState();
    _openDocument();
  }

  Future<void> _openDocument() async {
    try {
      if (widget.pdf.bytes.isEmpty) {
        throw Exception('PDFデータが空です');
      }
      final doc = await PdfDocument.openData(widget.pdf.bytes);
      if (!mounted) return;
      setState(() {
        _document = doc;
        _loading = false;
      });
      await _renderPage(1);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'PDFの読み込みに失敗しました: $e';
        _loading = false;
      });
    }
  }

  Future<void> _renderPage(int pageNumber) async {
    if (_renderedPages.containsKey(pageNumber)) return;
    final doc = _document;
    if (doc == null) return;
    final page = await doc.getPage(pageNumber);
    // 画面表示に十分な解像度でレンダリング(過大なメモリ使用を避けつつ精細に表示)
    const targetLongSide = 1600.0;
    final scale = targetLongSide / (page.width > page.height ? page.width : page.height);
    final renderWidth = page.width * scale;
    final renderHeight = page.height * scale;
    final image = await page.render(
      width: renderWidth,
      height: renderHeight,
      format: PdfPageImageFormat.png,
    );
    await page.close();
    if (!mounted) return;
    if (image != null) {
      setState(() {
        _renderedPages[pageNumber] = image;
      });
    }
  }

  @override
  void dispose() {
    _document?.close();
    super.dispose();
  }

  Future<void> _goToPage(int newPage) async {
    final doc = _document;
    if (doc == null) return;
    if (newPage < 1 || newPage > doc.pagesCount) return;
    setState(() => _pageIndex = newPage);
    await _renderPage(newPage);
  }

  Future<void> _onTapAddMarker(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    final nextNumber = provider.nextMarkerNumber(widget.pdf.id);
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFF1565C0),
              child: Text('$nextNumber',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
            const Text('番号を配置'),
          ],
        ),
        content: TextField(
          controller: noteController,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '指摘内容(任意)',
            hintText: '例: クロス破れ、傷あり など',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('配置する')),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await provider.addMarker(
        pdfId: widget.pdf.id,
        pageNumber: _pageIndex,
        dx: dx,
        dy: dy,
        note: noteController.text.trim(),
      );
    }
  }

  Future<void> _onTapMarker(PdfMarker marker) async {
    final provider = context.read<ProjectProvider>();
    final noteController = TextEditingController(text: marker.note);

    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFF1565C0),
              child: Text('${marker.number}',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
            const Text('指摘内容を編集'),
          ],
        ),
        content: TextField(
          controller: noteController,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '指摘内容',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('削除', style: TextStyle(color: Colors.redAccent)),
          ),
          TextButton(onPressed: () => Navigator.pop(context, 'cancel'), child: const Text('閉じる')),
          ElevatedButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('保存')),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'save') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
    } else if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('削除確認'),
          content: Text('番号${marker.number}を削除しますか?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
          ],
        ),
      );
      if (ok == true && mounted) {
        await provider.removeMarker(marker.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final doc = _document;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pdf.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _markerMode ? '番号配置モード:ON' : '番号配置モード:OFF(表示のみ)',
            icon: Icon(_markerMode ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => setState(() => _markerMode = !_markerMode),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFE3F0FF),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            _markerMode ? Icons.touch_app : Icons.pan_tool_alt_outlined,
                            size: 16,
                            color: const Color(0xFF1565C0),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _markerMode
                                  ? '図面をタップすると番号を配置できます'
                                  : 'ピンのアイコンをタップすると配置モードに戻ります(今はピンチで拡大縮小のみ)',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF1565C0)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _buildPageView(provider),
                    ),
                    if (doc != null && doc.pagesCount > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        color: Colors.white,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: _pageIndex > 1 ? () => _goToPage(_pageIndex - 1) : null,
                            ),
                            Text('$_pageIndex / ${doc.pagesCount} ページ'),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: _pageIndex < doc.pagesCount ? () => _goToPage(_pageIndex + 1) : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _buildPageView(ProjectProvider provider) {
    final pageImage = _renderedPages[_pageIndex];
    if (pageImage == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final markers = provider
        .markersForPdf(widget.pdf.id)
        .where((m) => m.pageNumber == _pageIndex)
        .toList();

    final imgW = (pageImage.width ?? 1).toDouble();
    final imgH = (pageImage.height ?? 1).toDouble();
    final aspect = imgW / imgH;

    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 4.0,
      child: Center(
        child: AspectRatio(
          aspectRatio: aspect,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: _markerMode
                    ? (details) {
                        final dx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
                        final dy = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
                        _onTapAddMarker(dx, dy);
                      }
                    : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Image.memory(
                      pageImage.bytes,
                      width: size.width,
                      height: size.height,
                      fit: BoxFit.fill,
                    ),
                    ...markers.map((m) => Positioned(
                          left: m.dx * size.width - 14,
                          top: m.dy * size.height - 14,
                          child: _MarkerPin(
                            marker: m,
                            onTap: () => _onTapMarker(m),
                          ),
                        )),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 図面上に表示する番号付きピン
class _MarkerPin extends StatelessWidget {
  final PdfMarker marker;
  final VoidCallback onTap;
  const _MarkerPin({required this.marker, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: const Color(0xFFE53935),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [
            BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          '${marker.number}',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
