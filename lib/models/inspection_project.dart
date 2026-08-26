import 'package:hive/hive.dart';
import 'cover_info.dart';
import 'inspection_item.dart';

/// 1つの点検案件(=Excel 1ファイル分)をまとめるコンテナ
class InspectionProject extends HiveObject {
  String id;
  String title; // 案件名(一覧表示用。工事名と同期させる)
  CoverInfo cover;
  List<InspectionItem> items; // 50件
  List<String> pdfIds; // DrawingPdf.id のリスト
  DateTime createdAt;
  DateTime updatedAt;

  InspectionProject({
    required this.id,
    required this.title,
    required this.cover,
    required this.items,
    required this.pdfIds,
    required this.createdAt,
    required this.updatedAt,
  });

  factory InspectionProject.createEmpty(String id) {
    final now = DateTime.now();
    return InspectionProject(
      id: id,
      title: '新規点検リスト',
      cover: CoverInfo(),
      items: List.generate(50, (i) => InspectionItem(no: i + 1)),
      pdfIds: [],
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
    );
  }

  @override
  void write(BinaryWriter writer, InspectionProject obj) {
    writer
      ..writeByte(7)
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
      ..write(obj.updatedAt);
  }
}
