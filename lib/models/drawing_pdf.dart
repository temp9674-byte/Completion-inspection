import 'package:hive/hive.dart';

/// 添付図面PDF
class DrawingPdf extends HiveObject {
  String id;
  String fileName;
  String filePath; // アプリ内保存先パス
  DateTime addedAt;

  DrawingPdf({
    required this.id,
    required this.fileName,
    required this.filePath,
    required this.addedAt,
  });
}

class DrawingPdfAdapter extends TypeAdapter<DrawingPdf> {
  @override
  final int typeId = 2;

  @override
  DrawingPdf read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return DrawingPdf(
      id: fields[0] as String,
      fileName: fields[1] as String,
      filePath: fields[2] as String,
      addedAt: fields[3] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, DrawingPdf obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.fileName)
      ..writeByte(2)
      ..write(obj.filePath)
      ..writeByte(3)
      ..write(obj.addedAt);
  }
}
