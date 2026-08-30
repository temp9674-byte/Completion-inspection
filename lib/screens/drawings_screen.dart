import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdfx/pdfx.dart';
import '../providers/project_provider.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';

/// 番号マーカーの色選択候補パレット
const List<int> _markerColorPalette = [
  0xFFE53935, // 赤(デフォルト)
  0xFF1565C0, // 青
  0xFF2E7D32, // 緑
  0xFFF57C00, // オレンジ
  0xFF8E24AA, // 紫
  0xFF00838F, // 青緑
  0xFFAD1457, // ピンク
  0xFF424242, // 黒(グレー)
];

/// 番号マーカーの大きさ選択候補(px)
const List<double> _markerSizeOptions = [20.0, 24.0, 28.0, 34.0, 40.0, 48.0];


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

  // ---- マーカーのドラッグ移動用の状態 ----
  // ドラッグ中は毎フレームHiveへ書き込まず、画面上のオフセットのみ更新して
  // ドラッグ終了時にまとめて保存する(パフォーマンス対策)。
  String? _draggingMarkerId;
  bool _draggingIsAnchor = false; // true: アンカー(タップ位置)をドラッグ中 / false: 番号ラベルをドラッグ中
  Offset _dragPixelDelta = Offset.zero;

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
    int selectedColor = marker.colorValue;
    double selectedSize = marker.size;

    final action = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: Color(selectedColor),
                child: Text('${marker.number}',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 10),
              const Expanded(child: Text('指摘内容を編集')),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: noteController,
                  autofocus: true,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: '指摘内容',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('番号の色', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _markerColorPalette.map((c) {
                    final isSelected = c == selectedColor;
                    return GestureDetector(
                      onTap: () => setStateDialog(() => selectedColor = c),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected ? Colors.black : Colors.white,
                            width: isSelected ? 2.5 : 1,
                          ),
                        ),
                        child: isSelected
                            ? const Icon(Icons.check, color: Colors.white, size: 16)
                            : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Text('番号の大きさ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _markerSizeOptions.map((s) {
                    final isSelected = (s - selectedSize).abs() < 0.5;
                    return GestureDetector(
                      onTap: () => setStateDialog(() => selectedSize = s),
                      child: Container(
                        width: s,
                        height: s,
                        decoration: BoxDecoration(
                          color: isSelected ? Color(selectedColor) : Colors.grey.shade300,
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(color: Colors.black, width: 2)
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${s.toInt()}',
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.black54,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, 'reset_label'),
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                  label: const Text('番号の位置をタップ地点に戻す'),
                ),
                const SizedBox(height: 4),
                Text(
                  '※ 番号ラベルはドラッグで移動できます。タップした位置(アンカー)は白丸で表示され、こちらもドラッグで微調整できます。',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('削除', style: TextStyle(color: Colors.redAccent)),
            ),
            TextButton(onPressed: () => Navigator.pop(context, 'cancel'), child: const Text('閉じる')),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;
    if (action == 'save') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: selectedColor, size: selectedSize);
    } else if (action == 'reset_label') {
      await provider.updateMarkerNote(marker.id, noteController.text.trim());
      await provider.updateMarkerStyle(marker.id, colorValue: selectedColor, size: selectedSize);
      await provider.resetMarkerLabelOffset(marker.id);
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

    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 4.0,
      // マーカー(アンカーやラベル)をドラッグしている間は、図面全体の
      // パン操作と競合しないように一時的に無効化する。
      panEnabled: _draggingMarkerId == null,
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
                    // アンカー〜ラベル間のリーダーライン(引き出し線)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _LeaderLinePainter(
                            markers: markers,
                            size: size,
                            draggingMarkerId: _draggingMarkerId,
                            draggingIsAnchor: _draggingIsAnchor,
                            dragPixelDelta: _dragPixelDelta,
                          ),
                        ),
                      ),
                    ),
                    for (final m in markers) ..._buildMarkerWidgets(m, size),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 1つのマーカーに対する「アンカー(タップ位置)」と「番号ラベル」の
  /// 2つのドラッグ可能ウィジェットを生成する。
  List<Widget> _buildMarkerWidgets(PdfMarker m, Size size) {
    Offset anchorPixel = Offset(m.dx * size.width, m.dy * size.height);
    Offset labelPixel = Offset(
      (m.dx + m.labelDx) * size.width,
      (m.dy + m.labelDy) * size.height,
    );

    final isDraggingThis = _draggingMarkerId == m.id;
    if (isDraggingThis) {
      if (_draggingIsAnchor) {
        // アンカーをドラッグ中は、ラベルも一緒に追従して移動する(相対オフセットを維持)
        anchorPixel += _dragPixelDelta;
        labelPixel += _dragPixelDelta;
      } else {
        labelPixel += _dragPixelDelta;
      }
    }

    const anchorDiameter = 16.0;

    return [
      // アンカー(最初にタップした位置)。白い小さな丸でラベルと区別する。
      Positioned(
        left: anchorPixel.dx - anchorDiameter / 2,
        top: anchorPixel.dy - anchorDiameter / 2,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onTapMarker(m),
          onPanStart: (_) {
            setState(() {
              _draggingMarkerId = m.id;
              _draggingIsAnchor = true;
              _dragPixelDelta = Offset.zero;
            });
          },
          onPanUpdate: (details) {
            setState(() => _dragPixelDelta += details.delta);
          },
          onPanEnd: (_) => _finishDrag(m, size),
          child: Container(
            width: anchorDiameter,
            height: anchorDiameter,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Color(m.colorValue), width: 2.5),
              boxShadow: const [
                BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1)),
              ],
            ),
          ),
        ),
      ),
      // 番号ラベル(自由に移動可能)
      Positioned(
        left: labelPixel.dx - m.size / 2,
        top: labelPixel.dy - m.size / 2,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onTapMarker(m),
          onPanStart: (_) {
            setState(() {
              _draggingMarkerId = m.id;
              _draggingIsAnchor = false;
              _dragPixelDelta = Offset.zero;
            });
          },
          onPanUpdate: (details) {
            setState(() => _dragPixelDelta += details.delta);
          },
          onPanEnd: (_) => _finishDrag(m, size),
          child: _MarkerPin(marker: m),
        ),
      ),
    ];
  }

  /// ドラッグ終了時に、画面上のピクセル移動量を相対座標(0.0〜1.0)に変換して
  /// Hiveへ保存する。
  Future<void> _finishDrag(PdfMarker m, Size size) async {
    final provider = context.read<ProjectProvider>();
    final delta = _dragPixelDelta;
    final isAnchor = _draggingIsAnchor;
    setState(() {
      _draggingMarkerId = null;
      _dragPixelDelta = Offset.zero;
    });
    if (delta == Offset.zero) return;
    final relDx = delta.dx / size.width;
    final relDy = delta.dy / size.height;
    if (isAnchor) {
      await provider.updateMarkerAnchorPosition(m.id, m.dx + relDx, m.dy + relDy);
    } else {
      await provider.updateMarkerLabelOffset(m.id, m.labelDx + relDx, m.labelDy + relDy);
    }
  }
}

