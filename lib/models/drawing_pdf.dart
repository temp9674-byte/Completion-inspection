import 'dart:typed_data';
import 'package:hive/hive.dart';

/// 添付図面PDF
///
/// Web/Androidの両方で確実に動作させるため、ファイルパスではなく
/// PDFのバイト列(Uint8List)をそのままHiveデータベースに保存する。
/// (path_providerはWeb版の実装が存在しないため、ファイルシステム経由の
/// 保存はWebプレビューで失敗する。バイト列直接保存であればどちらでも動作する)
class DrawingPdf extends HiveObject {
  String id;
  String fileName;
  Uint8List bytes; // PDF本体のバイト列
  DateTime addedAt;

  DrawingPdf({
    required this.id,
    required this.fileName,
    required this.bytes,
    required this.addedAt,
  });

  /// PDFのファイルサイズ(バイト数)
  int get sizeBytes => bytes.length;

  /// 表示用にファイルサイズをMB表記に変換
  String get sizeLabel {
    final mb = bytes.length / (1024 * 1024);
    if (mb < 0.1) {
      final kb = bytes.length / 1024;
      return '${kb.toStringAsFixed(0)} KB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }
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
    // 旧バージョン(filePath方式)との後方互換:
    // fields[2] が String(旧filePath)の場合は空バイト列を割り当てる
    final rawBytesField = fields[2];
    final Uint8List bytes = rawBytesField is Uint8List
        ? rawBytesField
        : Uint8List(0);
    return DrawingPdf(
      id: fields[0] as String,
      fileName: fields[1] as String,
      bytes: bytes,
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
      ..write(obj.bytes)
      ..writeByte(3)
      ..write(obj.addedAt);
  }
}
