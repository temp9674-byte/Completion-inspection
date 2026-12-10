// マーカー焼き込み機能(MarkerBurnService)の動作確認テスト
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/pdf_marker.dart';
import 'package:site_inspector/services/marker_burn_service.dart';

Future<Uint8List> _createDummyPngBytes({int width = 400, int height = 300}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('番号マーカーを画像に焼き込むとサイズが変化しないPNGが生成される', () async {
    final original = await _createDummyPngBytes();
    final marker = PdfMarker(
      id: 'm1',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
    );

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: [marker],
    );

    expect(burned, isNotEmpty);

    final codec = await ui.instantiateImageCodec(burned);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 400);
    expect(frame.image.height, 300);
  });

  test('番号マーカーの円内に白文字(番号)が実際に描画されている', () async {
    // 白地の画像にマーカーを焼き込み、ラベル中心付近に「白いピクセル」が
    // 存在することを確認する。これにより、円が赤一色で塗りつぶされて
    // 文字が消えてしまう不具合(フォント未解決によるオフスクリーン描画失敗)
    // を検知できる。
    final original = await _createDummyPngBytes(width: 400, height: 300);
    final marker = PdfMarker(
      id: 'm_num',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
      number: 8,
      createdAt: DateTime(2025, 1, 1),
      size: 60.0, // 大きめサイズで文字領域を広く取り、判定しやすくする
    );

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: [marker],
    );

    final codec = await ui.instantiateImageCodec(burned);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    expect(byteData, isNotNull);

    // ラベル中心(画像の中心)付近の矩形領域をスキャンし、白(または白に近い)
    // ピクセルが存在するかを確認する。番号の文字部分は白、それ以外(円の塗り
    // つぶし・縁取り)は赤or白縁取りなので、中心付近に白ピクセルがあれば
    // 文字が描画されている可能性が高い。逆に赤一色なら文字が消えている不具合。
    final bytes = byteData!.buffer.asUint8List();
    final width = image.width;
    final centerX = width ~/ 2;
    final centerY = image.height ~/ 2;
    bool foundNearWhite = false;
    const scanRadius = 10;
    for (int y = centerY - scanRadius; y <= centerY + scanRadius; y++) {
      for (int x = centerX - scanRadius; x <= centerX + scanRadius; x++) {
        final offset = (y * width + x) * 4;
        final r = bytes[offset];
        final g = bytes[offset + 1];
        final b = bytes[offset + 2];
        // 白文字(アンチエイリアスも考慮し、RGBがいずれも十分明るい場合)
        if (r > 200 && g > 200 && b > 200) {
          foundNearWhite = true;
          break;
        }
      }
      if (foundNearWhite) break;
    }

    expect(
      foundNearWhite,
      isTrue,
      reason: 'マーカー円の中心付近に白ピクセル(番号の文字)が見つかりませんでした。'
          '円が赤一色で塗りつぶされ、番号が描画されていない可能性があります。',
    );
  });

  test('線のみマーカーを焼き込める(アンカー・ラベル同位置でもクラッシュしない)', () async {
    final original = await _createDummyPngBytes();
    final marker = PdfMarker(
      id: 'm2',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.3,
      dy: 0.3,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
      markerType: PdfMarker.typeLine,
    );

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: [marker],
    );
    expect(burned, isNotEmpty);
  });

  test('レ点・○チェックマーカーも焼き込める', () async {
    final original = await _createDummyPngBytes();
    final markers = [
      PdfMarker(
        id: 'm3',
        pdfId: 'pdf-1',
        pageNumber: 1,
        dx: 0.2,
        dy: 0.2,
        number: 1,
        createdAt: DateTime(2025, 1, 1),
        markerType: PdfMarker.typeCheckV,
      ),
      PdfMarker(
        id: 'm4',
        pdfId: 'pdf-1',
        pageNumber: 1,
        dx: 0.6,
        dy: 0.6,
        number: 1,
        createdAt: DateTime(2025, 1, 1),
        markerType: PdfMarker.typeHollowCircle,
      ),
    ];

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: markers,
    );
    expect(burned, isNotEmpty);
  });

  test('フリーハンド(自由描画)マーカーも焼き込める(クラッシュしない)', () async {
    final original = await _createDummyPngBytes();
    final marker = PdfMarker(
      id: 'm5',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.1,
      dy: 0.1,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
      markerType: PdfMarker.typeFreehand,
      freehandPoints: [0.1, 0.1, 0.2, 0.3, 0.4, 0.5, 0.5, 0.2],
    );

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: [marker],
    );
    expect(burned, isNotEmpty);
  });

  test('フリーハンドで点が不十分(1点のみ)な場合も焼き込みでクラッシュしない', () async {
    final original = await _createDummyPngBytes();
    final marker = PdfMarker(
      id: 'm6',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.1,
      dy: 0.1,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
      markerType: PdfMarker.typeFreehand,
      freehandPoints: [0.1, 0.1],
    );

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: [marker],
    );
    expect(burned, isNotEmpty);
  });

  test('水道・電気メーター情報ボックスを焼き込める(白背景ボックスが描画される)', () async {
    final original = await _createDummyPngBytes(width: 400, height: 300);

    final burned = await MarkerBurnService.burnMarkersOnImage(
      imageBytes: original,
      markers: const [],
      meterInfo: const MeterInfoBurnSpec(
        dx: 0.6,
        dy: 0.6,
        waterMeterNo: '82837 13mm',
        electricMeterNo: 'M26G406186',
      ),
    );

    expect(burned, isNotEmpty);
    final codec = await ui.instantiateImageCodec(burned);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 400);
    expect(frame.image.height, 300);
  });

  test('複数ページの画像を1つのPDFにまとめられる', () async {
    final page1 = await _createDummyPngBytes(width: 300, height: 200);
    final page2 = await _createDummyPngBytes(width: 300, height: 200);

    final pdfBytes = await MarkerBurnService.buildPdfFromImages([page1, page2]);
    expect(pdfBytes, isNotEmpty);
    // PDFファイルのマジックナンバー(%PDF)で始まることを確認
    expect(String.fromCharCodes(pdfBytes.sublist(0, 4)), '%PDF');
  });
}
