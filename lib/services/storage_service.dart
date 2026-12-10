import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode, debugPrint;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import '../models/cover_info.dart';
import '../models/inspection_item.dart';
import '../models/drawing_pdf.dart';
import '../models/place_notes.dart';
import '../models/inspection_project.dart';
import '../models/pdf_marker.dart';

/// Hiveの初期化とBox管理を一元化するサービス
///
/// 【優先10: データ消失対策】
/// 端末の予期せぬ強制終了・ストレージ異常等でHiveのBoxファイルが破損すると、
/// 何も対策しない場合は次回起動時に例外が発生してアプリが一切起動できなく
/// なり(＝すべての案件データに二度とアクセスできなくなる)、結果として
/// 「データ消失」と同等の被害になってしまう。
///
/// これを防ぐため、各Boxを開く際に破損(HiveError)を検知した場合は、
/// 壊れたファイルを削除せず「.corrupted-日時」というファイル名にリネームして
/// 隔離した上で、同名の空のBoxを新規に作り直してアプリ自体は正常に起動
/// できるようにする。隔離したファイルは自動削除しないため、万が一の際は
/// 開発者がアプリのドキュメントディレクトリから手動でサルベージすることも
/// 可能(ユーザー操作では削除されない)。
class StorageService {
  static const String projectsBoxName = 'projects';
  static const String placeNotesBoxName = 'place_notes';
  static const String drawingsBoxName = 'drawings';
  static const String markersBoxName = 'pdf_markers';
  static const String settingsBoxName = 'app_settings';
  static const String placeOptionsKey = 'place_options';

  static late Box<InspectionProject> projectsBox;
  static late Box<PlaceNotes> placeNotesBox;
  static late Box<DrawingPdf> drawingsBox;
  static late Box<PdfMarker> markersBox;
  static late Box settingsBox;

  static Future<void> init() async {
    await Hive.initFlutter();

    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(CoverInfoAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(InspectionItemAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingPdfAdapter());
    }
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(PlaceNotesAdapter());
    }
    if (!Hive.isAdapterRegistered(4)) {
      Hive.registerAdapter(InspectionProjectAdapter());
    }
    if (!Hive.isAdapterRegistered(5)) {
      Hive.registerAdapter(PdfMarkerAdapter());
    }

    projectsBox = await _openBoxSafely<InspectionProject>(projectsBoxName);
    placeNotesBox = await _openBoxSafely<PlaceNotes>(placeNotesBoxName);
    drawingsBox = await _openBoxSafely<DrawingPdf>(drawingsBoxName);
    markersBox = await _openBoxSafely<PdfMarker>(markersBoxName);
    settingsBox = await _openBoxSafelyDynamic(settingsBoxName);

    // 初回起動時: 各所ごとのデフォルト是正指示事項候補を投入する。
    // アプリ標準の候補は「定型文」として最初から選べるようにしておく
    // (isStarred: true)。これにより、初めて使うユーザーでも
    // ［定型文から選ぶ］ボタンを押せばすぐに候補が見える状態になる。
    if (placeNotesBox.isEmpty) {
      for (final entry in kDefaultItemsByPlace.entries) {
        await placeNotesBox.put(
          entry.key,
          PlaceNotes(
            place: entry.key,
            entries: entry.value
                .map((text) => PlaceNoteEntry(text: text, isStarred: true))
                .toList(),
          ),
        );
      }
    }

    // 初回起動時: 「各所」選択肢リストのデフォルトを投入
    if (!settingsBox.containsKey(placeOptionsKey)) {
      await settingsBox.put(placeOptionsKey, List<String>.from(kPlaceOptions));
    }

