// DrawingPdfの役割タグ(role)フィールドのHive永続化・後方互換性を確認するテスト
// (優先1: Excel出力での図面自動差し替え機能で使う役割タグ)
import 'dart:io';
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
        return (await Directory.systemTemp.createTemp(
          'drawing_pdf_role_test_',
        )).path;
      }
      return null;
    });
  });

  test('DrawingPdfのroleフィールドを保存・復元できる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    final box = await Hive.openBox<DrawingPdf>('test_drawings_role');

    final drawing = DrawingPdf(
      id: 'd-role-1',
      fileName: 'floor1.png',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime(2025, 6, 1),
      role: DrawingRole.floor1,
    );

    await box.put(drawing.id, drawing);
    await box.close();

    final reopened = await Hive.openBox<DrawingPdf>('test_drawings_role');
    final restored = reopened.get('d-role-1');

    expect(restored, isNotNull);
    expect(restored!.role, DrawingRole.floor1);
    expect(DrawingRole.labelOf(restored.role), '平面図1階');

    await reopened.deleteFromDisk();
  });

  test('旧データ(roleフィールドが存在しない)はroleがnullになる(後方互換)', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    final box = await Hive.openBox<DrawingPdf>('test_drawings_role_legacy');

    // role を指定しない(=旧データ相当)
    final legacyDrawing = DrawingPdf(
      id: 'legacy-role-1',
      fileName: 'legacy.pdf',
      bytes: Uint8List.fromList([9, 9, 9]),
      addedAt: DateTime(2025, 1, 1),
    );
    await box.put(legacyDrawing.id, legacyDrawing);
    await box.close();

    final reopened = await Hive.openBox<DrawingPdf>(
      'test_drawings_role_legacy',
    );
    final restored = reopened.get('legacy-role-1');

    expect(restored, isNotNull);
    expect(restored!.role, isNull);
    expect(DrawingRole.labelOf(restored.role), '未割り当て');

    await reopened.deleteFromDisk();
  });

  test('autoAssignOrderは平面図1階→2階→3階→配置図→立面図→基礎伏図→その他の順', () {
    expect(DrawingRole.autoAssignOrder, [
      DrawingRole.floor1,
      DrawingRole.floor2,
      DrawingRole.floor3,
      DrawingRole.sitePlan,
      DrawingRole.elevation,
      DrawingRole.foundation,
      DrawingRole.other,
    ]);
  });
}
