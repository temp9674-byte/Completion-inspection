import 'package:hive/hive.dart';
import 'cover_info.dart';
import 'inspection_item.dart';

/// 点検項目の初期件数(元のExcelフォーマットに合わせたデフォルト行数)
const int kDefaultItemCount = 50;

/// 1つの点検案件(=Excel 1ファイル分)をまとめるコンテナ
class InspectionProject extends HiveObject {
  String id;
  String title; // 案件名(一覧表示用。工事名と同期させる)
  CoverInfo cover;
  List<InspectionItem> items; // 初期50件、必要に応じて追加可能(最大500件)
  List<String> pdfIds; // DrawingPdf.id のリスト
  DateTime createdAt;
  DateTime updatedAt;
  // 他の端末で書き出した共有ファイルを読み込んで作成された案件かどうか。
  // 案件一覧で「受信」ラベルを表示し、自分で作った案件と見分けられるようにする。
  bool isImported;

  InspectionProject({
    required this.id,
    required this.title,
    required this.cover,
    required this.items,
    required this.pdfIds,
    required this.createdAt,
    required this.updatedAt,
    this.isImported = false,
  });

  factory InspectionProject.createEmpty(String id) {
    final now = DateTime.now();
    return InspectionProject(
      id: id,
      title: '新規点検リスト',
      cover: CoverInfo(),
      items: List.generate(kDefaultItemCount, (i) => InspectionItem(no: i + 1)),
      pdfIds: [],
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 末尾に点検項目を1件追加する(No.は連番で自動採番)
  void addItem() {
    final nextNo = items.isEmpty ? 1 : items.last.no + 1;
    items.add(InspectionItem(no: nextNo));
  }

  /// 指定したNo.の行の直後に空の行を1件挿入する。
  /// 挿入する行の内容(箇所・是正指示事項)は空で、既存の行の内容はすべて
  /// そのまま維持される(位置だけがずれる)。
  ///
  /// 行の総数の扱い:
  /// - 入力済み(箇所または是正指示事項が入っている)の行が[kDefaultItemCount]
  ///   件未満のときは、末尾付近にある空行を1つ減らして総数を変えないようにする
  ///   (結果的に総数は変わらない)。
  /// - 入力済みの行がすでに[kDefaultItemCount]件以上あるとき(=空行で
  ///   吸収できないとき)は、挿入した分だけ総数が増える。
  ///
  /// 挿入後はNo.を1から振り直す。
  void insertItemAfter(int no) {
    final idx = items.indexWhere((e) => e.no == no);
    if (idx == -1) return;

    final filledCount = items
        .where((e) => e.place.isNotEmpty || e.note.isNotEmpty)
        .length;
    final shouldCompact = filledCount < kDefaultItemCount;

    final newItem = InspectionItem(no: 0);
    items.insert(idx + 1, newItem);

    if (shouldCompact) {
      // 新しく挿入した行自体は対象外にして、末尾側から空行(箇所・是正指示事項
      // とも未入力の行)を1つ探して削除し、総数を変えないようにする。
      for (var i = items.length - 1; i >= 0; i--) {
        final e = items[i];
        if (!identical(e, newItem) && e.place.isEmpty && e.note.isEmpty) {
          items.removeAt(i);
          break;
        }
      }
    }

    for (var i = 0; i < items.length; i++) {
      items[i].no = i + 1;
    }
  }

  /// No.が[noA]の行と[noB]の行を入れ替える(内容を丸ごと交換し、No.を振り直す)。
  /// 「入力済みのみ表示」フィルターなどで、画面上の隣の行と実際の配列上の
  /// 隣が異なる場合でも正しく入れ替えられるよう、No.を指定して操作する。
  void swapItems(int noA, int noB) {
    final idxA = items.indexWhere((e) => e.no == noA);
    final idxB = items.indexWhere((e) => e.no == noB);
    if (idxA == -1 || idxB == -1) return;
    final tmp = items[idxA];
    items[idxA] = items[idxB];
    items[idxB] = tmp;
    for (var i = 0; i < items.length; i++) {
      items[i].no = i + 1;
    }
  }

  /// 「並び替えモード」のドラッグ&ドロップ(長押しで掴んで好きな位置まで動かす)
  /// 用の並び替え。[oldIndex]にあった行を[newIndex]の位置まで移動する。
  /// 引数は `ReorderableListView.onReorder` の仕様に合わせており、
  /// 移動元より後ろに移動する場合は呼び出し側の補正(newIndex-1)を
  /// 行わずそのまま渡してよい(このメソッド内で吸収する)。
  /// 行の内容(箇所・是正指示事項)は丸ごと移動し、移動後はNo.を振り直す。
  void reorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= items.length) return;
    if (oldIndex < newIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= items.length) return;
    if (oldIndex == newIndex) return;
    final item = items.removeAt(oldIndex);
    items.insert(newIndex, item);
    for (var i = 0; i < items.length; i++) {
      items[i].no = i + 1;
    }
  }

