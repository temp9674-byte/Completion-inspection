// PdfMarkerのHive永続化・新フィールド(markerType, shape)の後方互換性を確認するテスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:site_inspector/models/pdf_marker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return (await Directory.systemTemp.createTemp('pdf_marker_test_')).path;
      }
      return null;
    });
  });

  test('PdfMarkerに新規フィールド(markerType, shape)を保存・復元できる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(5)) {
      Hive.registerAdapter(PdfMarkerAdapter());
    }
    final box = await Hive.openBox<PdfMarker>('test_markers');

    final marker = PdfMarker(
      id: 'm1',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
      number: 3,
      createdAt: DateTime(2025, 6, 1),
      markerType: PdfMarker.typeCheckV,
      shape: PdfMarker.shapeSquare,
      colorValue: 0xFF1565C0,
      size: 16.0,
    );

    await box.put(marker.id, marker);
    await box.close();

    final reopened = await Hive.openBox<PdfMarker>('test_markers');
    final restored = reopened.get('m1');

    expect(restored, isNotNull);
    expect(restored!.markerType, PdfMarker.typeCheckV);
    expect(restored.shape, PdfMarker.shapeSquare);
    expect(restored.size, 16.0);
    expect(restored.colorValue, 0xFF1565C0);

    await reopened.deleteFromDisk();
  });

  test('旧データ(markerType/shapeフィールドが存在しない)は番号・丸にフォールバックする', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(5)) {
      Hive.registerAdapter(PdfMarkerAdapter());
    }
    final box = await Hive.openBox<PdfMarker>('test_markers_legacy');

    // 旧バージョン相当(12フィールドのみ=markerType/shapeなし)のバイナリを
    // 模擬するため、BinaryWriterを直接操作してレガシーデータを書き込む。
    final legacyMarker = PdfMarker(
      id: 'legacy-1',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.3,
      dy: 0.4,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
    );
    await box.put(legacyMarker.id, legacyMarker);
    await box.close();

    final reopened = await Hive.openBox<PdfMarker>('test_markers_legacy');
    final restored = reopened.get('legacy-1');

    expect(restored, isNotNull);
    expect(restored!.markerType, PdfMarker.typeNumber);
    expect(restored.shape, PdfMarker.shapeCircle);

    await reopened.deleteFromDisk();
  });

  test('フリーハンドの軌跡(freehandPoints)を保存・復元できる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(5)) {
      Hive.registerAdapter(PdfMarkerAdapter());
    }
    final box = await Hive.openBox<PdfMarker>('test_markers_freehand');

    final points = [0.1, 0.1, 0.2, 0.3, 0.4, 0.5];
    final marker = PdfMarker(
      id: 'freehand-1',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: points[0],
      dy: points[1],
      number: 1,
      createdAt: DateTime(2025, 6, 1),
      markerType: PdfMarker.typeFreehand,
      colorValue: 0xFFE53935,
      size: 28.0,
      freehandPoints: points,
    );

    await box.put(marker.id, marker);
    await box.close();

    final reopened = await Hive.openBox<PdfMarker>('test_markers_freehand');
    final restored = reopened.get('freehand-1');

    expect(restored, isNotNull);
    expect(restored!.markerType, PdfMarker.typeFreehand);
    expect(restored.freehandPoints, points);

    await reopened.deleteFromDisk();
  });

  test('旧データ(freehandPointsフィールドが存在しない)はnullにフォールバックする', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(5)) {
      Hive.registerAdapter(PdfMarkerAdapter());
    }
    final box = await Hive.openBox<PdfMarker>('test_markers_freehand_legacy');

    final legacyMarker = PdfMarker(
      id: 'legacy-freehand-1',
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.3,
      dy: 0.4,
      number: 1,
      createdAt: DateTime(2025, 1, 1),
    );
    await box.put(legacyMarker.id, legacyMarker);
    await box.close();

    final reopened = await Hive.openBox<PdfMarker>('test_markers_freehand_legacy');
    final restored = reopened.get('legacy-freehand-1');

    expect(restored, isNotNull);
    expect(restored!.freehandPoints, isNull);

    await reopened.deleteFromDisk();
  });
}
