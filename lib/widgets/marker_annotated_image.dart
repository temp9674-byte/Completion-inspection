import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../models/pdf_marker.dart';

/// マーカーの色選択候補パレット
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

/// マーカーの大きさ選択候補(px)。小さいサイズのオプションも含める。
const List<double> markerSizeOptions = [
  12.0,
  16.0,
  20.0,
  24.0,
  28.0,
  34.0,
  40.0,
  48.0,
];

/// PDF図面ページ・写真の画像に対して、マーカー(指摘箇所ピン・線・チェック等)を
/// 重ねて表示・配置・ドラッグ移動できる共通ウィジェット。
///
/// - タップで新規マーカー配置(markerMode時)
/// - 既存マーカーをタップで編集ダイアログを開く
/// - アンカー(最初にタップした位置)・ラベルはそれぞれ独立してドラッグ移動可能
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

  // ---- フリーハンド(赤ペンの自由描画)関連 ----
  // markerMode中に選択中の種別がtypeFreehandの場合にtrueになる。
  // trueの間は、タップではなく指でなぞる(パン操作)ことで新規マーカーを
  // 作成する動作に切り替わる。
  final bool freehandMode;
  final int freehandColorValue;
  final double freehandSize;
  final void Function(List<double> relativePoints)? onAddFreehandMarker;
  final void Function(PdfMarker marker, List<double> relativePoints)? onUpdateFreehandPoints;

  // ---- 水道・電気メーター№情報ボックス(オプション) ----
  // meterInfoBuilder が非nullの場合、meterInfoDx/Dy の位置に表示する。
  // meterInfoPlacementMode が true の間は、タップで位置を指定できる
  // (この間は通常のマーカー配置は行わない)。
  final Widget Function()? meterInfoBuilder;
  final double? meterInfoDx;
  final double? meterInfoDy;
  final bool meterInfoPlacementMode;
  final void Function(double dx, double dy)? onSetMeterInfoPosition;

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
    this.meterInfoBuilder,
    this.meterInfoDx,
    this.meterInfoDy,
    this.meterInfoPlacementMode = false,
    this.onSetMeterInfoPosition,
    this.freehandMode = false,
    this.freehandColorValue = PdfMarker.defaultColorValue,
    this.freehandSize = PdfMarker.defaultSize,
    this.onAddFreehandMarker,
    this.onUpdateFreehandPoints,
  });

  @override
  State<MarkerAnnotatedImage> createState() => _MarkerAnnotatedImageState();
}

class _MarkerAnnotatedImageState extends State<MarkerAnnotatedImage> {
  // ---- マーカーのドラッグ移動用の状態 ----
  // ドラッグ中は毎フレーム保存処理を呼ばず、画面上のオフセットのみ更新して
  // ドラッグ終了時にまとめて保存する(パフォーマンス対策)。
  String? _draggingMarkerId;
  bool _draggingIsAnchor = false; // true: アンカー(タップ位置)をドラッグ中 / false: ラベルをドラッグ中
  Offset _dragPixelDelta = Offset.zero;

  // メーター情報ボックスのドラッグ移動用の状態
  bool _draggingMeterInfo = false;
  Offset _meterInfoDragDelta = Offset.zero;

  // ---- フリーハンド(赤ペンの自由描画)描画中の状態 ----
  // なぞっている最中の軌跡(画面上のピクセル座標のリスト)。
  // 確定(指を離した時点)で相対座標に変換して保存する。
  List<Offset>? _freehandDrawingPoints;

  // 既存のフリーハンドマーカー全体をドラッグで移動する際の状態
  String? _draggingFreehandMarkerId;
  Offset _freehandDragPixelDelta = Offset.zero;

  bool get _isBusyDragging =>
      _draggingMarkerId != null || _draggingMeterInfo || _draggingFreehandMarkerId != null;