  /// 指定したNo.の項目を削除し、以降のNo.を詰め直す。
  /// 削除後も一覧が最低[kDefaultItemCount]行表示されるよう、
  /// 末尾に空の項目を補ってNo.を振り直す(消えるのは入力内容とその行の
  /// 位置のみで、他の項目・他の案件には影響しない)。
  void removeItem(int no) {
    items.removeWhere((e) => e.no == no);
    for (var i = 0; i < items.length; i++) {
      items[i].no = i + 1;
    }
    while (items.length < kDefaultItemCount) {
      items.add(InspectionItem(no: items.length + 1));
    }
  }

  /// この案件を複製する。表紙情報・添付図面・写真はそのまま引き継ぎ、
  /// 点検リストの「各所」「是正指示事項」の入力内容だけをクリアした
  /// 新しい案件を作成する(項目数・番号はそのまま維持)。
  ///
  /// [newPdfIds] を指定した場合はそれを複製後のpdfIdsとして使う
  /// (呼び出し側で図面・マーカーの実体を複製した新しいIDのリストを渡すため)。
  /// 省略した場合は元のpdfIdsをそのままコピーする(実体は共有されるので
  /// 呼び出し側で図面を複製しない場合のみ使うこと)。
  InspectionProject duplicateClearingItems(
    String newId, {
    List<String>? newPdfIds,
  }) {
    final now = DateTime.now();
    return InspectionProject(
      id: newId,
      title: '$title(コピー)',
      cover: CoverInfo(
        department: cover.department,
        officeName: cover.officeName,
        electricMeterNo: cover.electricMeterNo,
        waterMeterNo: cover.waterMeterNo,
        constructionNo: cover.constructionNo,
        constructionName: cover.constructionName,
        inspectionDate: cover.inspectionDate,
        inspectionTime: cover.inspectionTime,
        constructionManager: cover.constructionManager,
        inspector: cover.inspector,
        qualityDept: cover.qualityDept,
      ),
      items: items
          .map((e) => InspectionItem(no: e.no, place: '', note: ''))
          .toList(),
      pdfIds: newPdfIds ?? List<String>.from(pdfIds),
      createdAt: now,
      updatedAt: now,
    );
  }
}

class InspectionProjectAdapter extends TypeAdapter<InspectionProject> {
  @override
  final int typeId = 4;

  @override
  InspectionProject read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return InspectionProject(
      id: fields[0] as String,
      title: fields[1] as String,
      cover: fields[2] as CoverInfo,
      items: (fields[3] as List).cast<InspectionItem>(),
      pdfIds: (fields[4] as List).cast<String>(),
      createdAt: fields[5] as DateTime,
      updatedAt: fields[6] as DateTime,
      // 旧データ(フィールドが存在しない)は自作の案件として扱う(false)
      isImported: fields[7] as bool? ?? false,
    );
  }

  @override
  void write(BinaryWriter writer, InspectionProject obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.cover)
      ..writeByte(3)
      ..write(obj.items)
      ..writeByte(4)
      ..write(obj.pdfIds)
      ..writeByte(5)
      ..write(obj.createdAt)
      ..writeByte(6)
      ..write(obj.updatedAt)
      ..writeByte(7)
      ..write(obj.isImported);
  }
}
