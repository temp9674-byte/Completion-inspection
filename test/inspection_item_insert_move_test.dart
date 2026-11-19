// 点検項目の「行の挿入」「行の移動(入れ替え)」の動作確認テスト
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/inspection_project.dart';

void main() {
  group('InspectionProject.insertItemAfter', () {
    test('入力済みがkDefaultItemCount未満のときは挿入しても総数が変わらない(末尾の空行が1つ減る)', () {
      final project = InspectionProject.createEmpty('test_insert1');
      expect(project.items.length, kDefaultItemCount);

      project.items[0].place = '外';
      project.items[0].note = '1件目';
      project.items[1].place = 'LDK';
      project.items[1].note = '2件目';

      project.insertItemAfter(1); // No.1の下に空行を挿入

      // 総数は変わらない
      expect(project.items.length, kDefaultItemCount);
      // No.は1〜kDefaultItemCountの連番に振り直されている
      for (var i = 0; i < project.items.length; i++) {
        expect(project.items[i].no, i + 1);
      }
      // No.1の内容はそのまま
      expect(project.items[0].place, '外');
      expect(project.items[0].note, '1件目');
      // No.2は挿入された空行
      expect(project.items[1].place, '');
      expect(project.items[1].note, '');
      // 元のNo.2だった内容はNo.3にずれている
      expect(project.items[2].place, 'LDK');
      expect(project.items[2].note, '2件目');
    });

    test('入力済みがkDefaultItemCount以上のときは挿入した分だけ総数が増える', () {
      final project = InspectionProject.createEmpty('test_insert2');
      // 50行すべてに入力して埋める
      for (var i = 0; i < project.items.length; i++) {
        project.items[i].place = '外';
        project.items[i].note = '内容$i';
      }
      expect(project.items.length, kDefaultItemCount);

      project.insertItemAfter(1);

      // 空行で吸収できないため、総数が1件増える
      expect(project.items.length, kDefaultItemCount + 1);
      expect(project.items[1].place, '');
      expect(project.items[1].note, '');
    });

    test('挿入した行の内容は空で、他の行の内容・位置関係は保たれる', () {
      final project = InspectionProject.createEmpty('test_insert3');
      project.items[4].place = 'UB';
      project.items[4].note = '5件目の内容';
      project.items[5].place = '洗面';
      project.items[5].note = '6件目の内容';

      project.insertItemAfter(5); // No.5の下に挿入

      final item5 = project.items.firstWhere((e) => e.note == '5件目の内容');
      expect(item5.place, 'UB');
      final item6 = project.items.firstWhere((e) => e.note == '6件目の内容');
      expect(item6.place, '洗面');
      // 6件目の内容を持つ行は、5件目の内容を持つ行より後ろにある
      expect(
        project.items.indexOf(item6),
        greaterThan(project.items.indexOf(item5)),
      );
    });

    test('存在しないNo.を指定した場合は何も変化しない', () {
      final project = InspectionProject.createEmpty('test_insert4');
      final before = project.items.length;
      project.insertItemAfter(9999);
      expect(project.items.length, before);
    });
  });

  group('InspectionProject.swapItems', () {
    test('2つの行の内容(箇所・是正指示事項)が丸ごと入れ替わる', () {
      final project = InspectionProject.createEmpty('test_swap1');
      project.items[0].place = '外';
      project.items[0].note = '1件目';
      project.items[1].place = 'LDK';
      project.items[1].note = '2件目';

      project.swapItems(1, 2);

      expect(project.items[0].place, 'LDK');
      expect(project.items[0].note, '2件目');
      expect(project.items[1].place, '外');
      expect(project.items[1].note, '1件目');
    });

    test('入れ替え後もNo.は連番のまま(位置に応じて振り直される)', () {
      final project = InspectionProject.createEmpty('test_swap2');
      project.swapItems(3, 4);
      for (var i = 0; i < project.items.length; i++) {
        expect(project.items[i].no, i + 1);
      }
    });

    test('入れ替え対象以外の行の内容は影響を受けない', () {
      final project = InspectionProject.createEmpty('test_swap3');
      project.items[9].place = '小屋裏';
      project.items[9].note = '10件目';

      project.swapItems(1, 2);

      final item10 = project.items.firstWhere((e) => e.note == '10件目');
      expect(item10.place, '小屋裏');
      expect(item10.no, 10);
    });

    test('存在しないNo.を指定した場合は何も変化しない', () {
      final project = InspectionProject.createEmpty('test_swap4');
      project.items[0].place = '外';
      project.items[0].note = 'テスト';
      project.swapItems(1, 9999);
      expect(project.items[0].place, '外');
      expect(project.items[0].note, 'テスト');
    });

    test('総数がkDefaultItemCountを超えていても正しく入れ替えられる(追加行も対象)', () {
      final project = InspectionProject.createEmpty('test_swap5');
      project.addItem(); // No.51
      project.items.last.place = '外';
      project.items.last.note = '51件目';
      project.items[0].place = 'LDK';
      project.items[0].note = '1件目';

      project.swapItems(1, kDefaultItemCount + 1);

      expect(project.items[0].place, '外');
      expect(project.items[0].note, '51件目');
      expect(project.items.last.place, 'LDK');
      expect(project.items.last.note, '1件目');
      expect(project.items.length, kDefaultItemCount + 1);
    });
  });
}
