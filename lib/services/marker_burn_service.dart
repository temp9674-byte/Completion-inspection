import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart'
    show
        Color,
        Colors,
        Offset,
        Size,
        FontWeight,
        TextPainter,
        TextSpan,
        TextStyle,
        TextDirection,
        TextAlign;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../models/pdf_marker.dart';

/// 画像(PDFページのレンダリング結果・写真)にマーカーを焼き込み、
/// 書き出し用のPNGバイト列を生成するサービス。
///
/// 画面表示(MarkerAnnotatedImage/MarkerPin)と同じ見た目になるよう、
/// マーカーの位置(dx, dy: 0.0〜1.0の相対座標)・大きさ(size: 表示px基準)を
/// 対象画像の実ピクセルサイズに合わせてスケーリングしながら描画する。
class MarkerBurnService {
  /// 画面上でのマーカー表示を基準にした想定キャンバス幅(px)。
  /// marker.size は配置時の画面幅を基準にしたpx値のため正確な対応は取れないが、
  /// 本アプリは主にスマートフォンでの利用を想定しているため、一般的な
  /// スマートフォンの画面幅(論理ピクセル)を基準値として比率変換する。
  static const double _referenceCanvasWidth = 420.0;

  /// 1枚の画像(PNG/JPEG等のバイト列)にマーカー一覧を焼き込み、
  /// PNGバイト列として返す。
  ///
  /// [meterInfo] が非nullの場合、指定した相対位置(dx, dy)に
  /// 「水道メーター№」(上段)「電気メーター№」(下段)の情報ボックスも
  /// 焼き込む(画面表示のMeterInfoBoxと同じ見た目になるようにする)。
  static Future<Uint8List> burnMarkersOnImage({
    required Uint8List imageBytes,
    required List<PdfMarker> markers,
    MeterInfoBurnSpec? meterInfo,
  }) async {
    final codec = await ui.instantiateImageCodec(imageBytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final width = image.width.toDouble();
    final height = image.height.toDouble();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width, height));

    // 元画像を描画
    canvas.drawImage(image, Offset.zero, ui.Paint());

    // 表示px基準のマーカーサイズを、実画像の解像度に合わせて拡大縮小する係数
    final scale = width / _referenceCanvasWidth;

    for (final m in markers) {
      _drawMarker(canvas, m, Size(width, height), scale);
    }

    if (meterInfo != null) {
      _drawMeterInfo(canvas, meterInfo, Size(width, height), scale);
    }