  @override
  Widget build(BuildContext context) {
    final meterInfoActive =
        widget.meterInfoBuilder != null && widget.meterInfoDx != null && widget.meterInfoDy != null;
    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 4.0,
      // マーカー(アンカーやラベル)・メーター情報ボックス・フリーハンド描画中は、
      // 画像全体のパン操作と競合しないように一時的に無効化する。
      panEnabled: !_isBusyDragging && _freehandDrawingPoints == null,
      child: Center(
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final freehandActive = widget.markerMode && widget.freehandMode;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: freehandActive
                    ? null
                    : widget.meterInfoPlacementMode
                        ? (details) {
                            final dx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
                            final dy = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
                            widget.onSetMeterInfoPosition?.call(dx, dy);
                          }
                        : widget.markerMode
                            ? (details) {
                                final dx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
                                final dy = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
                                widget.onTapAddMarker(dx, dy);
                              }
                            : null,
                onPanStart: freehandActive
                    ? (details) {
                        setState(() {
                          _freehandDrawingPoints = [details.localPosition];
                        });
                      }
                    : null,
                onPanUpdate: freehandActive
                    ? (details) {
                        setState(() {
                          _freehandDrawingPoints = [
                            ...?_freehandDrawingPoints,
                            details.localPosition,
                          ];
                        });
                      }
                    : null,
                onPanEnd: freehandActive
                    ? (_) => _finishFreehandDrawing(size)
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
                    // 確定済みのフリーハンド軌跡(ドラッグによる全体移動に対応)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _FreehandPainter(
                            markers: widget.markers,
                            size: size,
                            draggingMarkerId: _draggingFreehandMarkerId,
                            dragPixelDelta: _freehandDragPixelDelta,
                          ),
                        ),
                      ),
                    ),
                    // 描画中(確定前)の軌跡のプレビュー
                    if (_freehandDrawingPoints != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _FreehandDraftPainter(
                              points: _freehandDrawingPoints!,
                              color: Color(widget.freehandColorValue),
                              strokeWidth: math.max(2.0, widget.freehandSize * 0.22),
                            ),
                          ),
                        ),
                      ),
                    for (final m in widget.markers) ..._buildMarkerWidgets(m, size),
                    if (meterInfoActive)
                      ..._buildMeterInfoWidget(size),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// フリーハンド描画を指を離した時点で確定させ、相対座標に変換して保存する。
  /// 2点未満(ほぼタップのみ)の場合は誤操作とみなして破棄する。
  void _finishFreehandDrawing(Size size) {
    final pixelPoints = _freehandDrawingPoints;
    setState(() => _freehandDrawingPoints = null);
    if (pixelPoints == null || pixelPoints.length < 2) return;
    final relativePoints = <double>[];
    for (final p in pixelPoints) {
      relativePoints.add((p.dx / size.width).clamp(0.0, 1.0));
      relativePoints.add((p.dy / size.height).clamp(0.0, 1.0));
    }
    widget.onAddFreehandMarker?.call(relativePoints);
  }

  /// 水道・電気メーター情報ボックスの表示ウィジェット。
  /// 設定済みの位置にドラッグ可能な状態で表示する
  /// (配置モード中でなくても、常に既存の位置はドラッグで微調整できる)。
  List<Widget> _buildMeterInfoWidget(Size size) {
    Offset pixel = Offset(widget.meterInfoDx! * size.width, widget.meterInfoDy! * size.height);
    if (_draggingMeterInfo) {
      pixel += _meterInfoDragDelta;
    }
    return [
      Positioned(
        left: pixel.dx,
        top: pixel.dy,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) {
            setState(() {
              _draggingMeterInfo = true;
              _meterInfoDragDelta = Offset.zero;
            });
          },
          onPanUpdate: (details) {
            setState(() => _meterInfoDragDelta += details.delta);
          },
          onPanEnd: (_) => _finishMeterInfoDrag(size),
          child: widget.meterInfoBuilder!(),
        ),
      ),
    ];
  }

  void _finishMeterInfoDrag(Size size) {
    final delta = _meterInfoDragDelta;
    setState(() {
      _draggingMeterInfo = false;
      _meterInfoDragDelta = Offset.zero;
    });
    if (delta == Offset.zero) return;
    final newDx = (widget.meterInfoDx! + delta.dx / size.width).clamp(0.0, 1.0);
    final newDy = (widget.meterInfoDy! + delta.dy / size.height).clamp(0.0, 1.0);
    widget.onSetMeterInfoPosition?.call(newDx, newDy);
  }

  /// 1つのマーカーに対する描画ウィジェットを生成する。
  ///
  /// - 番号タイプ(typeNumber)・線のみタイプ(typeLine): 「アンカー(タップ位置、
  ///   白丸)」と「ラベル」を別々にドラッグできる仕組みを使う。
  ///   番号は見やすい位置にずらせるように、線のみは好きな方向・長さに
  ///   自由に引っ張って伸ばせるようにするため。
  ///   線のみタイプの場合、ラベル自体には固定の横棒を表示せず、
  ///   アンカー〜ラベル間を結ぶ引き出し線(リーダーライン)そのものを
  ///   「線」として見せる(そのため太く描画する)。
  /// - レ点/○チェック等のスタンプ系タイプ: アンカーとラベルを分離せず、
  ///   タップした位置に1つのスタンプとして表示し、そのままドラッグで移動する。
  List<Widget> _buildMarkerWidgets(PdfMarker m, Size size) {
    if (m.markerType == PdfMarker.typeFreehand) {
      return _buildFreehandHitArea(m, size);
    }

    final isStampType = m.markerType == PdfMarker.typeCheckV ||
        m.markerType == PdfMarker.typeHollowCircle;

    if (isStampType) {
      Offset anchorPixel = Offset(m.dx * size.width, m.dy * size.height);
      final isDraggingThis = _draggingMarkerId == m.id;
      if (isDraggingThis) {
        anchorPixel += _dragPixelDelta;
      }
      return [
        Positioned(
          left: anchorPixel.dx - m.size / 2,
          top: anchorPixel.dy - m.size / 2,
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
            child: MarkerPin(marker: m),
          ),
        ),
      ];
    }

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
    final isLineType = m.markerType == PdfMarker.typeLine;
    // 線のみタイプは、つかんでいる間は両端の丸いハンドルをはっきり表示し、
    // 操作していない間は「薄く・小さく」表示して目立たなくする。
    // (完全に透明にすると、どこをつかんで線を引っ張れば良いか分からなく
    // なってしまうため、常にうっすらヒントが見える状態を保つ)
    final anchorActive = isDraggingThis && _draggingIsAnchor;
    final labelActive = isDraggingThis && !_draggingIsAnchor;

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
          // 当たり判定(SizedBox)は常に一定サイズに固定し、見た目(AnimatedContainer)
          // だけを縮小・薄く表示する。これにより、ヒントが小さく見えていても
          // タップ・ドラッグのしやすさは変わらない。
          child: SizedBox(
            width: anchorDiameter,
            height: anchorDiameter,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: isLineType && !anchorActive ? anchorDiameter * 0.45 : anchorDiameter,
                height: isLineType && !anchorActive ? anchorDiameter * 0.45 : anchorDiameter,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: isLineType && !anchorActive ? 0.55 : 1.0),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Color(m.colorValue)
                        .withValues(alpha: isLineType && !anchorActive ? 0.55 : 1.0),
                    width: isLineType && !anchorActive ? 1.5 : 2.5,
                  ),
                  boxShadow: isLineType && !anchorActive
                      ? const []
                      : const [
                          BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1)),
                        ],
                ),
              ),
            ),
          ),
        ),
      ),
      // ラベル(マーカー本体。自由に移動可能)
      // - 番号タイプ: 数字入りピンを表示
      // - 線のみタイプ: 固定の横棒は表示せず、ドラッグ中のみ先端の丸ハンドルを表示。
      //   「線」そのものはアンカー〜ラベル間のリーダーラインとして描画される。
      Positioned(
        left: labelPixel.dx - (isLineType ? anchorDiameter : m.size) / 2,
        top: labelPixel.dy - (isLineType ? anchorDiameter : m.size) / 2,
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
          // 当たり判定(SizedBox)は常に一定サイズに固定し、見た目だけを
          // 縮小・薄く表示する(アンカー側と同じ方針)。
          child: isLineType
              ? SizedBox(
                  width: anchorDiameter,
                  height: anchorDiameter,
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: labelActive ? anchorDiameter : anchorDiameter * 0.45,
                      height: labelActive ? anchorDiameter : anchorDiameter * 0.45,
                      decoration: BoxDecoration(
                        color: Color(m.colorValue).withValues(alpha: labelActive ? 1.0 : 0.55),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: labelActive ? 1.0 : 0.55),
                          width: labelActive ? 2.5 : 1.5,
                        ),
                        boxShadow: labelActive
                            ? const [
                                BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1)),
                              ]
                            : const [],
                      ),
                    ),
                  ),
                )
              : MarkerPin(marker: m),
        ),
      ),
    ];
  }

  /// フリーハンド(自由描画)マーカーのタップ・ドラッグ操作領域を生成する。
  /// 軌跡全体を囲む矩形(バウンディングボックス)に当たり判定を置き、
  /// タップで編集ダイアログを開き、ドラッグで軌跡全体を平行移動できるようにする。
  List<Widget> _buildFreehandHitArea(PdfMarker m, Size size) {
    final points = m.freehandPoints;
    if (points == null || points.length < 4) return const [];

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (var i = 0; i + 1 < points.length; i += 2) {
      final x = points[i] * size.width;
      final y = points[i + 1] * size.height;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    const padding = 10.0;
    Offset dragOffset = Offset.zero;
    if (_draggingFreehandMarkerId == m.id) {
      dragOffset = _freehandDragPixelDelta;
    }

    final left = minX - padding + dragOffset.dx;
    final top = minY - padding + dragOffset.dy;
    final width = (maxX - minX) + padding * 2;
    final height = (maxY - minY) + padding * 2;

    return [
      Positioned(
        left: left,
        top: top,
        width: width,
        height: height,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => widget.onTapMarker(m),
          onPanStart: (_) {
            setState(() {
              _draggingFreehandMarkerId = m.id;
              _freehandDragPixelDelta = Offset.zero;
            });
          },
          onPanUpdate: (details) {
            setState(() => _freehandDragPixelDelta += details.delta);
          },
          onPanEnd: (_) => _finishFreehandDrag(m, size),
        ),
      ),
    ];
  }

  void _finishFreehandDrag(PdfMarker m, Size size) {
    final delta = _freehandDragPixelDelta;
    setState(() {
      _draggingFreehandMarkerId = null;
      _freehandDragPixelDelta = Offset.zero;
    });
    if (delta == Offset.zero) return;
    final points = m.freehandPoints;
    if (points == null) return;
    final relDx = delta.dx / size.width;
    final relDy = delta.dy / size.height;
    final newPoints = <double>[];
    for (var i = 0; i + 1 < points.length; i += 2) {
      newPoints.add((points[i] + relDx).clamp(0.0, 1.0));
      newPoints.add((points[i + 1] + relDy).clamp(0.0, 1.0));
    }
    widget.onUpdateFreehandPoints?.call(m, newPoints);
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

/// アンカー(タップ位置)とラベルの位置がずれている場合に、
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
      // レ点/○チェック等のスタンプ系マーカーはアンカーとラベルを
      // 分離しないため、引き出し線を描画する必要がない。
      final isLineType = m.markerType == PdfMarker.typeLine;
      final isNumberType = m.markerType == PdfMarker.typeNumber;
      if (!isLineType && !isNumberType) continue;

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

      if (isLineType) {
        // 線のみタイプ: このリーダーライン自体を「引っ張って伸ばした線」として
        // 太く描画する。最低でもマーカーの大きさ分の長さは表示する(初期配置時、
        // アンカーとラベルが同位置でも線が見えるように)。
        final thickness = math.max(3.0, m.size * 0.22);
        final paint = Paint()
          ..color = Color(m.colorValue)
          ..strokeWidth = thickness
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        if (distance < 1.0) {
          // アンカーとラベルが同位置の場合は、右方向へ既定の長さの線を表示する
          final defaultLength = m.size * 1.7;
          canvas.drawLine(anchorPixel, anchorPixel + Offset(defaultLength, 0), paint);
        } else {
          canvas.drawLine(anchorPixel, labelPixel, paint);
        }
        continue;
      }

      // 番号タイプ: 従来通りの細い引き出し線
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

/// 確定済みのフリーハンド(自由描画)マーカーの軌跡を描画するペインター。
/// ドラッグで全体を移動中の場合は、その分だけオフセットして描画する。
class _FreehandPainter extends CustomPainter {
  final List<PdfMarker> markers;
  final Size size;
  final String? draggingMarkerId;
  final Offset dragPixelDelta;

  _FreehandPainter({
    required this.markers,
    required this.size,
    required this.draggingMarkerId,
    required this.dragPixelDelta,
  });

  @override
  void paint(Canvas canvas, Size canvasSize) {
    for (final m in markers) {
      if (m.markerType != PdfMarker.typeFreehand) continue;
      final points = m.freehandPoints;
      if (points == null || points.length < 4) continue;

      final offset = draggingMarkerId == m.id ? dragPixelDelta : Offset.zero;
      final path = Path();
      for (var i = 0; i + 1 < points.length; i += 2) {
        final p = Offset(points[i] * size.width, points[i + 1] * size.height) + offset;
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }

      final strokeWidth = math.max(2.0, m.size * 0.22);
      final paint = Paint()
        ..color = Color(m.colorValue)
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FreehandPainter oldDelegate) {
    return oldDelegate.markers != markers ||
        oldDelegate.size != size ||
        oldDelegate.draggingMarkerId != draggingMarkerId ||
        oldDelegate.dragPixelDelta != dragPixelDelta;
  }
}

/// 描画中(まだ確定していない)フリーハンドの軌跡をプレビュー表示するペインター。
class _FreehandDraftPainter extends CustomPainter {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;

  _FreehandDraftPainter({
    required this.points,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size canvasSize) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FreehandDraftPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

/// 図面上に表示するマーカー本体(ドラッグで移動可能・色/大きさ/形/種別変更可能)
///
/// markerType により見た目が切り替わる:
/// - typeNumber: 番号入りの円または四角のピン(従来の見た目)
/// - typeLine: 数字を出さない線だけのマーカー
/// - typeCheckV: レ点(チェックマーク)
/// - typeHollowCircle: 中が透明な丸チェック
class MarkerPin extends StatelessWidget {
  final PdfMarker marker;
  const MarkerPin({super.key, required this.marker});

  @override
  Widget build(BuildContext context) {
    switch (marker.markerType) {
      case PdfMarker.typeLine:
        return _buildLine();
      case PdfMarker.typeCheckV:
        return _buildCheckV();
      case PdfMarker.typeHollowCircle:
        return _buildHollowCircle();
      case PdfMarker.typeNumber:
      default:
        return _buildNumber();
    }
  }

  Widget _buildNumber() {
    final fontSize = math.max(8.0, marker.size * 0.46);
    final isSquare = marker.shape == PdfMarker.shapeSquare;
    return Container(
      width: marker.size,
      height: marker.size,
      decoration: BoxDecoration(
        color: Color(marker.colorValue),
        shape: isSquare ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: isSquare ? BorderRadius.circular(marker.size * 0.2) : null,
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

  Widget _buildLine() {
    final length = marker.size * 1.7;
    final thickness = math.max(3.0, marker.size * 0.22);
    return Container(
      width: length,
      height: thickness,
      decoration: BoxDecoration(
        color: Color(marker.colorValue),
        borderRadius: BorderRadius.circular(thickness / 2),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
    );
  }

  Widget _buildCheckV() {
    return SizedBox(
      width: marker.size,
      height: marker.size,
      child: CustomPaint(
        painter: _CheckPainter(
          color: Color(marker.colorValue),
          strokeWidth: math.max(3.0, marker.size * 0.18),
        ),
      ),
    );
  }

  Widget _buildHollowCircle() {
    final borderWidth = math.max(3.0, marker.size * 0.16);
    return Container(
      width: marker.size,
      height: marker.size,
      decoration: BoxDecoration(
        color: Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: Color(marker.colorValue), width: borderWidth),
      ),
    );
  }
}

/// レ点(チェックマーク)を描画するペインター。視認性向上のため
/// 白いハロー(縁取り)を背後に描いてから、本体の色の線を描く。
class _CheckPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  _CheckPainter({required this.color, required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.12, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.82)
      ..lineTo(size.width * 0.90, size.height * 0.20);

    final haloPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = strokeWidth + 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, haloPaint);

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}

/// マーカー編集ダイアログの結果(実行されたアクションと、その時点での設定値)
class MarkerEditResult {
  final String action; // 'save' | 'reset_label' | 'delete' | 'cancel'
  final int color;
  final double size;
  final int markerType;
  final int shape;
  final int number;
  const MarkerEditResult({
    required this.action,
    required this.color,
    required this.size,
    required this.markerType,
    required this.shape,
    required this.number,
  });
}

/// マーカーの種別・色・大きさ・形・番号・削除操作を行う共通編集ダイアログ。
/// PDF/写真どちらのプレビュー画面からも同じUIを利用する。
/// (※「指摘内容」の自由入力欄は廃止)
Future<MarkerEditResult?> showMarkerEditDialog(
  BuildContext context, {
  required PdfMarker marker,
}) {
  int selectedType = marker.markerType;
  int selectedColor = marker.colorValue;
  double selectedSize = marker.size;
  int selectedShape = marker.shape;
  final numberController = TextEditingController(text: '${marker.number}');

  const typeOptions = [
    (PdfMarker.typeNumber, Icons.looks_one_outlined, '番号'),
    (PdfMarker.typeLine, Icons.horizontal_rule, '線のみ'),
    (PdfMarker.typeCheckV, Icons.check, 'レ点'),
    (PdfMarker.typeHollowCircle, Icons.radio_button_unchecked, '○チェック'),
  ];

  return showDialog<MarkerEditResult>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setStateDialog) => AlertDialog(
        title: const Text('マーカーを編集'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // フリーハンド(自由描画)マーカーは軌跡データを持つため、他の
              // 種類(番号・線・チェック等)への変更は不可とし、種類選択欄自体を
              // 表示しない(色・大きさの変更と削除のみ行える)。
              if (marker.markerType != PdfMarker.typeFreehand) ...[
                const Text('種類', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: typeOptions.map((t) {
                    final isSelected = selectedType == t.$1;
                    return ChoiceChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(t.$2, size: 16, color: isSelected ? Colors.white : const Color(0xFF1565C0)),
                          const SizedBox(width: 4),
                          Text(t.$3),
                        ],
                      ),
                      selected: isSelected,
                      selectedColor: const Color(0xFF1565C0),
                      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black87, fontSize: 12),
                      onSelected: (_) => setStateDialog(() => selectedType = t.$1),
                    );
                  }).toList(),
                ),
              ] else ...[
                Row(
                  children: const [
                    Icon(Icons.edit, size: 16, color: Color(0xFF1565C0)),
                    SizedBox(width: 6),
                    Text('フリーハンド(自由描画)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
              if (selectedType == PdfMarker.typeNumber) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: numberController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '番号',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text('色', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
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
              Row(
                children: [
                  const Text('大きさ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 8),
                  Text('${selectedSize.toInt()}px',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                ],
              ),
              Slider(
                value: selectedSize.clamp(PdfMarker.minSize, PdfMarker.maxSize),
                min: PdfMarker.minSize,
                max: PdfMarker.maxSize,
                divisions: ((PdfMarker.maxSize - PdfMarker.minSize) / 2).round(),
                label: '${selectedSize.toInt()}',
                onChanged: (v) => setStateDialog(() => selectedSize = v),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: markerSizeOptions.map((s) {
                  final isSelected = (s - selectedSize).abs() < 0.5;
                  return GestureDetector(
                    onTap: () => setStateDialog(() => selectedSize = s),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFF1565C0) : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${s.toInt()}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isSelected ? Colors.white : Colors.black54,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (selectedType == PdfMarker.typeNumber) ...[
                const SizedBox(height: 12),
                const Text('形', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('丸'),
                      selected: selectedShape == PdfMarker.shapeCircle,
                      onSelected: (_) => setStateDialog(() => selectedShape = PdfMarker.shapeCircle),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('四角'),
                      selected: selectedShape == PdfMarker.shapeSquare,
                      onSelected: (_) => setStateDialog(() => selectedShape = PdfMarker.shapeSquare),
                    ),
                  ],
                ),
              ],
              if (selectedType == PdfMarker.typeNumber || selectedType == PdfMarker.typeLine) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(
                    context,
                    MarkerEditResult(
                      action: 'reset_label',
                      color: selectedColor,
                      size: selectedSize,
                      markerType: selectedType,
                      shape: selectedShape,
                      number: int.tryParse(numberController.text) ?? marker.number,
                    ),
                  ),
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                  label: Text(selectedType == PdfMarker.typeNumber
                      ? '番号の位置をタップ地点に戻す'
                      : '線の長さ・向きをリセット'),
                ),
                const SizedBox(height: 4),
                Text(
                  selectedType == PdfMarker.typeNumber
                      ? '※ 番号はドラッグで移動できます。タップした位置(アンカー)は白丸で表示され、こちらもドラッグで微調整できます。'
                      : '※ 線の先端(丸いハンドル)をドラッグすると、好きな方向・長さに線を引っ張れます。タップした位置(アンカー)は白丸で表示され、こちらもドラッグで微調整できます。',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ] else if (selectedType == PdfMarker.typeFreehand)
                Text(
                  '※ なぞった線の形は変更できません。ドラッグすると線全体を移動できます。形を描き直したい場合は削除してから描き直してください。',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                )
              else
                Text(
                  '※ マーカーは直接ドラッグして位置を調整できます。',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(
                action: 'delete',
                color: selectedColor,
                size: selectedSize,
                markerType: selectedType,
                shape: selectedShape,
                number: int.tryParse(numberController.text) ?? marker.number,
              ),
            ),
            child: const Text('削除', style: TextStyle(color: Colors.redAccent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(
                action: 'cancel',
                color: selectedColor,
                size: selectedSize,
                markerType: selectedType,
                shape: selectedShape,
                number: int.tryParse(numberController.text) ?? marker.number,
              ),
            ),
            child: const Text('閉じる'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
              context,
              MarkerEditResult(
                action: 'save',
                color: selectedColor,
                size: selectedSize,
                markerType: selectedType,
                shape: selectedShape,
                number: int.tryParse(numberController.text) ?? marker.number,
              ),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
