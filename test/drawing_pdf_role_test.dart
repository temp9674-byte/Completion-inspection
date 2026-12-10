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

  test('autoAssignOrderは平面図1階→2階→3階→配置図→立面図1→2→3→4→基礎伏図→その他の順', () {
    expect(DrawingRole.autoAssignOrder, [
      DrawingRole.floor1,
      DrawingRole.floor2,
      DrawingRole.floor3,
      DrawingRole.sitePlan,
      DrawingRole.elevation,
      DrawingRole.elevation2,
      DrawingRole.elevation3,
      DrawingRole.elevation4,
      DrawingRole.foundation,
      DrawingRole.other,
    ]);
    // 旧「立面図」の値は互換のため 'elevation' のまま、表示名は立面図1
    expect(DrawingRole.elevation, 'elevation');
    expect(DrawingRole.labelOf(DrawingRole.elevation), '立面図1');
    expect(DrawingRole.labelOf(DrawingRole.elevation4), '立面図4');
  });

  test('切り抜き範囲(cropフィールド)を保存・復元できる', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    final box = await Hive.openBox<DrawingPdf>('test_drawings_crop');

    final drawing = DrawingPdf(
      id: 'd-crop-1',
      fileName: 'plan_平面図1階.pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime(2025, 6, 1),
      role: DrawingRole.floor1,
      cropPage: 2,
      cropLeft: 0.0,
      cropTop: 0.1,
      cropRight: 0.5,
      cropBottom: 0.9,
    );
    expect(drawing.hasCrop, true);

    await box.put(drawing.id, drawing);
    await box.close();

    final reopened = await Hive.openBox<DrawingPdf>('test_drawings_crop');
    final restored = reopened.get('d-crop-1');

    expect(restored, isNotNull);
    expect(restored!.hasCrop, true);
    expect(restored.cropPage, 2);
    expect(restored.cropLeft, 0.0);
    expect(restored.cropTop, 0.1);
    expect(restored.cropRight, 0.5);
    expect(restored.cropBottom, 0.9);

    await reopened.deleteFromDisk();
  });

  test('切り抜き未設定・不正な範囲はhasCropがfalseになる', () {
    final noCrop = DrawingPdf(
      id: 'd-nocrop',
      fileName: 'a.pdf',
      bytes: Uint8List.fromList([1]),
      addedAt: DateTime(2025, 1, 1),
    );
    expect(noCrop.hasCrop, false);

    final invalid = DrawingPdf(
      id: 'd-invalid-crop',
      fileName: 'b.pdf',
      bytes: Uint8List.fromList([1]),
      addedAt: DateTime(2025, 1, 1),
      cropPage: 1,
      cropLeft: 0.6,
      cropTop: 0.0,
      cropRight: 0.5, // left > right で面積が無い
      cropBottom: 1.0,
    );
    expect(invalid.hasCrop, false);
  });
}
