// 点検項目の削除(行削除後も50行表示になる補充ロジック)の動作確認テスト
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/inspection_project.dart';

void main() {
  group('InspectionProject.removeItem', () {
    test('項目を削除しても一覧は常にkDefaultItemCount行以上になるよう空行が補充される', () {
      final project = InspectionProject.createEmpty('test_id');
      expect(project.items.length, kDefaultItemCount);

      project.items[4].place = '外';
      project.items[4].note = 'テスト内容';

      project.removeItem(5); // No.5(今置いた内容)を削除

      // 行数は変わらずkDefaultItemCount件のまま
      expect(project.items.length, kDefaultItemCount);
      // No.は1〜kDefaultItemCountの連番に振り直されている
      for (var i = 0; i < project.items.length; i++) {
        expect(project.items[i].no, i + 1);
      }
      // 削除した内容はどこにも残っていない
      expect(project.items.any((e) => e.note == 'テスト内容'), isFalse);
      // 末尾は空行として補充されている
      expect(project.items.last.place, '');
      expect(project.items.last.note, '');
    });

    test('追加した項目(51件目以降)を削除した場合もkDefaultItemCount行を下回らない', () {
      final project = InspectionProject.createEmpty('test_id2');
      project.addItem(); // 51件目を追加
      expect(project.items.length, kDefaultItemCount + 1);

      project.removeItem(kDefaultItemCount + 1); // 追加した51件目を削除

      expect(project.items.length, kDefaultItemCount);
    });

    test('他の項目の入力内容は削除の影響を受けない', () {
      final project = InspectionProject.createEmpty('test_id3');
      project.items[0].place = '外';
      project.items[0].note = '1件目';
      project.items[9].place = 'LDK';
      project.items[9].note = '10件目';

      project.removeItem(5);

      final item1 = project.items.firstWhere((e) => e.note == '1件目');
      expect(item1.place, '外');
      final item10 = project.items.firstWhere((e) => e.note == '10件目');
      expect(item10.place, 'LDK');
    });
  });
}
