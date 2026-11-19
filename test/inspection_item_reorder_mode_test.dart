// 「並び替えモード」のドラッグ&ドロップ(ReorderableListView.onReorder方式)
// に対応する InspectionProject.reorderItem の動作確認テスト
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/inspection_project.dart';

void main() {
  group('InspectionProject.reorderItem', () {
    test('上の位置から下の位置へ移動すると、内容が丸ごとその位置に移る', () {
      final project = InspectionProject.createEmpty('test_reorder1');
      project.items[0].place = '外';
      project.items[0].note = '1件目';
      project.items[1].place = 'LDK';
      project.items[1].note = '2件目';
      project.items[2].place = 'UB';
      project.items[2].note = '3件目';

      // ReorderableListView.onReorder の仕様通り: index0(1件目)をindex3の位置へ
      project.reorderItem(0, 3);

      // 1件目の内容は新しい位置(No.3)に来ている
      expect(project.items[2].place, '外');
      expect(project.items[2].note, '1件目');
      // 2件目・3件目は1つずつ前に詰まる
      expect(project.items[0].place, 'LDK');
      expect(project.items[0].note, '2件目');
      expect(project.items[1].place, 'UB');
      expect(project.items[1].note, '3件目');
    });

    test('下の位置から上の位置へ移動すると、内容が丸ごとその位置に移る', () {
      final project = InspectionProject.createEmpty('test_reorder2');
      project.items[0].place = '外';
      project.items[0].note = '1件目';
      project.items[4].place = '洗面';
      project.items[4].note = '5件目';

      project.reorderItem(4, 0); // 5件目をいちばん上へ

      expect(project.items[0].place, '洗面');
      expect(project.items[0].note, '5件目');
      expect(project.items[1].place, '外');
      expect(project.items[1].note, '1件目');
    });

    test('移動後もNo.は1からの連番に振り直される', () {
      final project = InspectionProject.createEmpty('test_reorder3');
      project.reorderItem(10, 2);
      for (var i = 0; i < project.items.length; i++) {
        expect(project.items[i].no, i + 1);
      }
    });

    test('移動対象以外の行の内容は影響を受けない', () {
      final project = InspectionProject.createEmpty('test_reorder4');
      project.items[20].place = '小屋裏';
      project.items[20].note = '21件目';

      project.reorderItem(0, 5);

      final item21 = project.items.firstWhere((e) => e.note == '21件目');
      expect(item21.place, '小屋裏');
    });

    test('同じ位置を指定した場合は何も変化しない', () {
      final project = InspectionProject.createEmpty('test_reorder5');
      project.items[3].place = '外';
      project.items[3].note = 'テスト';
      project.reorderItem(3, 3);
      expect(project.items[3].place, '外');
      expect(project.items[3].note, 'テスト');
    });

    test('範囲外のインデックスを指定した場合は何も変化しない(クラッシュしない)', () {
      final project = InspectionProject.createEmpty('test_reorder6');
      project.items[0].place = '外';
      project.items[0].note = 'テスト';
      project.reorderItem(-1, 5);
      project.reorderItem(0, 9999);
      expect(project.items[0].place, '外');
      expect(project.items[0].note, 'テスト');
    });

    test('総数がkDefaultItemCountを超えていても正しく移動できる', () {
      final project = InspectionProject.createEmpty('test_reorder7');
      project.addItem(); // No.51
      project.items.last.place = '外';
      project.items.last.note = '51件目';

      project.reorderItem(kDefaultItemCount, 0); // 51件目を先頭へ

      expect(project.items[0].place, '外');
      expect(project.items[0].note, '51件目');
      expect(project.items.length, kDefaultItemCount + 1);
    });
  });
}
