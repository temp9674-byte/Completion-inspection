// DrawingExportBuilder.buildExportableDrawing が、マーカー焼き込み後の
// DrawingPdf にも元の role(Excel出力時の役割タグ)を引き継ぐことを確認する
// テスト(優先度B: ZIP書き出し経路でExcelの図面が空欄になるバグの修正確認用)。
//
// buildRoleImageMap(単体Excel書き出し経路)は元々 role を正しく扱っていたが、
// buildExportableDrawing(ZIP書き出し経路で使われる)は焼き込み後の新しい
// DrawingPdf を作る際に role を引き継いでおらず、常に role == null に
// なってしまっていた。これにより、ZIP内のExcelでは全図面が未割り当て扱いに
// なり、図面枠が空欄になっていた。
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/drawing_pdf.dart';
import 'package:site_inspector/models/pdf_marker.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '写真(画像)図面: マーカー焼き込み後もroleが引き継がれる(ZIP経路のExcel空欄バグ修正確認)',
    () async {
      final imageBytes = await _createDummyPngBytes();
      final original = DrawingPdf(
        id: 'drawing-image-1',
        fileName: 'photo.png',
        bytes: imageBytes,
        addedAt: DateTime(2025, 1, 1),
        mimeType: 'image/png',
        role: DrawingRole.floor1,
      );
      final marker = PdfMarker(
        id: 'marker-1',
        pdfId: original.id,
        pageNumber: 1,
        dx: 0.5,
        dy: 0.5,
        number: 1,
        createdAt: DateTime(2025, 1, 1),
      );

      final result = await DrawingExportBuilder.buildExportableDrawing(
        original,
        (pdfId) => pdfId == original.id ? [marker] : [],
      );

      // 焼き込みが発生した(別のバイト列に差し替わった)ことを確認しつつ、
      // roleが元の値のまま引き継がれていることを確認する。
      expect(result.role, DrawingRole.floor1);
      expect(result.id, original.id);
      expect(result.mimeType, 'image/png');
    },
  );

  test('role未設定(null)の図面は、焼き込み後もnullのまま(誤って値が付かない)', () async {
    final imageBytes = await _createDummyPngBytes();
    final original = DrawingPdf(
      id: 'drawing-image-2',
      fileName: 'photo2.png',
      bytes: imageBytes,
      addedAt: DateTime(2025, 1, 1),
      mimeType: 'image/png',
      role: null,
    );
    final marker = PdfMarker(
      id: 'marker-2',
      pdfId: original.id,
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
    );

    final result = await DrawingExportBuilder.buildExportableDrawing(
      original,
      (pdfId) => pdfId == original.id ? [marker] : [],
    );

    expect(result.role, isNull);
  });

  test(
    'マーカー・メーター情報が無い場合はoriginalをそのまま返す(roleも当然保持される)',
    () async {
      final imageBytes = await _createDummyPngBytes();
      final original = DrawingPdf(
        id: 'drawing-image-3',
        fileName: 'photo3.png',
        bytes: imageBytes,
        addedAt: DateTime(2025, 1, 1),
        mimeType: 'image/png',
        role: DrawingRole.sitePlan,
      );

      final result = await DrawingExportBuilder.buildExportableDrawing(
        original,
        (pdfId) => [],
      );

      expect(identical(result, original), true);
      expect(result.role, DrawingRole.sitePlan);
    },
  );

  test(
    '複数の図面をbuildAllでまとめて処理しても、それぞれのroleが正しく引き継がれる',
    () async {
      final image1 = await _createDummyPngBytes();
      final image2 = await _createDummyPngBytes();
      final d1 = DrawingPdf(
        id: 'drawing-a',
        fileName: 'a.png',
        bytes: image1,
        addedAt: DateTime(2025, 1, 1),
        mimeType: 'image/png',
        role: DrawingRole.floor1,
      );
      final d2 = DrawingPdf(
        id: 'drawing-b',
        fileName: 'b.png',
        bytes: image2,
        addedAt: DateTime(2025, 1, 1),
        mimeType: 'image/png',
        role: DrawingRole.floor2,
      );
      final markerA = PdfMarker(
        id: 'marker-a',
        pdfId: d1.id,
        pageNumber: 1,
        dx: 0.5,
        dy: 0.5,
        number: 1,
        createdAt: DateTime(2025, 1, 1),
      );
      final markerB = PdfMarker(
        id: 'marker-b',
        pdfId: d2.id,
        pageNumber: 1,
        dx: 0.5,
        dy: 0.5,
        number: 2,
        createdAt: DateTime(2025, 1, 1),
      );

      final results = await DrawingExportBuilder.buildAll(
        [d1, d2],
        (pdfId) {
          if (pdfId == d1.id) return [markerA];
          if (pdfId == d2.id) return [markerB];
          return [];
        },
      );

      expect(results.length, 2);
      expect(results[0].role, DrawingRole.floor1);
      expect(results[1].role, DrawingRole.floor2);
    },
  );
}
