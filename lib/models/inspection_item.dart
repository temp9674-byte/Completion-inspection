import 'package:hive/hive.dart';

/// 点検リストの各所(CD列)ドロップダウン選択肢
const List<String> kPlaceOptions = [
  '外',
  'LDK',
  'UB',
  '洗面',
  '洋1',
  '洋2',
  '洋3',
  '寝室',
  '小屋裏',
  '床下',
  'ユーティリティ',
];

/// 各所ごとの是正指示事項(E列)デフォルト候補
/// ユーザーが自由に追加・編集できるように Hive の別ボックスで管理する初期値
const Map<String, List<String>> kDefaultItemsByPlace = {
  '外': [
    '外壁点検口を開ける',
    '散水栓ボックスを開ける',
    '給湯器点検口を開ける',
    '郵便受けを開ける',
    '屋外コンセントカバーを開ける',
    'エアコン室外機カバーを開ける',
    'その他',
  ],
  'LDK': [
    '収納を開ける',
    'キッチン収納を開ける',
    '床下点検口を開ける',
    'シューズボックスを開ける',
    'カウンター下収納を開ける',
    'TVボード収納を開ける',
    '分電盤カバーを開ける',
    'その他',
  ],
  'UB': ['浴室点検口を開ける', '換気扇カバーを開ける', '浴室収納を開ける', 'エプロンを開ける', 'その他'],
  '洗面': ['洗面台下収納を開ける', '洗濯機パン点検口を開ける', '点検口を開ける', '収納を開ける', 'その他'],
  '洋1': ['クローゼットを開ける', '収納を開ける', '押入れを開ける', '点検口を開ける', 'その他'],
  '洋2': ['クローゼットを開ける', '収納を開ける', '押入れを開ける', '点検口を開ける', 'その他'],
  '洋3': ['クローゼットを開ける', '収納を開ける', '押入れを開ける', '点検口を開ける', 'その他'],
  '寝室': ['ウォークインクローゼットを開ける', '収納を開ける', '押入れを開ける', '点検口を開ける', 'その他'],
  '小屋裏': ['小屋裏点検口を開ける', '収納を開ける', 'その他'],
  '床下': ['床下点検口を開ける', 'その他'],
  'ユーティリティ': ['収納を開ける', '分電盤カバーを開ける', '点検口を開ける', 'その他'],
};

class InspectionItem extends HiveObject {
  int no; // 1〜50
  String place; // 各所(CD列結合セルの値)
  String note; // 是正指示事項(E列)

  InspectionItem({required this.no, this.place = '', this.note = ''});

  InspectionItem copyWith({String? place, String? note}) {
    return InspectionItem(
      no: no,
      place: place ?? this.place,
      note: note ?? this.note,
    );
  }

  /// 案件共有ファイル(JSON)への書き出し用
  Map<String, dynamic> toJson() => {'no': no, 'place': place, 'note': note};

  /// 案件共有ファイル(JSON)からの読み込み用
  factory InspectionItem.fromJson(Map<String, dynamic> json) => InspectionItem(
    no: json['no'] as int,
    place: json['place'] as String? ?? '',
    note: json['note'] as String? ?? '',
  );
}

class InspectionItemAdapter extends TypeAdapter<InspectionItem> {
  @override
  final int typeId = 1;

  @override
  InspectionItem read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return InspectionItem(
      no: fields[0] as int,
      place: fields[1] as String? ?? '',
      note: fields[2] as String? ?? '',
    );
  }

  @override
  void write(BinaryWriter writer, InspectionItem obj) {
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write(obj.no)
      ..writeByte(1)
      ..write(obj.place)
      ..writeByte(2)
      ..write(obj.note);
  }
}
