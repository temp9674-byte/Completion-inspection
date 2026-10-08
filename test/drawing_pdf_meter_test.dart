// DrawingPdfのHive永続化・メーター№表示位置フィールドの後方互換性を確認するテスト
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:site_inspector/models/drawing_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return (await Directory.systemTemp.createTemp('drawing_pdf_meter_test_')).path;
      }
      return null;
    });
  });

  test('DrawingPdfのメーター№表示位置(meterInfoPage/Dx/Dy)を保存・復元できる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    final box = await Hive.openBox<DrawingPdf>('test_drawings_meter');

    final drawing = DrawingPdf(
      id: 'd1',
      fileName: 'test.pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime(2025, 6, 1),
      meterInfoPage: 2,
      meterInfoDx: 0.73,
      meterInfoDy: 0.81,
    );

    await box.put(drawing.id, drawing);
    await box.close();

    final reopened = await Hive.openBox<DrawingPdf>('test_drawings_meter');
    final restored = reopened.get('d1');

    expect(restored, isNotNull);
    expect(restored!.hasMeterInfoPosition, true);
    expect(restored.meterInfoPage, 2);
    expect(restored.meterInfoDx, 0.73);
    expect(restored.meterInfoDy, 0.81);

    await reopened.deleteFromDisk();
  });

  test('旧データ(meterInfoフィールドが存在しない)はhasMeterInfoPositionがfalseになる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    final box = await Hive.openBox<DrawingPdf>('test_drawings_meter_legacy');

    // meterInfo系フィールドを指定しない(=旧データ相当)
    final legacyDrawing = DrawingPdf(
      id: 'legacy-1',
      fileName: 'legacy.pdf',
      bytes: Uint8List.fromList([9, 9, 9]),
      addedAt: DateTime(2025, 1, 1),
    );
    await box.put(legacyDrawing.id, legacyDrawing);
    await box.close();

    final reopened = await Hive.openBox<DrawingPdf>('test_drawings_meter_legacy');
    final restored = reopened.get('legacy-1');

    expect(restored, isNotNull);
    expect(restored!.hasMeterInfoPosition, false);
    expect(restored.meterInfoPage, isNull);

    await reopened.deleteFromDisk();
  });
}
