import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdfx/pdfx.dart';
import '../providers/project_provider.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import '../widgets/marker_annotated_image.dart';

/// 図面PDF・写真の複数読み込み・一覧・プレビュー画面
class DrawingsScreen extends StatelessWidget {
  const DrawingsScreen({super.key});

  Future<void> _addPdf(BuildContext context) async {
    final skipped = await context.read<ProjectProvider>().pickAndAddPdfs();
    if (skipped.isNotEmpty && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('容量が大きすぎるため取り込めませんでした(上限50MB): ${skipped.join('、')}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _takePhoto(BuildContext context) async {
    try {
      final skipped = await context.read<ProjectProvider>().takePhotoAndAdd();
      if (skipped.isNotEmpty && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('容量が大きすぎるため取り込めませんでした(上限50MB): ${skipped.join('、')}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('カメラを起動できませんでした: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _pickPhotosFromGallery(BuildContext context) async {
    try {
      final skipped = await context.read<ProjectProvider>().pickPhotosFromGalleryAndAdd();
      if (skipped.isNotEmpty && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('容量が大きすぎるため取り込めませんでした(上限50MB): ${skipped.join('、')}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('写真を選択できませんでした: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showAddSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Colors.redAccent),
              title: const Text('PDFファイルを追加'),
              subtitle: const Text('図面のPDFファイルを選択します(複数選択可)'),
              onTap: () {
                Navigator.pop(sheetContext);
                _addPdf(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera, color: Color(0xFF1565C0)),
              title: const Text('カメラで撮影'),
              subtitle: const Text('現場の写真を撮影して図面として追加します'),
              onTap: () {
                Navigator.pop(sheetContext);
                _takePhoto(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF1565C0)),
              title: const Text('写真ライブラリから選択'),
              subtitle: const Text('端末に保存済みの写真を選択します(複数選択可)'),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickPhotosFromGallery(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final drawings = provider.currentPdfs;

    return Scaffold(
      appBar: AppBar(title: const Text('図面・写真')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('追加'),
      ),
      body: drawings.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.picture_as_pdf_outlined,
                      size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text('図面PDF・写真がまだありません',
                      style: TextStyle(color: Colors.grey.shade600)),
                  const SizedBox(height: 6),
                  Text('右下の「追加」からPDF・カメラ撮影・写真選択ができます',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: drawings.length,
              itemBuilder: (context, index) {
                final item = drawings[index];
                final markerCount = provider.markersForPdf(item.id).length;
                return Card(
                  child: ListTile(
                    leading: item.isImage
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              item.bytes,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            ),
                          )
                        : const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 32),
                    title: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '追加日: ${item.addedAt.year}/${item.addedAt.month}/${item.addedAt.day}'
                      '  ・${item.sizeLabel}'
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
                            content: Text('「${item.fileName}」を削除しますか?\n(配置した指摘番号も削除されます)'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
                              ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          await context.read<ProjectProvider>().removePdf(item.id);
                        }
                      },
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => item.isImage
                              ? _PhotoPreviewScreen(drawing: item)
                              : _PdfPreviewScreen(pdf: item),
                        ),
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

    final result = await showMarkerEditDialog(
      context,
      marker: marker,
      noteController: noteController,
    );

    if (!mounted || result == null) return;
    if (result.action == 'save') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: result.color, size: result.size);
    } else if (result.action == 'reset_label') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: result.color, size: result.size);
      await provider.resetMarkerLabelOffset(marker.id);
    } else if (result.action == 'delete') {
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
                                  ? '図面をタップすると番号を配置できます(番号や位置はドラッグで移動できます)'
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

    return MarkerAnnotatedImage(
      imageBytes: pageImage.bytes,
      aspectRatio: aspect,
      markers: markers,
      markerMode: _markerMode,
      onTapAddMarker: _onTapAddMarker,
      onTapMarker: _onTapMarker,
      onUpdateAnchor: (m, dx, dy) => provider.updateMarkerAnchorPosition(m.id, dx, dy),
      onUpdateLabelOffset: (m, dx, dy) => provider.updateMarkerLabelOffset(m.id, dx, dy),
    );
  }
}

/// 写真プレビュー画面。PDFと同様にタップして番号付きの指摘マーカーを配置できる。
/// 写真は単一ページとして扱う(pageNumberは常に1)。
class _PhotoPreviewScreen extends StatefulWidget {
  final DrawingPdf drawing;
  const _PhotoPreviewScreen({required this.drawing});

  @override
  State<_PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<_PhotoPreviewScreen> {
  bool _markerMode = true;
  double _aspectRatio = 1.0;
  bool _sizeResolved = false;

  @override
  void initState() {
    super.initState();
    _resolveImageSize();
  }

  Future<void> _resolveImageSize() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.drawing.bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();
      if (!mounted) return;
      setState(() {
        _aspectRatio = width / height;
        _sizeResolved = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _sizeResolved = true); // フォールバック(正方形扱い)
    }
  }

  Future<void> _onTapAddMarker(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    final nextNumber = provider.nextMarkerNumber(widget.drawing.id);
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
        pdfId: widget.drawing.id,
        pageNumber: 1,
        dx: dx,
        dy: dy,
        note: noteController.text.trim(),
      );
    }
  }

  Future<void> _onTapMarker(PdfMarker marker) async {
    final provider = context.read<ProjectProvider>();
    final noteController = TextEditingController(text: marker.note);

    final result = await showMarkerEditDialog(
      context,
      marker: marker,
      noteController: noteController,
    );

    if (!mounted || result == null) return;
    if (result.action == 'save') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: result.color, size: result.size);
    } else if (result.action == 'reset_label') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: result.color, size: result.size);
      await provider.resetMarkerLabelOffset(marker.id);
    } else if (result.action == 'delete') {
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
    final markers = provider
        .markersForPdf(widget.drawing.id)
        .where((m) => m.pageNumber == 1)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.drawing.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _markerMode ? '番号配置モード:ON' : '番号配置モード:OFF(表示のみ)',
            icon: Icon(_markerMode ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => setState(() => _markerMode = !_markerMode),
          ),
        ],
      ),
      body: !_sizeResolved
          ? const Center(child: CircularProgressIndicator())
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
                              ? '写真をタップすると番号を配置できます(番号や位置はドラッグで移動できます)'
                              : 'ピンのアイコンをタップすると配置モードに戻ります(今はピンチで拡大縮小のみ)',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF1565C0)),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: MarkerAnnotatedImage(
                    imageBytes: widget.drawing.bytes,
                    aspectRatio: _aspectRatio,
                    markers: markers,
                    markerMode: _markerMode,
                    onTapAddMarker: _onTapAddMarker,
                    onTapMarker: _onTapMarker,
                    onUpdateAnchor: (m, dx, dy) =>
                        provider.updateMarkerAnchorPosition(m.id, dx, dy),
                    onUpdateLabelOffset: (m, dx, dy) =>
                        provider.updateMarkerLabelOffset(m.id, dx, dy),
                  ),
                ),
              ],
            ),
    );
  }
}
