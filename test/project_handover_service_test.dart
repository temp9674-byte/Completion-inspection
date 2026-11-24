import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/cover_info.dart';
import 'package:site_inspector/models/inspection_item.dart';
import 'package:site_inspector/models/inspection_project.dart';
import 'package:site_inspector/services/project_handover_service.dart';
import 'package:site_inspector/services/project_share_service.dart';

InspectionProject _buildProject({int filledCount = 3}) {
  final items = List.generate(kDefaultItemCount, (i) {
    final no = i + 1;
    if (no <= filledCount) {
      return InspectionItem(no: no, place: '外', note: '外壁点検口を開ける $no');
    }
    return InspectionItem(no: no);
  });
  return InspectionProject(
    id: 'test-id',
    title: 'テスト工事',
    cover: CoverInfo(
      constructionName: 'テスト工事 第1号棟',
      constructionNo: '12345',
      officeName: '京都',
    ),
    items: items,
    pdfIds: const [],
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
  );
}

void main() {
  group('ProjectHandoverService encode/decode', () {
    test('エンコードしたデータを復号すると元のJSON相当の内容に戻る', () {
      final project = _buildProject();
      final encoded = ProjectHandoverService.encodeProjectData(project);
      final decodedJson = ProjectHandoverService.decodeToJsonString(encoded);

      expect(decodedJson, isNotNull);
      final restored = ProjectShareService.parseShareJson(
        decodedJson!,
        'new-id',
      );
      expect(restored.cover.constructionName, 'テスト工事 第1号棟');
      expect(restored.items.length, kDefaultItemCount);
      expect(restored.items[0].place, '外');
      expect(restored.items[0].note, '外壁点検口を開ける 1');
      expect(restored.isImported, true);
    });

    test('不正な文字列を復号しようとするとnullが返る', () {
      final decoded = ProjectHandoverService.decodeToJsonString(
        'これは不正なbase64データです!!!',
      );
      expect(decoded, isNull);
    });

    test('buildHandoverUrlはクエリパラメータにエンコード済みデータを含む', () {
      final project = _buildProject();
      final url = ProjectHandoverService.buildHandoverUrl(
        project,
        baseUrlOverride: 'https://example.pages.dev',
      );
      final uri = Uri.parse(url);
      expect(uri.host, 'example.pages.dev');
      final extracted = ProjectHandoverService.extractEncodedData(uri);
      expect(extracted, isNotNull);

      final decodedJson = ProjectHandoverService.decodeToJsonString(
        extracted!,
      );
      expect(decodedJson, isNotNull);
    });

    test('extractEncodedDataはパラメータがない場合nullを返す', () {
      final uri = Uri.parse('https://example.pages.dev/');
      expect(ProjectHandoverService.extractEncodedData(uri), isNull);
    });

    test('countFilledItemsは箇所が入力された行数を正しく数える', () {
      final project = _buildProject(filledCount: 7);
      expect(ProjectHandoverService.countFilledItems(project), 7);
    });

    test('小さいデータはQRコードに収まると判定される', () {
      final project = _buildProject(filledCount: 1);
      final encoded = ProjectHandoverService.encodeProjectData(project);
      expect(ProjectHandoverService.isTooLargeForQr(encoded), isFalse);
    });

    test('大量のデータはQRコードに収まらないと判定される', () {
      // 全50行を長文で埋めて、圧縮後もQRの安全上限を超えるようにする
      final items = List.generate(
        kDefaultItemCount,
        (i) => InspectionItem(
          no: i + 1,
          place: '外',
          note: 'これはとても長い是正指示事項のテキストです。' * 20 + '($i)',
        ),
      );
      final project = InspectionProject(
        id: 'big-id',
        title: '大量データテスト',
        cover: CoverInfo(constructionName: '大量データ工事'),
        items: items,
        pdfIds: const [],
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      );
      final encoded = ProjectHandoverService.encodeProjectData(project);
      expect(ProjectHandoverService.isTooLargeForQr(encoded), isTrue);
    });
  });
}
