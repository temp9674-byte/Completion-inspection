import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../models/pdf_marker.dart';

/// 番号マーカーの色選択候補パレット
const List<int> markerColorPalette = [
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
const List<double> markerSizeOptions = [20.0, 24.0, 28.0, 34.0, 40.0, 48.0];

/// PDF図面ページ・写真の画像に対して、番号マーカー(指摘箇所ピン)を
/// 重ねて表示・配置・ドラッグ移動できる共通ウィジェット。
///
/// - タップで新規マーカー配置(markerMode時)
/// - 既存マーカーをタップで編集ダイアログを開く
/// - アンカー(最初にタップした位置)・番号ラベルはそれぞれ独立してドラッグ移動可能
/// - アンカーとラベルの位置がずれている場合はリーダーライン(引き出し線)を描画
class MarkerAnnotatedImage extends StatefulWidget {
  final Uint8List imageBytes;
  final double aspectRatio;
  final List<PdfMarker> markers;
  final bool markerMode;
  final void Function(double dx, double dy) onTapAddMarker;
  final void Function(PdfMarker marker) onTapMarker;
  final void Function(PdfMarker marker, double dx, double dy) onUpdateAnchor;
  final void Function(PdfMarker marker, double labelDx, double labelDy) onUpdateLabelOffset;

  const MarkerAnnotatedImage({
    super.key,
    required this.imageBytes,
    required this.aspectRatio,
    required this.markers,
    required this.markerMode,
    required this.onTapAddMarker,
    required this.onTapMarker,
    required this.onUpdateAnchor,
    required this.onUpdateLabelOffset,
  });

  @override
  State<MarkerAnnotatedImage> createState() => _MarkerAnnotatedImageState();
}

class _MarkerAnnotatedImageState extends State<MarkerAnnotatedImage> {
  // ---- マーカーのドラッグ移動用の状態 ----
  // ドラッグ中は毎フレーム保存処理を呼ばず、画面上のオフセットのみ更新して
  // ドラッグ終了時にまとめて保存する(パフォーマンス対策)。
  String? _draggingMarkerId;
  bool _draggingIsAnchor = false; // true: アンカー(タップ位置)をドラッグ中 / false: 番号ラベルをドラッグ中
  Offset _dragPixelDelta = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 4.0,
      // マーカー(アンカーやラベル)をドラッグしている間は、画像全体の
      // パン操作と競合しないように一時的に無効化する。
      panEnabled: _draggingMarkerId == null,
      child: Center(
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: widget.markerMode
                    ? (details) {
                        final dx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
                        final dy = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
                        widget.onTapAddMarker(dx, dy);
                      }
                    : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Image.memory(
                      widget.imageBytes,
                      width: size.width,
                      height: size.height,
                      fit: BoxFit.fill,
                    ),
                    // アンカー〜ラベル間のリーダーライン(引き出し線)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _LeaderLinePainter(
                            markers: widget.markers,
                            size: size,
                            draggingMarkerId: _draggingMarkerId,
                            draggingIsAnchor: _draggingIsAnchor,
                            dragPixelDelta: _dragPixelDelta,
                          ),
                        ),
                      ),
                    ),
                    for (final m in widget.markers) ..._buildMarkerWidgets(m, size),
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
          onTap: () => widget.onTapMarker(m),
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
          onTap: () => widget.onTapMarker(m),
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
          child: MarkerPin(marker: m),
        ),
      ),
    ];
  }

  /// ドラッグ終了時に、画面上のピクセル移動量を相対座標(0.0〜1.0)に変換して
  /// 保存処理を呼び出す。
  void _finishDrag(PdfMarker m, Size size) {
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
      widget.onUpdateAnchor(m, m.dx + relDx, m.dy + relDy);
    } else {
      widget.onUpdateLabelOffset(m, m.labelDx + relDx, m.labelDy + relDy);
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
class MarkerPin extends StatelessWidget {
  final PdfMarker marker;
  const MarkerPin({super.key, required this.marker});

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

/// マーカー編集ダイアログの結果(実行されたアクションと、その時点での色・大きさ)
class MarkerEditResult {
  final String action; // 'save' | 'reset_label' | 'delete' | 'cancel'
  final int color;
  final double size;
  const MarkerEditResult({required this.action, required this.color, required this.size});
}

/// マーカーの色・大きさ・削除操作を行う共通編集ダイアログ。
/// PDF/写真どちらのプレビュー画面からも同じUIを利用する。
Future<MarkerEditResult?> showMarkerEditDialog(
  BuildContext context, {
  required PdfMarker marker,
  required TextEditingController noteController,
}) {
  int selectedColor = marker.colorValue;
  double selectedSize = marker.size;

  return showDialog<MarkerEditResult>(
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
                children: markerColorPalette.map((c) {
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
                children: markerSizeOptions.map((s) {
                  final isSelected = (s - selectedSize).abs() < 0.5;
                  return GestureDetector(
                    onTap: () => setStateDialog(() => selectedSize = s),
                    child: Container(
                      width: s,
                      height: s,
                      decoration: BoxDecoration(
                        color: isSelected ? Color(selectedColor) : Colors.grey.shade300,
                        shape: BoxShape.circle,
                        border: isSelected ? Border.all(color: Colors.black, width: 2) : null,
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
                onPressed: () => Navigator.pop(
                  context,
                  MarkerEditResult(action: 'reset_label', color: selectedColor, size: selectedSize),
                ),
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
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(action: 'delete', color: selectedColor, size: selectedSize),
            ),
            child: const Text('削除', style: TextStyle(color: Colors.redAccent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(action: 'cancel', color: selectedColor, size: selectedSize),
            ),
            child: const Text('閉じる'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(action: 'save', color: selectedColor, size: selectedSize),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
