// PlaceNotes(是正指示事項の候補)の新旧データ互換性・新APIの動作確認テスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:site_inspector/models/place_notes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return (await Directory.systemTemp.createTemp('place_notes_test_')).path;
      }
      return null;
    });
  });

  test('旧形式(文字列リストのみ)のデータを読み込むと、全文章がentriesに移行される(削除されない)', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(PlaceNotesAdapter());
    }
    final box = await Hive.openBox<PlaceNotes>('test_place_notes_legacy');

    // 旧形式を模擬: notesのみ設定し、entriesは空のまま保存する
    final legacy = PlaceNotes(place: 'LDK', notes: const ['収納を開ける', '点検口を開ける']);
    await box.put('LDK', legacy);
    await box.close();

    final reopened = await Hive.openBox<PlaceNotes>('test_place_notes_legacy');
    final restored = reopened.get('LDK');

    expect(restored, isNotNull);
    expect(restored!.entries.length, 2);
    expect(restored.entries.map((e) => e.text).toList(), ['収納を開ける', '点検口を開ける']);
    // 旧データはすべて「非定型文・非表示でない」として引き継がれる
    expect(restored.entries.every((e) => !e.isStarred), isTrue);
    expect(restored.entries.every((e) => !e.isHidden), isTrue);

    await reopened.deleteFromDisk();
  });

  test('新形式(entries)のデータを保存・復元すると、isStarred/isHidden/lastUsedAtが維持される', () async {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(PlaceNotesAdapter());
    }
    final box = await Hive.openBox<PlaceNotes>('test_place_notes_new');

    final now = DateTime(2025, 6, 1, 10, 30);
    final entries = [
      PlaceNoteEntry(text: '定型文A', isStarred: true),
      PlaceNoteEntry(text: '履歴文B', lastUsedAt: now),
      PlaceNoteEntry(text: '非表示文C', isHidden: true),
    ];
    await box.put('外', PlaceNotes(place: '外', entries: entries));
    await box.close();

    final reopened = await Hive.openBox<PlaceNotes>('test_place_notes_new');
    final restored = reopened.get('外');

    expect(restored, isNotNull);
    expect(restored!.entries.length, 3);

    final a = restored.entries.firstWhere((e) => e.text == '定型文A');
    expect(a.isStarred, isTrue);
    expect(a.isHidden, isFalse);

    final b = restored.entries.firstWhere((e) => e.text == '履歴文B');
    expect(b.lastUsedAt, now);

    final c = restored.entries.firstWhere((e) => e.text == '非表示文C');
    expect(c.isHidden, isTrue);

    await reopened.deleteFromDisk();
  });

  test('PlaceNotes.migrateEntries: 既にentriesがある場合はlegacyNotesより優先される', () {
    final existing = [PlaceNoteEntry(text: '新形式データ', isStarred: true)];
    final result = PlaceNotes.migrateEntries(
      legacyNotes: const ['旧データ1', '旧データ2'],
      existingEntries: existing,
    );
    expect(result, existing);
    expect(result.length, 1);
  });

  test('PlaceNotes.migrateEntries: entriesが空でlegacyNotesがある場合は変換される', () {
    final result = PlaceNotes.migrateEntries(
      legacyNotes: const ['旧データ1', '旧データ2'],
      existingEntries: const [],
    );
    expect(result.length, 2);
    expect(result[0].text, '旧データ1');
    expect(result[0].isStarred, isFalse);
  });
}
