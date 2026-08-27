import 'package:hive/hive.dart';

/// 図面PDF上に配置する指摘箇所マーカー(番号ピン)
class PdfMarker extends HiveObject {
  String id;
  String pdfId; // 対象のDrawingPdf.id
  int pageNumber; // 何ページ目に配置したか(1始まり)
  double dx; // ページ幅に対する相対X座標(0.0〜1.0)
  double dy; // ページ高さに対する相対Y座標(0.0〜1.0)
  int number; // 表示する番号
  String note; // 指摘内容メモ(任意)
  DateTime createdAt;

  PdfMarker({
    required this.id,
    required this.pdfId,
    required this.pageNumber,
    required this.dx,
    required this.dy,
    required this.number,
    this.note = '',
    required this.createdAt,
  });
}

class PdfMarkerAdapter extends TypeAdapter<PdfMarker> {
  @override
  final int typeId = 5;

  @override
  PdfMarker read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PdfMarker(
      id: fields[0] as String,
      pdfId: fields[1] as String,
      pageNumber: fields[2] as int,
      dx: fields[3] as double,
      dy: fields[4] as double,
      number: fields[5] as int,
      note: fields[6] as String? ?? '',
      createdAt: fields[7] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, PdfMarker obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.pdfId)
      ..writeByte(2)
      ..write(obj.pageNumber)
      ..writeByte(3)
      ..write(obj.dx)
      ..writeByte(4)
      ..write(obj.dy)
      ..writeByte(5)
      ..write(obj.number)
      ..writeByte(6)
      ..write(obj.note)
      ..writeByte(7)
      ..write(obj.createdAt);
  }
}
