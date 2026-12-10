// ProjectProvider.duplicateProjectが図面・マーカーの実体を複製し、
// 元の案件と共有しないことを確認するテスト(優先4のバグ修正確認用)
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/drawing_pdf.dart';
import 'package:site_inspector/models/pdf_marker.dart';
import 'package:site_inspector/providers/project_provider.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp(
      'project_duplicate_test_',
    );
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    await StorageService.init();
  });

  tearDown(() async {
    await StorageService.placeNotesBox.deleteFromDisk();
    await StorageService.projectsBox.deleteFromDisk();
    await StorageService.drawingsBox.deleteFromDisk();
    await StorageService.markersBox.deleteFromDisk();
    await StorageService.settingsBox.deleteFromDisk();
  });

  test('案件複製時に図面(DrawingPdf)は新しい実体として複製され、IDが別になる', () async {
    final provider = ProjectProvider();
    final source = provider.current;

    final drawing = DrawingPdf(
      id: 'drawing-orig',
      fileName: 'orig.png',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
      role: DrawingRole.floor1,
    );
    await StorageService.drawingsBox.put(drawing.id, drawing);
    source.pdfIds.add(drawing.id);
    await source.save();

    final duplicated = await provider.duplicateProject(source.id);

    expect(duplicated.pdfIds.length, 1);
    final newPdfId = duplicated.pdfIds.first;
    expect(newPdfId, isNot(equals(drawing.id)));

    final newDrawing = StorageService.drawingsBox.get(newPdfId);
    expect(newDrawing, isNotNull);
    expect(newDrawing!.fileName, 'orig.png');
    expect(newDrawing.role, DrawingRole.floor1);
    expect(newDrawing.bytes, [1, 2, 3]);
  });

  test('複製後に複製側の図面を削除しても、元の案件の図面は消えない(バグ修正確認)', () async {
    final provider = ProjectProvider();
    final source = provider.current;

    final drawing = DrawingPdf(
      id: 'drawing-orig-2',
      fileName: 'orig2.png',
      bytes: Uint8List.fromList([4, 5, 6]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
    );
    await StorageService.drawingsBox.put(drawing.id, drawing);
    source.pdfIds.add(drawing.id);
    await source.save();

    final marker = await provider.addMarker(
      pdfId: drawing.id,
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
    );

    final duplicated = await provider.duplicateProject(source.id);
    final newPdfId = duplicated.pdfIds.first;

    // 複製側(現在の案件)の図面を削除
    await provider.removePdf(newPdfId);

    // 複製側の図面は消えている
    expect(StorageService.drawingsBox.get(newPdfId), isNull);

    // 元の案件の図面・マーカーは無事残っている
    expect(StorageService.drawingsBox.get(drawing.id), isNotNull);
    expect(StorageService.markersBox.get(marker.id), isNotNull);
    final refreshedSource = StorageService.projectsBox.get(source.id);
    expect(refreshedSource!.pdfIds, contains(drawing.id));
  });

  test('複製時にマーカーも実体複製され、番号・座標・種別が引き継がれる', () async {
    final provider = ProjectProvider();
    final source = provider.current;

    final drawing = DrawingPdf(
      id: 'drawing-orig-3',
      fileName: 'orig3.png',
      bytes: Uint8List.fromList([7]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
    );
    await StorageService.drawingsBox.put(drawing.id, drawing);
    source.pdfIds.add(drawing.id);
    await source.save();

    final marker = await provider.addMarker(
      pdfId: drawing.id,
      pageNumber: 2,
      dx: 0.25,
      dy: 0.75,
      number: 5,
    );

    final duplicated = await provider.duplicateProject(source.id);
    final newPdfId = duplicated.pdfIds.first;

    final newMarkers = StorageService.markersBox.values
        .where((m) => m.pdfId == newPdfId)
        .toList();
    expect(newMarkers.length, 1);
    final newMarker = newMarkers.first;
    expect(newMarker.id, isNot(equals(marker.id)));
    expect(newMarker.pageNumber, 2);
    expect(newMarker.dx, 0.25);
    expect(newMarker.dy, 0.75);
    expect(newMarker.number, 5);
  });

  test(
    '複製時にフリーハンド(赤ペン)マーカーのfreehandPointsも引き継がれる(優先度C修正確認)',
    () async {
      final provider = ProjectProvider();
      final source = provider.current;

      final drawing = DrawingPdf(
        id: 'drawing-orig-4',
        fileName: 'orig4.png',
        bytes: Uint8List.fromList([9]),
        addedAt: DateTime.now(),
        mimeType: 'image/png',
      );
      await StorageService.drawingsBox.put(drawing.id, drawing);
      source.pdfIds.add(drawing.id);
      await source.save();

      final points = [0.1, 0.1, 0.2, 0.2, 0.3, 0.1];
      final freehandMarker = await provider.addFreehandMarker(
        pdfId: drawing.id,
        pageNumber: 1,
        points: points,
      );
      expect(freehandMarker, isNotNull);

      final duplicated = await provider.duplicateProject(source.id);
      final newPdfId = duplicated.pdfIds.first;

      final newMarkers = StorageService.markersBox.values
          .where((m) => m.pdfId == newPdfId)
          .toList();
      expect(newMarkers.length, 1);
      final newMarker = newMarkers.first;
      expect(newMarker.id, isNot(equals(freehandMarker!.id)));
      expect(newMarker.markerType, PdfMarker.typeFreehand);
      // 修正前はfreehandPointsが引き継がれずnullになっていたため、
      // 複製先で赤ペンの軌跡が消えてしまっていた。
      expect(newMarker.freehandPoints, points);

      // 元の案件側のフリーハンド軌跡は複製の影響を受けず残っている
      final originalMarkerAfter = StorageService.markersBox.get(
        freehandMarker.id,
      );
      expect(originalMarkerAfter, isNotNull);
      expect(originalMarkerAfter!.freehandPoints, points);
    },
  );
}
