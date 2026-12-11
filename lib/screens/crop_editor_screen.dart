import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/drawing_pdf.dart';
import '../providers/project_provider.dart';
import '../services/pdf_render_service.dart';

/// 図面の一部を切り抜いて新しい図面として追加するエディタ画面。
///
/// - 平面図シート(左=1階・右=2階)向けに「左半分」「右半分」プリセット、
///   立面図シート(4つの立面)向けに「4分割」プリセットを用意する。
/// - 矩形はドラッグで移動、四隅・辺のハンドルでリサイズできる。
/// - 4分割モードでは十字の中心をドラッグで調整でき、保存時に
///   立面図1(左上)・2(右上)・3(左下)・4(右下)の4件を一括作成する。
/// - 保存した切り抜き図面は、表示・Excel書き出しの際に切り抜き範囲だけが
///   使われる(マーカー座標は切り抜き後の画像に対する相対座標)。
class CropEditorScreen extends StatefulWidget {
  final DrawingPdf source;
  const CropEditorScreen({super.key, required this.source});

  @override
  State<CropEditorScreen> createState() => _CropEditorScreenState();
}

enum _DragMode { none, move, resize, quadCenter }

class _CropEditorScreenState extends State<CropEditorScreen> {
  bool _loading = true;
  String? _error;
  bool _saving = false;

  /// ページ番号(1始まり)→レンダリング済み画像バイト列。写真は1ページのみ。
  final Map<int, Uint8List> _pageImages = {};
  final Map<int, double> _pageAspects = {};
  int _pageCount = 1;
  int _pageIndex = 1;