    final picture = recorder.endRecording();
    final outputImage = await picture.toImage(width.round(), height.round());
    final byteData = await outputImage.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    outputImage.dispose();
    return byteData!.buffer.asUint8List();
  }

  static void _drawMarker(ui.Canvas canvas, PdfMarker m, Size size, double scale) {
    final anchor = Offset(m.dx * size.width, m.dy * size.height);
    final label = Offset(
      (m.dx + m.labelDx) * size.width,
      (m.dy + m.labelDy) * size.height,
    );
    final markerSize = m.size * scale;
    final color = Color(m.colorValue);

    switch (m.markerType) {
      case PdfMarker.typeLine:
        _drawLine(canvas, anchor, label, markerSize, color);
        break;
      case PdfMarker.typeCheckV:
        _drawCheck(canvas, anchor, markerSize, color);
        break;
      case PdfMarker.typeHollowCircle:
        _drawHollowCircle(canvas, anchor, markerSize, color);
        break;
      case PdfMarker.typeFreehand:
        _drawFreehand(canvas, m, size, markerSize, color);
        break;
      case PdfMarker.typeNumber:
      default:
        _drawNumber(canvas, anchor, label, markerSize, color, m);
        break;
    }
  }

  /// フリーハンド(自由描画)の軌跡を焼き込む。[m.freehandPoints] は
  /// ページ幅・高さに対する相対座標(0.0〜1.0)の dx, dy を交互に並べた配列。
  /// 点が2点未満(軌跡として不十分)の場合は何も描画しない。
  /// [markerSize] は画面表示px基準の marker.size を実画像の解像度に
  /// 合わせてスケーリング済みの値(画面表示(_FreehandPainter)と線の太さの
  /// 見た目の比率を揃えるため)。
  static void _drawFreehand(
    ui.Canvas canvas,
    PdfMarker m,
    Size size,
    double markerSize,
    Color color,
  ) {
    final points = m.freehandPoints;
    if (points == null || points.length < 4) return;

    final path = ui.Path();
    for (var i = 0; i + 1 < points.length; i += 2) {
      final p = Offset(points[i] * size.width, points[i + 1] * size.height);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }

    final strokeWidth = math.max(2.0, markerSize * 0.22);
    final paint = ui.Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..style = ui.PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  static void _drawLine(ui.Canvas canvas, Offset anchor, Offset label, double size, Color color) {
    final thickness = math.max(3.0, size * 0.22);
    final distance = (anchor - label).distance;
    final paint = ui.Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = ui.StrokeCap.round
      ..style = ui.PaintingStyle.stroke;
    if (distance < 1.0) {
      final defaultLength = size * 1.7;
      canvas.drawLine(anchor, anchor + Offset(defaultLength, 0), paint);
    } else {
      canvas.drawLine(anchor, label, paint);
    }
  }

  static void _drawCheck(ui.Canvas canvas, Offset center, double size, Color color) {
    final half = size / 2;
    final topLeft = center - Offset(half, half);
    final path = ui.Path()
      ..moveTo(topLeft.dx + size * 0.12, topLeft.dy + size * 0.52)
      ..lineTo(topLeft.dx + size * 0.42, topLeft.dy + size * 0.82)
      ..lineTo(topLeft.dx + size * 0.90, topLeft.dy + size * 0.20);

    final strokeWidth = math.max(3.0, size * 0.18);
    final haloPaint = ui.Paint()
      ..color = Colors.white
      ..strokeWidth = strokeWidth + 2.5
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..style = ui.PaintingStyle.stroke;
    canvas.drawPath(path, haloPaint);

    final paint = ui.Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..style = ui.PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  static void _drawHollowCircle(ui.Canvas canvas, Offset center, double size, Color color) {
    final borderWidth = math.max(3.0, size * 0.16);
    final paint = ui.Paint()
      ..color = color
      ..strokeWidth = borderWidth
      ..style = ui.PaintingStyle.stroke;
    canvas.drawCircle(center, size / 2 - borderWidth / 2, paint);
  }

  static void _drawNumber(
    ui.Canvas canvas,
    Offset anchor,
    Offset label,
    double size,
    Color color,
    PdfMarker m,
  ) {
    final distance = (anchor - label).distance;
    // アンカーとラベルがずれている場合は引き出し線を描く
    if (distance >= 1.0) {
      final linePaint = ui.Paint()
        ..color = color.withValues(alpha: 0.85)
        ..strokeWidth = 2.0
        ..style = ui.PaintingStyle.stroke;
      canvas.drawLine(anchor, label, linePaint);
      canvas.drawCircle(anchor, 2.5, ui.Paint()..color = color);
    }

    final isSquare = m.shape == PdfMarker.shapeSquare;
    final fillPaint = ui.Paint()..color = color;
    // 縁取りの太さは円・四角のサイズに応じて拡大縮小する(画面表示のMarkerPin
    // は固定2.0pxのBorder.allだが、書き出し画像は解像度が大きく異なるため
    // 固定幅だと高解像度画像では見えなくなってしまう)。
    final borderWidth = math.max(2.0, size * 0.08);
    final borderPaint = ui.Paint()
      ..color = Colors.white
      ..strokeWidth = borderWidth
      ..style = ui.PaintingStyle.stroke;

    if (isSquare) {
      final rect = ui.Rect.fromCenter(center: label, width: size, height: size);
      final rrect = ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(size * 0.2));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, borderPaint);
    } else {
      canvas.drawCircle(label, size / 2, fillPaint);
      canvas.drawCircle(label, size / 2 - borderWidth / 2, borderPaint);
    }

    final fontSize = math.max(8.0, size * 0.46);
    // dart:ui の ParagraphBuilder を直接使うと、画面に一度も表示されない
    // オフスクリーン描画(書き出し処理)ではフォントの読み込みタイミングの
    // 都合で文字が描画されず、円だけが塗りつぶされてしまう場合がある。
    // 画面表示(MarkerPin)と同じ Flutter の TextPainter を使うことで、
    // 確実にフォントを解決してから描画する。
    final textPainter = TextPainter(
      text: TextSpan(
        text: '${m.number}',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    final textOffset = Offset(
      label.dx - textPainter.width / 2,
      label.dy - textPainter.height / 2,
    );
    textPainter.paint(canvas, textOffset);
  }

  /// 水道・電気メーター№情報ボックスを焼き込む(MeterInfoBoxウィジェットと
  /// 同等の見た目: 白背景・赤枠・2行テキスト「水道メータ№ xxx」「電気メータ№ xxx」)。
  /// [spec.dx, spec.dy] は画像幅・高さに対する相対座標(ボックスの左上基準)。
  static void _drawMeterInfo(
    ui.Canvas canvas,
    MeterInfoBurnSpec spec,
    Size size,
    double scale,
  ) {
    final fontSize = 11.0 * scale;
    final padH = 8.0 * scale;
    final padV = 5.0 * scale;
    final lineGap = 2.0 * scale;

    final waterText = '水道メータ№ ${spec.waterMeterNo}';
    final electricText = '電気メータ№ ${spec.electricMeterNo}';
    final textStyle = TextStyle(
      color: Colors.black87,
      fontWeight: FontWeight.bold,
      fontSize: fontSize,
    );

    TextPainter buildPainter(String text) => TextPainter(
          text: TextSpan(text: text, style: textStyle),
          textAlign: TextAlign.left,
          textDirection: TextDirection.ltr,
        )..layout();

    final waterPainter = buildPainter(waterText);
    final electricPainter = buildPainter(electricText);

    final contentWidth = math.max(waterPainter.width, electricPainter.width);
    final contentHeight = waterPainter.height + lineGap + electricPainter.height;
    final boxWidth = contentWidth + padH * 2;
    final boxHeight = contentHeight + padV * 2;

    final origin = Offset(spec.dx * size.width, spec.dy * size.height);
    final rect = ui.Rect.fromLTWH(origin.dx, origin.dy, boxWidth, boxHeight);
    final rrect = ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(4 * scale));

    canvas.drawRRect(rrect, ui.Paint()..color = const Color(0xEBFFFFFF));
    canvas.drawRRect(
      rrect,
      ui.Paint()
        ..color = const Color(0xFFE53935)
        ..strokeWidth = 1.5 * scale
        ..style = ui.PaintingStyle.stroke,
    );

    waterPainter.paint(canvas, Offset(origin.dx + padH, origin.dy + padV));
    electricPainter.paint(
      canvas,
      Offset(origin.dx + padH, origin.dy + padV + waterPainter.height + lineGap),
    );
  }

  /// 複数ページ分のPNGバイト列を1つのPDFファイルにまとめる。
  /// (元のPDFの文字情報等は失われるが、マーカーを焼き込んだ見た目をそのまま
  /// 1ページ1画像として保持できる)
  static Future<Uint8List> buildPdfFromImages(List<Uint8List> pageImages) async {
    final doc = pw.Document();
    for (final pngBytes in pageImages) {
      final image = pw.MemoryImage(pngBytes);
      doc.addPage(
        pw.Page(
          pageFormat: pw_pdf.PdfPageFormat(
            image.width!.toDouble(),
            image.height!.toDouble(),
            marginAll: 0,
          ),
          build: (context) => pw.Image(image, fit: pw.BoxFit.fill),
        ),
      );
    }
    return doc.save();
  }
}

/// 水道・電気メーター№情報ボックスを書き出し画像に焼き込むための指定値。
/// [dx], [dy] はページ画像の幅・高さに対する相対座標(ボックス左上基準)。
class MeterInfoBurnSpec {
  final double dx;
  final double dy;
  final String waterMeterNo;
  final String electricMeterNo;

  const MeterInfoBurnSpec({
    required this.dx,
    required this.dy,
    required this.waterMeterNo,
    required this.electricMeterNo,
  });
}
