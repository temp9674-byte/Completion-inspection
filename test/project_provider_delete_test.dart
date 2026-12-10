// ProjectProvider.deleteProjectが図面・マーカーも連鎖削除することを確認するテスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/drawing_pdf.dart';
import 'package:site_inspector/providers/project_provider.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp('project_delete_test_');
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

  test('案件を削除すると、その案件の図面・画像データ・マーカーもすべて削除される', () async {
    final provider = ProjectProvider();
    final project = provider.current;

    // 図面(画像)を1件追加
    final drawing = DrawingPdf(
      id: 'drawing-1',
      fileName: 'test.png',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
    );
    await StorageService.drawingsBox.put(drawing.id, drawing);
    project.pdfIds.add(drawing.id);
    await project.save();

    // その図面にマーカーを1件追加
    final marker = await provider.addMarker(
      pdfId: drawing.id,
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
    );

    expect(StorageService.drawingsBox.get(drawing.id), isNotNull);
    expect(StorageService.markersBox.get(marker.id), isNotNull);

    await provider.deleteProject(project.id);

    // 案件・図面・マーカーすべてが削除されている
    expect(StorageService.projectsBox.get(project.id), isNull);
    expect(StorageService.drawingsBox.get(drawing.id), isNull);
    expect(StorageService.markersBox.get(marker.id), isNull);
  });

  test('案件削除後、他の案件のデータには影響しない', () async {
    final provider = ProjectProvider();
    final projectA = provider.current;

    final drawingA = DrawingPdf(
      id: 'drawing-a',
      fileName: 'a.png',
      bytes: Uint8List.fromList([1]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
    );
    await StorageService.drawingsBox.put(drawingA.id, drawingA);
    projectA.pdfIds.add(drawingA.id);
    await projectA.save();

    final projectB = await provider.createNewProject();
    final drawingB = DrawingPdf(
      id: 'drawing-b',
      fileName: 'b.png',
      bytes: Uint8List.fromList([2]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
    );
    await StorageService.drawingsBox.put(drawingB.id, drawingB);
    projectB.pdfIds.add(drawingB.id);
    await projectB.save();

    await provider.deleteProject(projectA.id);

    expect(StorageService.projectsBox.get(projectA.id), isNull);
    expect(StorageService.drawingsBox.get(drawingA.id), isNull);
    // Bは無事残っている
    expect(StorageService.projectsBox.get(projectB.id), isNotNull);
    expect(StorageService.drawingsBox.get(drawingB.id), isNotNull);
  });

  test('マーカーを削除しても残りのマーカー番号は振り直されず、次の番号は最大値+1になる', () async {
    final provider = ProjectProvider();
    const pdfId = 'pdf-x';
    // マーカー番号は案件全体の通し番号になったため、対象の図面を
    // あらかじめ現在の案件に紐づけておく(実際の利用パターンに合わせる)。
    provider.current.pdfIds.add(pdfId);
    await provider.current.save();

    final m1 = await provider.addMarker(pdfId: pdfId, pageNumber: 1, dx: 0.1, dy: 0.1);
    final m2 = await provider.addMarker(pdfId: pdfId, pageNumber: 1, dx: 0.2, dy: 0.2);
    final m3 = await provider.addMarker(pdfId: pdfId, pageNumber: 1, dx: 0.3, dy: 0.3);
    expect([m1.number, m2.number, m3.number], [1, 2, 3]);

    // 真ん中(2番)を削除
    await provider.removeMarker(m2.id);

    final remaining = provider.markersForPdf(pdfId).map((m) => m.number).toList();
    // 欠番のまま(2が復活しない)
    expect(remaining, [1, 3]);

    // 次に追加するマーカーは案件全体の最大番号+1(4)になる
    expect(provider.nextMarkerNumber(), 4);
  });

  test('マーカー番号は同じ案件内の複数図面をまたいで通し番号になる', () async {
    final provider = ProjectProvider();
    const pdfIdA = 'pdf-a';
    const pdfIdB = 'pdf-b';
    provider.current.pdfIds.addAll([pdfIdA, pdfIdB]);
    await provider.current.save();

    final m1 = await provider.addMarker(pdfId: pdfIdA, pageNumber: 1, dx: 0.1, dy: 0.1);
    final m2 = await provider.addMarker(pdfId: pdfIdB, pageNumber: 1, dx: 0.2, dy: 0.2);
    final m3 = await provider.addMarker(pdfId: pdfIdA, pageNumber: 2, dx: 0.3, dy: 0.3);

    // 図面が違っても重複せず通し番号になる
    expect([m1.number, m2.number, m3.number], [1, 2, 3]);
    expect(provider.isMarkerNumberTaken(2), isTrue);
    expect(provider.isMarkerNumberTaken(2, excludeMarkerId: m2.id), isFalse);
    expect(provider.isMarkerNumberTaken(99), isFalse);
  });
}