  /// 切り抜き矩形(ページに対する相対座標 0.0〜1.0)
  Rect _rect = const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95);

  bool _quadrantMode = false;

  /// 4分割の十字中心(相対座標)
  Offset _quadCenter = const Offset(0.5, 0.5);

  String? _role;

  _DragMode _dragMode = _DragMode.none;
  bool _dragLeft = false;
  bool _dragRight = false;
  bool _dragTop = false;
  bool _dragBottom = false;

  static const double _minSize = 0.05;

  @override
  void initState() {
    super.initState();
    _loadPages();
  }

  Future<void> _loadPages() async {
    try {
      if (widget.source.bytes.isEmpty) {
        throw Exception('図面データが空です');
      }
      if (widget.source.isImage) {
        _pageImages[1] = widget.source.bytes;
        _pageCount = 1;
      } else {
        final pages = await PdfRenderService.renderAllPages(widget.source.bytes);
        if (pages.isEmpty) {
          throw Exception('PDFページを読み込めませんでした');
        }
        for (final page in pages) {
          _pageImages[page.pageNumber] = page.bytes;
        }
        _pageCount = pages.length;
      }
      await _resolveAspect(_pageIndex);
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '図面の読み込みに失敗しました: $e';
        _loading = false;
      });
    }
  }

  Future<void> _resolveAspect(int page) async {
    if (_pageAspects.containsKey(page)) return;
    final bytes = _pageImages[page];
    if (bytes == null) return;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      _pageAspects[page] = frame.image.width / frame.image.height;
      frame.image.dispose();
    } catch (_) {
      _pageAspects[page] = 1.0;
    }
  }

  Future<void> _goToPage(int page) async {
    if (page < 1 || page > _pageCount) return;
    await _resolveAspect(page);
    if (!mounted) return;
    setState(() => _pageIndex = page);
  }

  void _applyPreset(Rect rect) {
    setState(() {
      _quadrantMode = false;
      _rect = rect;
    });
  }

  List<DrawingCropSpec> _buildSpecs() {
    if (_quadrantMode) {
      final cx = _quadCenter.dx;
      final cy = _quadCenter.dy;
      return [
        DrawingCropSpec(
          page: _pageIndex, left: 0, top: 0, right: cx, bottom: cy,
          role: DrawingRole.elevation,
        ),
        DrawingCropSpec(
          page: _pageIndex, left: cx, top: 0, right: 1, bottom: cy,
          role: DrawingRole.elevation2,
        ),
        DrawingCropSpec(
          page: _pageIndex, left: 0, top: cy, right: cx, bottom: 1,
          role: DrawingRole.elevation3,
        ),
        DrawingCropSpec(
          page: _pageIndex, left: cx, top: cy, right: 1, bottom: 1,
          role: DrawingRole.elevation4,
        ),
      ];
    }
    return [
      DrawingCropSpec(
        page: _pageIndex,
        left: _rect.left,
        top: _rect.top,
        right: _rect.right,
        bottom: _rect.bottom,
        role: _role,
      ),
    ];
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final provider = context.read<ProjectProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await provider.addCroppedDrawings(
        widget.source,
        _buildSpecs(),
      );
      final unassignedNote = result.unassignedNames.isEmpty
          ? ''
          : '\n役割が重なったため「${result.unassignedNames.join('、')}」を未割り当てにしました';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '切り抜き図面を${result.created.length}件追加しました$unassignedNote',
          ),
          duration: Duration(seconds: result.unassignedNames.isEmpty ? 4 : 6),
        ),
      );
      navigator.pop(result.created.length);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('切り抜きの保存に失敗しました: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '切り抜きを作成: ${widget.source.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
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
                    _buildPresetBar(),
                    Expanded(child: _buildImageArea()),
                    _buildBottomPanel(),
                  ],
                ),
    );
  }

  Widget _buildPresetBar() {
    Widget chip(String label, bool selected, VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: selected,
          selectedColor: const Color(0xFF1565C0),
          labelStyle: TextStyle(color: selected ? Colors.white : null),
          onSelected: (_) => onTap(),
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: const Color(0xFFE3F0FF),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Text('プリセット:', style: TextStyle(fontSize: 12)),
            const SizedBox(width: 4),
            chip('左半分', !_quadrantMode && _rect == const Rect.fromLTRB(0, 0, 0.5, 1),
                () => _applyPreset(const Rect.fromLTRB(0, 0, 0.5, 1))),
            chip('右半分', !_quadrantMode && _rect == const Rect.fromLTRB(0.5, 0, 1, 1),
                () => _applyPreset(const Rect.fromLTRB(0.5, 0, 1, 1))),
            chip('上半分', !_quadrantMode && _rect == const Rect.fromLTRB(0, 0, 1, 0.5),
                () => _applyPreset(const Rect.fromLTRB(0, 0, 1, 0.5))),
            chip('下半分', !_quadrantMode && _rect == const Rect.fromLTRB(0, 0.5, 1, 1),
                () => _applyPreset(const Rect.fromLTRB(0, 0.5, 1, 1))),
            chip('4分割(立面図)', _quadrantMode,
                () => setState(() => _quadrantMode = true)),
          ],
        ),
      ),
    );
  }

  Widget _buildImageArea() {
    final bytes = _pageImages[_pageIndex];
    if (bytes == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final aspect = _pageAspects[_pageIndex] ?? 1.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        // 画像全体が収まる表示矩形(contain)を計算する
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        var displayW = maxW;
        var displayH = displayW / aspect;
        if (displayH > maxH) {
          displayH = maxH;
          displayW = displayH * aspect;
        }
        final displayRect = Rect.fromLTWH(
          (maxW - displayW) / 2,
          (maxH - displayH) / 2,
          displayW,
          displayH,
        );

        return Stack(
          children: [
            Positioned.fromRect(
              rect: displayRect,
              child: Image.memory(bytes, fit: BoxFit.fill),
            ),
            Positioned.fromRect(
              rect: displayRect,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) =>
                    _onPanStart(details.localPosition, displayRect.size),
                onPanUpdate: (details) =>
                    _onPanUpdate(details.delta, displayRect.size),
                onPanEnd: (_) => _dragMode = _DragMode.none,
                child: CustomPaint(
                  size: displayRect.size,
                  painter: _CropOverlayPainter(
                    rect: _rect,
                    quadrantMode: _quadrantMode,
                    quadCenter: _quadCenter,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _onPanStart(Offset localPx, Size displaySize) {
    final p = Offset(
      localPx.dx / displaySize.width,
      localPx.dy / displaySize.height,
    );
    // ハンドルの当たり判定半径(px→相対座標)
    final tolX = 28 / displaySize.width;
    final tolY = 28 / displaySize.height;

    if (_quadrantMode) {
      if ((p.dx - _quadCenter.dx).abs() < tolX * 1.5 &&
          (p.dy - _quadCenter.dy).abs() < tolY * 1.5) {
        _dragMode = _DragMode.quadCenter;
      } else {
        _dragMode = _DragMode.none;
      }
      return;
    }

    _dragLeft = (p.dx - _rect.left).abs() < tolX &&
        p.dy > _rect.top - tolY &&
        p.dy < _rect.bottom + tolY;
    _dragRight = (p.dx - _rect.right).abs() < tolX &&
        p.dy > _rect.top - tolY &&
        p.dy < _rect.bottom + tolY;
    _dragTop = (p.dy - _rect.top).abs() < tolY &&
        p.dx > _rect.left - tolX &&
        p.dx < _rect.right + tolX;
    _dragBottom = (p.dy - _rect.bottom).abs() < tolY &&
        p.dx > _rect.left - tolX &&
        p.dx < _rect.right + tolX;

    if (_dragLeft || _dragRight || _dragTop || _dragBottom) {
      _dragMode = _DragMode.resize;
    } else if (_rect.contains(p)) {
      _dragMode = _DragMode.move;
    } else {
      _dragMode = _DragMode.none;
    }
  }

  void _onPanUpdate(Offset deltaPx, Size displaySize) {
    if (_dragMode == _DragMode.none) return;
    final dx = deltaPx.dx / displaySize.width;
    final dy = deltaPx.dy / displaySize.height;

    setState(() {
      switch (_dragMode) {
        case _DragMode.quadCenter:
          _quadCenter = Offset(
            (_quadCenter.dx + dx).clamp(_minSize, 1 - _minSize),
            (_quadCenter.dy + dy).clamp(_minSize, 1 - _minSize),
          );
          break;
        case _DragMode.move:
          final w = _rect.width;
          final h = _rect.height;
          final left = (_rect.left + dx).clamp(0.0, 1 - w);
          final top = (_rect.top + dy).clamp(0.0, 1 - h);
          _rect = Rect.fromLTWH(left, top, w, h);
          break;
        case _DragMode.resize:
          var left = _rect.left;
          var top = _rect.top;
          var right = _rect.right;
          var bottom = _rect.bottom;
          if (_dragLeft) left = (left + dx).clamp(0.0, right - _minSize);
          if (_dragRight) right = (right + dx).clamp(left + _minSize, 1.0);
          if (_dragTop) top = (top + dy).clamp(0.0, bottom - _minSize);
          if (_dragBottom) bottom = (bottom + dy).clamp(top + _minSize, 1.0);
          _rect = Rect.fromLTRB(left, top, right, bottom);
          break;
        case _DragMode.none:
          break;
      }
    });
  }

  Widget _buildBottomPanel() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_pageCount > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed:
                      _pageIndex > 1 ? () => _goToPage(_pageIndex - 1) : null,
                ),
                Text('$_pageIndex / $_pageCount ページ'),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _pageIndex < _pageCount
                      ? () => _goToPage(_pageIndex + 1)
                      : null,
                ),
              ],
            ),
          Text(
            _quadrantMode
                ? '十字の中心をドラッグで調整できます。保存すると立面図1〜4の4件を作成します。'
                : '枠をドラッグで移動、四隅・辺で大きさを変更できます。',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (!_quadrantMode) ...[
                const Text('役割:', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                DropdownButton<String?>(
                  value: _role,
                  hint: const Text('未割り当て'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('未割り当て'),
                    ),
                    ...DrawingRole.autoAssignOrder.map(
                      (r) => DropdownMenuItem<String?>(
                        value: r,
                        child: Text(DrawingRole.labelOf(r)),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _role = value),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.crop),
                  label: Text(_quadrantMode ? '4件まとめて保存' : '切り抜きを保存'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 切り抜き矩形(または4分割の十字)のオーバーレイ描画。
class _CropOverlayPainter extends CustomPainter {
  final Rect rect;
  final bool quadrantMode;
  final Offset quadCenter;

  const _CropOverlayPainter({
    required this.rect,
    required this.quadrantMode,
    required this.quadCenter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (quadrantMode) {
      _paintQuadrants(canvas, size);
    } else {
      _paintRect(canvas, size);
    }
  }

  Rect _toPx(Rect r, Size size) => Rect.fromLTRB(
        r.left * size.width,
        r.top * size.height,
        r.right * size.width,
        r.bottom * size.height,
      );

  void _paintRect(Canvas canvas, Size size) {
    final px = _toPx(rect, size);

    // 枠外を暗くする
    final dimPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRect(px)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dimPath, Paint()..color = const Color(0x66000000));

    final borderPaint = Paint()
      ..color = const Color(0xFF1565C0)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawRect(px, borderPaint);

    // 四隅・辺中央のハンドル
    final handlePaint = Paint()..color = const Color(0xFF1565C0);
    final handleBorder = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final points = [
      px.topLeft,
      px.topCenter,
      px.topRight,
      px.centerLeft,
      px.centerRight,
      px.bottomLeft,
      px.bottomCenter,
      px.bottomRight,
    ];
    for (final point in points) {
      final handle = Rect.fromCenter(center: point, width: 16, height: 16);
      canvas.drawRect(handle, handlePaint);
      canvas.drawRect(handle, handleBorder);
    }
  }

  void _paintQuadrants(Canvas canvas, Size size) {
    final cx = quadCenter.dx * size.width;
    final cy = quadCenter.dy * size.height;
    final quadrants = [
      (Rect.fromLTRB(0, 0, cx, cy), '立面図1'),
      (Rect.fromLTRB(cx, 0, size.width, cy), '立面図2'),
      (Rect.fromLTRB(0, cy, cx, size.height), '立面図3'),
      (Rect.fromLTRB(cx, cy, size.width, size.height), '立面図4'),
    ];

    final borderPaint = Paint()
      ..color = const Color(0xFF1565C0)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    for (final (quad, label) in quadrants) {
      canvas.drawRect(quad, borderPaint);
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
            backgroundColor: Color(0xCC1565C0),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(
          quad.left + math.max(0, (quad.width - textPainter.width) / 2),
          quad.top + 6,
        ),
      );
    }

    // 十字中心のハンドル
    final center = Offset(cx, cy);
    canvas.drawCircle(center, 14, Paint()..color = const Color(0xFF1565C0));
    canvas.drawCircle(
      center,
      14,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_CropOverlayPainter oldDelegate) =>
      rect != oldDelegate.rect ||
      quadrantMode != oldDelegate.quadrantMode ||
      quadCenter != oldDelegate.quadCenter;
}