/// アンカー(タップ位置)と番号ラベルの位置がずれている場合に、
/// その間を結ぶ引き出し線(リーダーライン)を描画する。
class _LeaderLinePainter extends CustomPainter {
  final List<PdfMarker> markers;
  final Size size;
  final String? draggingMarkerId;
  final bool draggingIsAnchor;
  final Offset dragPixelDelta;

  _LeaderLinePainter({
    required this.markers,
    required this.size,
    required this.draggingMarkerId,
    required this.draggingIsAnchor,
    required this.dragPixelDelta,
  });

  @override
  void paint(Canvas canvas, Size canvasSize) {
    for (final m in markers) {
      Offset anchorPixel = Offset(m.dx * size.width, m.dy * size.height);
      Offset labelPixel = Offset(
        (m.dx + m.labelDx) * size.width,
        (m.dy + m.labelDy) * size.height,
      );

      final isDraggingThis = draggingMarkerId == m.id;
      if (isDraggingThis) {
        if (draggingIsAnchor) {
          anchorPixel += dragPixelDelta;
          labelPixel += dragPixelDelta;
        } else {
          labelPixel += dragPixelDelta;
        }
      }

      final distance = (anchorPixel - labelPixel).distance;
      if (distance < 1.0) continue; // 同位置ならラインは不要

      final paint = Paint()
        ..color = Color(m.colorValue).withValues(alpha: 0.85)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawLine(anchorPixel, labelPixel, paint);

      // アンカー側の先端に小さな点を強調表示
      canvas.drawCircle(anchorPixel, 2.5, Paint()..color = Color(m.colorValue));
    }
  }

  @override
  bool shouldRepaint(covariant _LeaderLinePainter oldDelegate) {
    return oldDelegate.markers != markers ||
        oldDelegate.size != size ||
        oldDelegate.draggingMarkerId != draggingMarkerId ||
        oldDelegate.draggingIsAnchor != draggingIsAnchor ||
        oldDelegate.dragPixelDelta != dragPixelDelta;
  }
}

/// 図面上に表示する番号付きピン(ドラッグで移動可能・色/大きさ変更可能)
class _MarkerPin extends StatelessWidget {
  final PdfMarker marker;
  const _MarkerPin({required this.marker});

  @override
  Widget build(BuildContext context) {
    final fontSize = math.max(10.0, marker.size * 0.46);
    return Container(
      width: marker.size,
      height: marker.size,
      decoration: BoxDecoration(
        color: Color(marker.colorValue),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        '${marker.number}',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
        ),
      ),
    );
  }
}
