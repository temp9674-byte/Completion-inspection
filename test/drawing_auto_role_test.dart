// ProjectProvider.autoRoleForNextDrawing()が取り込み順に基づいて
// 役割タグを自動提案することを確認するテスト(優先1の一部)
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/drawing_pdf.dart';
import 'package:site_inspector/providers/project_provider.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp(
      'drawing_auto_role_test_',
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

  test('図面が0枚の時は1枚目=平面図1階が提案される', () async {
    final provider = ProjectProvider();
    expect(provider.autoRoleForNextDrawing(), DrawingRole.floor1);
  });

  test('取り込み済みの枚数に応じて平面図2階→3階→配置図→立面図1→2→3→4→基礎伏図→その他の順に提案される', () async {
    final provider = ProjectProvider();
    final roles = <String>[];
    for (var i = 0; i < 11; i++) {
      final role = provider.autoRoleForNextDrawing();
      roles.add(role);
      final drawing = DrawingPdf(
        id: 'd-$i',
        fileName: 'f$i.png',
        bytes: Uint8List.fromList([i]),
        addedAt: DateTime.now(),
        mimeType: 'image/png',
        role: role,
      );
      await StorageService.drawingsBox.put(drawing.id, drawing);
      provider.current.pdfIds.add(drawing.id);
      await provider.current.save();
    }

    expect(roles, [
      DrawingRole.floor1,
      DrawingRole.floor2,
      DrawingRole.floor3,
      DrawingRole.sitePlan,
      DrawingRole.elevation,
      DrawingRole.elevation2,
      DrawingRole.elevation3,
      DrawingRole.elevation4,
      DrawingRole.foundation,
      DrawingRole.other, // 10枚目以降は「その他」に収束する
      DrawingRole.other,
    ]);
  });

  test('setDrawingRoleで役割タグを手動変更できる', () async {
    final provider = ProjectProvider();
    final drawing = DrawingPdf(
      id: 'd-manual',
      fileName: 'manual.png',
      bytes: Uint8List.fromList([1]),
      addedAt: DateTime.now(),
      mimeType: 'image/png',
      role: DrawingRole.floor1,
    );
    await StorageService.drawingsBox.put(drawing.id, drawing);
    provider.current.pdfIds.add(drawing.id);
    await provider.current.save();

    await provider.setDrawingRole(drawing.id, DrawingRole.sitePlan);

    final updated = StorageService.drawingsBox.get(drawing.id);
    expect(updated!.role, DrawingRole.sitePlan);
  });

  test('切り抜き追加時、役割が重なる既存図面は自動で未割り当てになる', () async {
    final provider = ProjectProvider();
    final source = DrawingPdf(
      id: 'src',
      fileName: '平面図.pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
      addedAt: DateTime.now(),
      mimeType: 'application/pdf',
      role: DrawingRole.floor1,
    );
    await StorageService.drawingsBox.put(source.id, source);
    provider.current.pdfIds.add(source.id);
    await provider.current.save();

    final result = await provider.addCroppedDrawings(source, [
      const DrawingCropSpec(
        page: 1,
        left: 0,
        top: 0,
        right: 0.5,
        bottom: 1,
        role: DrawingRole.floor1,
      ),
    ]);

    expect(result.created.length, 1);
    expect(result.created.first.role, DrawingRole.floor1);
    expect(result.unassignedNames, ['平面図.pdf']);
    expect(StorageService.drawingsBox.get('src')!.role, isNull);
  });
}