    // 初回起動時: サンプル案件を1つ作成
    if (projectsBox.isEmpty) {
      final project = InspectionProject.createEmpty(
        DateTime.now().millisecondsSinceEpoch.toString(),
      );
      await projectsBox.put(project.id, project);
    }
  }

  /// 型付きBoxを安全に開く。破損(HiveError)していた場合は壊れたファイルを
  /// 隔離(リネーム)した上で、同名の空のBoxを作り直してアプリを起動
  /// できるようにする(詳細はクラスコメント参照)。
  static Future<Box<T>> _openBoxSafely<T>(String name) async {
    try {
      return await Hive.openBox<T>(name);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('StorageService: Box "$name" の読み込みに失敗しました: $e');
      }
      await _quarantineCorruptedBox(name);
      return await Hive.openBox<T>(name);
    }
  }

  /// 型なし(動的)Boxを安全に開く版(settingsBox用)。
  static Future<Box> _openBoxSafelyDynamic(String name) async {
    try {
      return await Hive.openBox(name);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('StorageService: Box "$name" の読み込みに失敗しました: $e');
      }
      await _quarantineCorruptedBox(name);
      return await Hive.openBox(name);
    }
  }

  /// 破損したBoxファイル(.hive/.hivec/.lock)を削除せず、
  /// 「(name).corrupted-(timestamp)」というファイル名にリネームして隔離する。
  /// Web版はブラウザのIndexedDBを使うためファイル操作が存在せず、この処理は
  /// 対象外(Web版ではそもそもこの安全化処理自体がほぼ発生しない想定)。
  static Future<void> _quarantineCorruptedBox(String name) async {
    if (kIsWeb) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      for (final ext in ['.hive', '.hivec', '.lock']) {
        final file = File('${dir.path}/$name$ext');
        if (await file.exists()) {
          await file.rename('${dir.path}/$name$ext.corrupted-$timestamp');
        }
      }
    } catch (e) {
      // 隔離処理自体が失敗しても、呼び出し元で新規Boxの作成を試みるため、
      // ここで例外を投げずにログだけ残す。
      if (kDebugMode) {
        debugPrint('StorageService: 破損Boxの隔離に失敗しました($name): $e');
      }
    }
  }

  // ---- 旧API(文字列リストのみ)。新規コードからは直接使わないが、
  // 後方互換のため残しておく。新形式(PlaceNoteEntry)の内容は変更しない。----

  /// 指定した各所の候補リストを取得(なければデフォルトから作成)
  static List<String> getNotesForPlace(String place) {
    final pn = placeNotesBox.get(place);
    if (pn != null) return pn.entries.map((e) => e.text).toList();
    return List<String>.from(kDefaultItemsByPlace[place] ?? const ['その他']);
  }

  static Future<void> saveNotesForPlace(String place, List<String> notes) async {
    // 新形式(entries)に反映しないと、新API経由での読み出し
    // (getNoteEntriesForPlace等)に即座に反映されないため、
    // 既存エントリのisStarred/isHidden/lastUsedAtはテキスト一致で
    // 可能な限り引き継ぎつつ、notesの内容でentriesを再構築する。
    final existingByText = {
      for (final e in getNoteEntriesForPlace(place)) e.text: e,
    };
    final entries = notes
        .map((text) => existingByText[text] ?? PlaceNoteEntry(text: text))
        .toList();
    await _saveEntries(place, entries);
  }

  // ---- 新API(PlaceNoteEntry単位の候補管理) ----

  /// 指定した各所の全エントリを取得する(旧形式データは自動的に移行される)。
  /// 戻り値を直接書き換えても保存はされない(保存には各操作メソッドを使う)。
  static List<PlaceNoteEntry> getNoteEntriesForPlace(String place) {
    final pn = placeNotesBox.get(place);
    if (pn == null) {
      // まだ一度もこの各所の候補が保存されていない場合は、
      // デフォルト候補を「定型文」として返す(保存はしない。
      // 実際に使われたタイミングで初めて保存される)。
      final defaults = kDefaultItemsByPlace[place] ?? const [];
      return defaults
          .map((text) => PlaceNoteEntry(text: text, isStarred: true))
          .toList();
    }
    return pn.entries;
  }

  /// 「定型文」(isStarred=true)のみを取得する。
  static List<PlaceNoteEntry> getStarredEntriesForPlace(String place) {
    return getNoteEntriesForPlace(place).where((e) => e.isStarred).toList();
  }

  /// 「最近使った文章」(確定済み・非表示でないもの)を、使用日時の新しい順に取得する。
  /// 定型文として登録済みかどうかは問わない(確定して使われた文章はすべて対象)。
  static List<PlaceNoteEntry> getRecentEntriesForPlace(String place) {
    final list = getNoteEntriesForPlace(place)
        .where((e) => !e.isHidden && e.lastUsedAt != null)
        .toList();
    list.sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
    return list;
  }

  static Future<void> _saveEntries(String place, List<PlaceNoteEntry> entries) async {
    await placeNotesBox.put(place, PlaceNotes(place: place, entries: entries));
  }

  /// 指定したテキストのエントリを探す(大文字小文字等はそのまま完全一致)。
  /// 見つからなければ null。
  static PlaceNoteEntry? _findEntry(List<PlaceNoteEntry> entries, String text) {
    for (final e in entries) {
      if (e.text == text) return e;
    }
    return null;
  }

  /// 各所ごとに保持する「履歴」(最近使った文章)の最大件数。
  /// これを超える古いものは自動的に削除(定型文登録済みのものは履歴からの
  /// 除外のみ。定型文自体は消さない)される。
  static const int maxHistoryEntriesPerPlace = 10;

  /// 点検リストの入力欄で文章が「確定」された(フォーカスが外れた等)タイミングで
  /// 呼び出す。「最近使った文章」の使用日時を更新するだけで、定型文には
  /// 自動登録しない。既存の点検記録(InspectionItem.note)には一切影響しない。
  /// 履歴は新しい順に最大[maxHistoryEntriesPerPlace]件までとし、同内容は
  /// 1件にまとめ、古いものから自動的に削除する(定型文登録済みのものは
  /// 履歴から外れるだけで、定型文としては残る)。
  static Future<void> recordNoteUsed(String place, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    final existing = _findEntry(entries, trimmed);
    if (existing != null) {
      existing.lastUsedAt = DateTime.now();
      // 以前非表示にしていても、再度自分で使った場合は履歴に戻す
      existing.isHidden = false;
    } else {
      entries.add(PlaceNoteEntry(text: trimmed, lastUsedAt: DateTime.now()));
    }
    _trimHistory(entries);
    await _saveEntries(place, entries);
  }

  /// 履歴(非表示でなく使用日時を持つエントリ)が[maxHistoryEntriesPerPlace]件を
  /// 超える場合、古いものから「履歴」としての扱いを外す。定型文(isStarred)で
  /// あれば使用日時だけ消して定型文としては残し、定型文でなければエントリ
  /// 自体を削除する(※点検記録InspectionItem.noteには一切影響しない)。
  static void _trimHistory(List<PlaceNoteEntry> entries) {
    final history = entries
        .where((e) => !e.isHidden && e.lastUsedAt != null)
        .toList()
      ..sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
    if (history.length <= maxHistoryEntriesPerPlace) return;
    final overflow = history.sublist(maxHistoryEntriesPerPlace);
    for (final e in overflow) {
      if (e.isStarred) {
        e.lastUsedAt = null;
      } else {
        entries.remove(e);
      }
    }
  }

  /// 文章を「定型文」として登録する(☆を付ける)。同じ文章が既に存在する
  /// 場合は isStarred を true にするだけ(重複登録はしない)。
  /// 戻り値: 新たに登録された場合は true、既に定型文として登録済み
  /// (重複)だった場合は false。
  static Future<bool> starNote(String place, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    final existing = _findEntry(entries, trimmed);
    if (existing != null) {
      if (existing.isStarred) {
        // 既に同じ各所に同じ文章が定型文登録済み: 重複登録しない
        return false;
      }
      existing.isStarred = true;
    } else {
      entries.add(PlaceNoteEntry(text: trimmed, isStarred: true));
    }
    await _saveEntries(place, entries);
    return true;
  }

  /// 定型文の並び順を1つ上下に入れ替える(定型文一覧内での並び替えのみ、
  /// 履歴や点検記録には影響しない)。
  static Future<void> reorderStarredNote(
    String place,
    String text, {
    required bool moveUp,
  }) async {
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    final starredIndices = <int>[
      for (var i = 0; i < entries.length; i++)
        if (entries[i].isStarred) i,
    ];
    final pos = starredIndices.indexWhere((idx) => entries[idx].text == text);
    if (pos == -1) return;
    final targetPos = moveUp ? pos - 1 : pos + 1;
    if (targetPos < 0 || targetPos >= starredIndices.length) return;
    final i1 = starredIndices[pos];
    final i2 = starredIndices[targetPos];
    final tmp = entries[i1];
    entries[i1] = entries[i2];
    entries[i2] = tmp;
    await _saveEntries(place, entries);
  }

  /// 定型文の登録を解除する(☆を外す)。文章自体は履歴に残る。
  static Future<void> unstarNote(String place, String text) async {
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    final existing = _findEntry(entries, text);
    if (existing == null) return;
    existing.isStarred = false;
    await _saveEntries(place, entries);
  }

  /// 定型文の文章そのものを編集する(テキストを書き換える)。
  /// 既存の点検記録(InspectionItem.note)は独立したコピーのため影響を受けない。
  static Future<void> editStarredNoteText(
    String place,
    String oldText,
    String newText,
  ) async {
    final trimmedNew = newText.trim();
    if (trimmedNew.isEmpty || trimmedNew == oldText) return;
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    final existing = _findEntry(entries, oldText);
    if (existing == null) return;
    // 編集後の文章が既に別エントリとして存在する場合は重複させず、
    // そちらを定型文として扱い、元のエントリは削除する。
    final duplicate = _findEntry(entries, trimmedNew);
    if (duplicate != null && duplicate != existing) {
      duplicate.isStarred = true;
      entries.remove(existing);
    } else {
      existing.text = trimmedNew;
    }
    await _saveEntries(place, entries);
  }

  /// 履歴(最近使った文章)から複数の候補をまとめて非表示にする。
  /// 非表示にしても文章・定型文登録状態は保持される(完全削除ではない)。
  static Future<void> hideNotes(String place, List<String> texts) async {
    if (texts.isEmpty) return;
    final targets = texts.toSet();
    final entries = List<PlaceNoteEntry>.from(getNoteEntriesForPlace(place));
    for (final e in entries) {
      if (targets.contains(e.text)) e.isHidden = true;
    }
    await _saveEntries(place, entries);
  }

  /// 「各所」の選択肢一覧を取得(なければデフォルトを返す)
  static List<String> getPlaceOptions() {
    final raw = settingsBox.get(placeOptionsKey);
    if (raw is List) return raw.cast<String>();
    return List<String>.from(kPlaceOptions);
  }

  /// 「各所」の選択肢一覧を保存(追加・削除・並び替えを反映)
  static Future<void> savePlaceOptions(List<String> options) async {
    await settingsBox.put(placeOptionsKey, options);
  }
}
