import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 画像(PDFページのレンダリング結果・写真)を相対範囲で切り抜くサービス。
///
/// 平面図シートの左半分(1階)・右半分(2階)や、立面図シートの4分割など、
/// 1枚のシートに複数図面が並ぶ場合に、必要な範囲だけをExcelの画像枠や
/// プレビューに表示するために使う。imageパッケージは使わず dart:ui の
/// instantiateImageCodec + Canvas.drawImageRect で切り抜く
/// (MarkerBurnService と同じ流儀)。
class CropService {
  /// [imageBytes](PNG/JPEG等)を相対範囲(left/top/right/bottom: 0.0〜1.0)で
  /// 切り抜いたPNGバイト列を返す。
  ///
  /// 範囲は 0.0〜1.0 にクランプし、最低1pxの大きさを保証する。
  /// 範囲が画像全体とほぼ同じ場合は、再エンコードを避けるため
  /// 元のバイト列をそのまま返す。
  static Future<Uint8List> cropImageBytes({
    required Uint8List imageBytes,
    required double left,
    required double top,
    required double right,
    required double bottom,
  }) async {
    final l = left.clamp(0.0, 1.0);
    final t = top.clamp(0.0, 1.0);
    final r = right.clamp(0.0, 1.0);
    final b = bottom.clamp(0.0, 1.0);
    if (l <= 0.001 && t <= 0.001 && r >= 0.999 && b >= 0.999) {
      return imageBytes;
    }

    final codec = await ui.instantiateImageCodec(imageBytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final srcW = image.width.toDouble();
    final srcH = image.height.toDouble();

    final srcLeft = (l * srcW).clamp(0.0, srcW - 1);
    final srcTop = (t * srcH).clamp(0.0, srcH - 1);
    final srcRight = math.max(srcLeft + 1, r * srcW).clamp(0.0, srcW);
    final srcBottom = math.max(srcTop + 1, b * srcH).clamp(0.0, srcH);
    final outW = (srcRight - srcLeft).round();
    final outH = (srcBottom - srcTop).round();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTRB(srcLeft, srcTop, srcRight, srcBottom),
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );

    final picture = recorder.endRecording();
    final outputImage = await picture.toImage(outW, outH);
    final byteData = await outputImage.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    outputImage.dispose();
    return byteData!.buffer.asUint8List();
  }
}
