// 切り抜き(トリミング)機能のテスト:
// - CropService が相対範囲で画像を切り抜けること
// - DrawingExportBuilder が切り抜き図面を切り抜き後の1枚として書き出すこと
//   (マーカーが無くても切り抜きが適用されること)
// - buildRoleImageMap が切り抜き後の画像を返すこと
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/drawing_pdf.dart';
import 'package:site_inspector/services/crop_service.dart';
import 'package:site_inspector/services/drawing_export_builder.dart';

Future<Uint8List> _createDummyPngBytes({
  int width = 400,
  int height = 300,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData!.buffer.asUint8List();
}

Future<(int, int)> _imageSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final size = (frame.image.width, frame.image.height);
  frame.image.dispose();
  return size;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CropService: 左半分を切り抜くと幅が半分になる', () async {
    final png = await _createDummyPngBytes(width: 400, height: 300);
    final cropped = await CropService.cropImageBytes(
      imageBytes: png,
      left: 0,
      top: 0,
      right: 0.5,
      bottom: 1,
    );
    final (width, height) = await _imageSize(cropped);
    expect(width, 200);
    expect(height, 300);
  });

  test('CropService: 全体範囲の場合は元のバイト列をそのまま返す', () async {
    final png = await _createDummyPngBytes();
    final cropped = await CropService.cropImageBytes(
      imageBytes: png,
      left: 0,
      top: 0,
      right: 1,
      bottom: 1,
    );
    expect(identical(cropped, png), true);
  });

  test('切り抜き写真: マーカーが無くても切り抜きが適用されて書き出される', () async {
    final png = await _createDummyPngBytes(width: 400, height: 300);
    final original = DrawingPdf(
      id: 'crop-photo-1',
      fileName: 'plan_平面図1階.png',
      bytes: png,
      addedAt: DateTime(2025, 1, 1),
      mimeType: 'image/png',
      role: DrawingRole.floor1,
      cropPage: 1,
      cropLeft: 0,
      cropTop: 0,
      cropRight: 0.5,
      cropBottom: 1,
    );

    final result = await DrawingExportBuilder.buildExportableDrawing(
      original,
      (pdfId) => [],
    );

    expect(identical(result, original), false);
    expect(result.role, DrawingRole.floor1);
    // 書き出し結果には切り抜きフィールドを持たせない(二重切り抜き防止)
    expect(result.hasCrop, false);
    final (width, height) = await _imageSize(result.bytes);
    expect(width, 200);
    expect(height, 300);
  });

  test('buildRoleImageMap: 切り抜き図面は切り抜き後の画像が返る', () async {
    final png = await _createDummyPngBytes(width: 400, height: 300);
    final original = DrawingPdf(
      id: 'crop-photo-2',
      fileName: 'plan_平面図2階.png',
      bytes: png,
      addedAt: DateTime(2025, 1, 1),
      mimeType: 'image/png',
      role: DrawingRole.floor2,
      cropPage: 1,
      cropLeft: 0.5,
      cropTop: 0,
      cropRight: 1,
      cropBottom: 0.5,
    );

    final map = await DrawingExportBuilder.buildRoleImageMap(
      [original],
      (pdfId) => [],
    );

    expect(map.containsKey(DrawingRole.floor2), true);
    final (width, height) = await _imageSize(map[DrawingRole.floor2]!);
    expect(width, 200);
    expect(height, 150);
  });
}
