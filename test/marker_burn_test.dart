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

  test('複数ページの画像を1つのPDFにまとめられる', () async {
    final page1 = await _createDummyPngBytes(width: 300, height: 200);
    final page2 = await _createDummyPngBytes(width: 300, height: 200);

    final pdfBytes = await MarkerBurnService.buildPdfFromImages([page1, page2]);
    expect(pdfBytes, isNotEmpty);
    // PDFファイルのマジックナンバー(%PDF)で始まることを確認
    expect(String.fromCharCodes(pdfBytes.sublist(0, 4)), '%PDF');
  });
}
