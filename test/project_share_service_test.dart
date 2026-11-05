import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/cover_info.dart';
import 'package:site_inspector/models/inspection_item.dart';
import 'package:site_inspector/models/inspection_project.dart';
import 'package:site_inspector/services/project_share_service.dart';

void main() {
  group('ProjectShareService', () {
    test('build→parseで表紙情報・点検項目の中身が引き継がれる', () {
      final project = InspectionProject(
        id: 'original-id',
        title: 'テスト現場',
        cover: CoverInfo(
          department: '品質管理部',
          officeName: '東京営業所',
          electricMeterNo: 'E-123',
          waterMeterNo: 'W-456',
          constructionNo: 'C-001',
          constructionName: 'テスト現場邸',
          inspectionDate: '2025-01-01',
          inspectionTime: '10:00',
          constructionManager: '山田太郎',
          inspector: '鈴木一郎',
          qualityDept: '品質管理部',
        ),
        items: [
          InspectionItem(no: 1, place: 'LDK', note: '収納を開ける'),
          InspectionItem(no: 2, place: '', note: ''),
        ],
        pdfIds: ['pdf-1', 'pdf-2'], // 共有には含まれないはず
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 2),
      );

      final jsonStr = ProjectShareService.buildShareJson(project);
      final imported = ProjectShareService.parseShareJson(jsonStr, 'new-id');

      // IDは新しく割り当てられ、元のIDとは別物になる
      expect(imported.id, 'new-id');
      expect(imported.id, isNot(equals(project.id)));

      // 受信した案件としてマークされる
      expect(imported.isImported, isTrue);

      // 表紙情報が引き継がれている
      expect(imported.cover.officeName, '東京営業所');
      expect(imported.cover.electricMeterNo, 'E-123');
      expect(imported.cover.waterMeterNo, 'W-456');
      expect(imported.cover.constructionName, 'テスト現場邸');

      // 点検項目(各所・是正指示事項)が引き継がれている
      expect(imported.items.length, 2);
      expect(imported.items[0].no, 1);
      expect(imported.items[0].place, 'LDK');
      expect(imported.items[0].note, '収納を開ける');
      expect(imported.items[1].place, '');

      // 図面・写真は共有に含まれない(要件通り)
      expect(imported.pdfIds, isEmpty);
    });

    test('このアプリの共有ファイルでないJSONはFormatExceptionになる', () {
      const invalidJson = '{"format": "something_else", "items": []}';
      expect(
        () => ProjectShareService.parseShareJson(invalidJson, 'new-id'),
        throwsFormatException,
      );
    });

    test('JSONとして不正な文字列はFormatExceptionになる', () {
      const invalidJson = 'not a json at all';
      expect(
        () => ProjectShareService.parseShareJson(invalidJson, 'new-id'),
        throwsFormatException,
      );
    });

    test('項目が空の場合はFormatExceptionになる', () {
      const jsonWithNoItems =
          '{"format": "site_inspector_project", "formatVersion": 1, '
          '"title": "x", "cover": {}, "items": []}';
      expect(
        () => ProjectShareService.parseShareJson(jsonWithNoItems, 'new-id'),
        throwsFormatException,
      );
    });

    test('タイトルが空の場合はデフォルトタイトルになる', () {
      final project = InspectionProject.createEmpty('id1');
      project.title = '';
      project.items[0].place = '外';
      final jsonStr = ProjectShareService.buildShareJson(project);
      final imported = ProjectShareService.parseShareJson(jsonStr, 'id2');
      expect(imported.title, '受信した点検リスト');
    });
  });
}
