import 'package:hive/hive.dart';

/// 各所ごとの是正指示事項カスタムリストを保持
/// key: 各所名(外, LDK, UB, ...) / value: 候補文章リスト
class PlaceNotes extends HiveObject {
  String place;
  List<String> notes;

  PlaceNotes({required this.place, required this.notes});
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
    return PlaceNotes(
      place: fields[0] as String,
      notes: (fields[1] as List).cast<String>(),
    );
  }

  @override
  void write(BinaryWriter writer, PlaceNotes obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.place)
      ..writeByte(1)
      ..write(obj.notes);
  }
}
