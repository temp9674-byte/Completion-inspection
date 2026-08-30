import 'package:hive/hive.dart';

/// 図面PDF上に配置する指摘箇所マーカー(番号ピン)
class PdfMarker extends HiveObject {
  String id;
  String pdfId; // 対象のDrawingPdf.id
  int pageNumber; // 何ページ目に配置したか(1始まり)
  double dx; // ページ幅に対する相対X座標(0.0〜1.0)= タップした位置(アンカー)
  double dy; // ページ高さに対する相対Y座標(0.0〜1.0)= タップした位置(アンカー)
  int number; // 表示する番号
  String note; // 指摘内容メモ(任意)
  DateTime createdAt;

  // ---- 表示スタイル ----
  int colorValue; // 番号ラベルの色(ARGB int値)
  double size; // 番号ラベルの直径(px)

  // ---- ラベル位置(アンカーからの相対オフセット) ----
  // アンカー(dx, dy)を基準に、ページ幅/高さに対する相対オフセット値で
  // ラベルの表示位置をずらす。0.0, 0.0の場合はアンカーと同位置に表示される。
  double labelDx;
  double labelDy;

  static const int defaultColorValue = 0xFFE53935; // 従来の赤色
  static const double defaultSize = 28.0;

  PdfMarker({
    required this.id,
    required this.pdfId,
    required this.pageNumber,
    required this.dx,
    required this.dy,
    required this.number,
    this.note = '',
    required this.createdAt,
    this.colorValue = defaultColorValue,
    this.size = defaultSize,
    this.labelDx = 0.0,
    this.labelDy = 0.0,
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
      // 以下は追加フィールド。旧データ(フィールド8以降が存在しない)は
      // デフォルト値にフォールバックすることで後方互換性を保つ。
      colorValue: fields[8] as int? ?? PdfMarker.defaultColorValue,
      size: fields[9] as double? ?? PdfMarker.defaultSize,
      labelDx: fields[10] as double? ?? 0.0,
      labelDy: fields[11] as double? ?? 0.0,
    );
  }

  @override
  void write(BinaryWriter writer, PdfMarker obj) {
    writer
      ..writeByte(12)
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
      ..write(obj.createdAt)
      ..writeByte(8)
      ..write(obj.colorValue)
      ..writeByte(9)
      ..write(obj.size)
      ..writeByte(10)
      ..write(obj.labelDx)
      ..writeByte(11)
      ..write(obj.labelDy);
  }
}
