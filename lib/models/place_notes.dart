import 'package:hive/hive.dart';

/// 各所ごとの是正指示事項「候補1件」の情報。
///
/// - [isStarred] : true の場合は「定型文」として選択画面の上段に表示される。
///   ユーザーが［☆ 定型文に登録］を押した時だけ true になる(自動登録はしない)。
/// - [isHidden] : true の場合は「最近使った文章」一覧から非表示になる。
///   非表示にしても文章そのものは削除されず、定型文として登録することは
///   引き続き可能(定型文一覧には影響しない)。
/// - [lastUsedAt] : 点検リストの入力欄でこの文章が確定(フォーカスが外れる等)
///   された最新日時。「最近使った文章」の並び替えに使う。
class PlaceNoteEntry {
  String text;
  bool isStarred;
  bool isHidden;
  DateTime? lastUsedAt;

  PlaceNoteEntry({
    required this.text,
    this.isStarred = false,
    this.isHidden = false,
    this.lastUsedAt,
  });

  PlaceNoteEntry copyWith({
    String? text,
    bool? isStarred,
    bool? isHidden,
    DateTime? lastUsedAt,
  }) {
    return PlaceNoteEntry(
      text: text ?? this.text,
      isStarred: isStarred ?? this.isStarred,
      isHidden: isHidden ?? this.isHidden,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'text': text,
        'isStarred': isStarred,
        'isHidden': isHidden,
        'lastUsedAt': lastUsedAt?.millisecondsSinceEpoch,
      };

  factory PlaceNoteEntry.fromMap(Map<dynamic, dynamic> map) {
    return PlaceNoteEntry(
      text: map['text'] as String? ?? '',
      isStarred: map['isStarred'] as bool? ?? false,
      isHidden: map['isHidden'] as bool? ?? false,
      lastUsedAt: map['lastUsedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['lastUsedAt'] as int)
          : null,
    );
  }
}

/// 各所ごとの是正指示事項候補リストを保持する(新形式)。
///
/// 【旧形式との互換性】
/// 旧バージョンは `notes: List<String>` という単純な文字列リストのみを
/// 保存していた(typeId=3, フィールド数2)。新形式は同じ typeId=3 を使い、
/// フィールドを追加する形で後方互換を保つ:
/// - フィールド0 (place): 変更なし
/// - フィールド1 (notes): 【廃止・読み込み専用】旧データの移行元としてのみ使う。
///   新規保存時はこのフィールドには何も書き込まない。
/// - フィールド2 (entries): 新形式のエントリ一覧(List<Map>として保存)。
///
/// 旧データ読み込み時、entries が無く notes のみ存在する場合は、
/// notes の各文字列を「非定型文・非表示でない・使用日時なし」の
/// PlaceNoteEntry として自動的に引き継ぐ(何も削除されない)。
class PlaceNotes extends HiveObject {
  String place;
  // 旧データ互換のため残す。新形式では使用しない(常に空リストで保存する)。
  List<String> notes;
  List<PlaceNoteEntry> entries;

  PlaceNotes({
    required this.place,
    List<String>? notes,
    List<PlaceNoteEntry>? entries,
  })  : notes = notes ?? const [],
        entries = entries ?? const [];

  /// 旧形式(文字列リストのみ)から新形式のエントリ一覧を組み立てる。
  /// 既に新形式のデータ(entries)がある場合はそちらを優先する。
  static List<PlaceNoteEntry> migrateEntries({
    required List<String> legacyNotes,
    required List<PlaceNoteEntry> existingEntries,
  }) {
    if (existingEntries.isNotEmpty) return existingEntries;
    return legacyNotes
        .map((text) => PlaceNoteEntry(text: text))
        .toList();
  }
}

class PlaceNotesAdapter extends TypeAdapter<PlaceNotes> {
  @override
  final int typeId = 3;

  @override
  PlaceNotes read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    final legacyNotes = (fields[1] as List?)?.cast<String>() ?? const [];
    final rawEntries = fields[2] as List?;
    final existingEntries = rawEntries != null
        ? rawEntries
            .whereType<Map>()
            .map((m) => PlaceNoteEntry.fromMap(m))
            .toList()
        : <PlaceNoteEntry>[];

    return PlaceNotes(
      place: fields[0] as String,
      notes: legacyNotes,
      entries: PlaceNotes.migrateEntries(
        legacyNotes: legacyNotes,
        existingEntries: existingEntries,
      ),
    );
  }

  @override
  void write(BinaryWriter writer, PlaceNotes obj) {
    // 新形式のentries(obj.entries)が既にある場合はそちらを正としてnotesフィールド
    // には何も書かない。万一entriesが空でnotesに値が残っている(=旧形式から
    // まだ変換されていないインスタンスをそのまま保存しようとしている)場合は、
    // データを失わないようnotesフィールドをそのまま書き込んでおく
    // (次回読み込み時にmigrateEntriesで自動的にentriesへ移行される)。
    final legacyToPersist = obj.entries.isEmpty ? obj.notes : const <String>[];
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write(obj.place)
      ..writeByte(1)
      ..write(legacyToPersist)
      ..writeByte(2)
      ..write(obj.entries.map((e) => e.toMap()).toList());
  }
}
