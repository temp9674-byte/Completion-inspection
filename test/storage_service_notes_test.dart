// StorageServiceの是正指示事項候補管理(新API)の動作確認テスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp('storage_notes_test_');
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

  group('StorageService 是正指示事項候補(新API)', () {
    test('recordNoteUsedは最近使った文章に追加されるが、定型文には追加されない', () async {
      await StorageService.recordNoteUsed('外', '新しい入力文章テスト');

      final recent = StorageService.getRecentEntriesForPlace('外');
      expect(recent.any((e) => e.text == '新しい入力文章テスト'), isTrue);

      final starred = StorageService.getStarredEntriesForPlace('外');
      expect(starred.any((e) => e.text == '新しい入力文章テスト'), isFalse);
    });

    test('recordNoteUsedで空文字を渡しても何も追加されない', () async {
      await StorageService.recordNoteUsed('外', '   ');
      final recent = StorageService.getRecentEntriesForPlace('外');
      expect(recent, isEmpty);
    });

    test('starNoteで定型文に登録でき、同じ文章を2回登録しても重複しない', () async {
      await StorageService.starNote('外', 'テスト定型文');
      await StorageService.starNote('外', 'テスト定型文');

      final starred = StorageService.getStarredEntriesForPlace('外');
      final matches = starred.where((e) => e.text == 'テスト定型文').toList();
      expect(matches.length, 1);
    });

    test('unstarNoteで定型文登録を解除しても、文章自体は履歴に残る', () async {
      await StorageService.recordNoteUsed('外', '解除テスト文章');
      await StorageService.starNote('外', '解除テスト文章');
      await StorageService.unstarNote('外', '解除テスト文章');

      final starred = StorageService.getStarredEntriesForPlace('外');
      expect(starred.any((e) => e.text == '解除テスト文章'), isFalse);

      final recent = StorageService.getRecentEntriesForPlace('外');
      expect(recent.any((e) => e.text == '解除テスト文章'), isTrue);
    });

    test('hideNotesで非表示にした文章はgetRecentEntriesForPlaceに出てこない', () async {
      await StorageService.recordNoteUsed('外', '非表示対象文章');
      await StorageService.hideNotes('外', ['非表示対象文章']);

      final recent = StorageService.getRecentEntriesForPlace('外');
      expect(recent.any((e) => e.text == '非表示対象文章'), isFalse);

      // 非表示にしても全エントリ一覧からは消えない(完全削除ではない)
      final all = StorageService.getNoteEntriesForPlace('外');
      expect(all.any((e) => e.text == '非表示対象文章'), isTrue);
    });

    test('非表示にした文章を再度使うと履歴に復帰する', () async {
      await StorageService.recordNoteUsed('外', '復帰テスト文章');
      await StorageService.hideNotes('外', ['復帰テスト文章']);
      await StorageService.recordNoteUsed('外', '復帰テスト文章');

      final recent = StorageService.getRecentEntriesForPlace('外');
      expect(recent.any((e) => e.text == '復帰テスト文章'), isTrue);
    });

    test('editStarredNoteTextで定型文のテキストを書き換えられる', () async {
      await StorageService.starNote('LDK', '元のテキスト');
      await StorageService.editStarredNoteText('LDK', '元のテキスト', '新しいテキスト');

      final starred = StorageService.getStarredEntriesForPlace('LDK');
      expect(starred.any((e) => e.text == '新しいテキスト'), isTrue);
      expect(starred.any((e) => e.text == '元のテキスト'), isFalse);
    });

    test('初回起動時のデフォルト候補はisStarred=trueとして用意される', () {
      final starred = StorageService.getStarredEntriesForPlace('LDK');
      expect(starred, isNotEmpty);
      expect(starred.any((e) => e.text == '収納を開ける'), isTrue);
    });

    test('getRecentEntriesForPlaceは使用日時の新しい順に並ぶ', () async {
      await StorageService.recordNoteUsed('外', '古い文章');
      await Future.delayed(const Duration(milliseconds: 5));
      await StorageService.recordNoteUsed('外', '新しい文章');

      final recent = StorageService.getRecentEntriesForPlace('外');
      final indexOfNew = recent.indexWhere((e) => e.text == '新しい文章');
      final indexOfOld = recent.indexWhere((e) => e.text == '古い文章');
      expect(indexOfNew, lessThan(indexOfOld));
    });

    test('旧API(getNotesForPlace/saveNotesForPlace)は引き続き動作する(後方互換)', () async {
      await StorageService.saveNotesForPlace('洋1', ['旧API経由の候補']);
      final notes = StorageService.getNotesForPlace('洋1');
      expect(notes, contains('旧API経由の候補'));
    });

    test('starNoteは新規登録でtrue、既に登録済みの重複登録ではfalseを返す', () async {
      final first = await StorageService.starNote('外', '重複チェック文章');
      final second = await StorageService.starNote('外', '重複チェック文章');
      expect(first, isTrue);
      expect(second, isFalse);

      final starred = StorageService.getStarredEntriesForPlace('外');
      final matches = starred.where((e) => e.text == '重複チェック文章').toList();
      expect(matches.length, 1);
    });

    test('reorderStarredNoteで定型文の並び順を上下に入れ替えられる', () async {
      await StorageService.starNote('外', '並び替えA');
      await StorageService.starNote('外', '並び替えB');
      final before = StorageService.getStarredEntriesForPlace('外');
      final idxA = before.indexWhere((e) => e.text == '並び替えA');
      final idxB = before.indexWhere((e) => e.text == '並び替えB');
      expect(idxA, lessThan(idxB));

      await StorageService.reorderStarredNote('外', '並び替えB', moveUp: true);
      final after = StorageService.getStarredEntriesForPlace('外');
      final newIdxA = after.indexWhere((e) => e.text == '並び替えA');
      final newIdxB = after.indexWhere((e) => e.text == '並び替えB');
      expect(newIdxB, lessThan(newIdxA));
    });

    test('履歴は各所ごとに新しい順で最大10件まで(超過分は定型文でなければ削除される)', () async {
      for (var i = 1; i <= 12; i++) {
        await StorageService.recordNoteUsed('UB', '履歴文章$i');
        await Future.delayed(const Duration(milliseconds: 2));
      }
      final recent = StorageService.getRecentEntriesForPlace('UB');
      expect(recent.length, StorageService.maxHistoryEntriesPerPlace);
      // 新しいものが残り、一番古い2件(履歴文章1, 2)は消えている
      expect(recent.any((e) => e.text == '履歴文章12'), isTrue);
      expect(recent.any((e) => e.text == '履歴文章1'), isFalse);
      expect(recent.any((e) => e.text == '履歴文章2'), isFalse);
    });

    test('履歴が10件を超えても、定型文登録済みの文章は定型文として残る(履歴からのみ外れる)', () async {
      await StorageService.starNote('洋1', '定型文として残るはず');
      await StorageService.recordNoteUsed('洋1', '定型文として残るはず');
      for (var i = 1; i <= 10; i++) {
        await StorageService.recordNoteUsed('洋1', '新しい履歴$i');
        await Future.delayed(const Duration(milliseconds: 2));
      }
      final starred = StorageService.getStarredEntriesForPlace('洋1');
      expect(starred.any((e) => e.text == '定型文として残るはず'), isTrue);
    });

    test('点検記録(PlaceNotesとは無関係のprojectsBox)は候補操作の影響を受けない', () async {
      final project = StorageService.projectsBox.values.first;
      final originalNoteCount = project.items.length;

      await StorageService.starNote('外', 'なにか定型文');
      await StorageService.hideNotes('外', ['なにか定型文']);

      final reloadedProject = StorageService.projectsBox.values.first;
      expect(reloadedProject.items.length, originalNoteCount);
    });
  });
}
