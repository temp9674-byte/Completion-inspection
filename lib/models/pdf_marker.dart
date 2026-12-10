import 'package:hive/hive.dart';

/// 図面PDF上に配置する指摘箇所マーカー(番号ピン・線・チェック等)
class PdfMarker extends HiveObject {
  String id;
  String pdfId; // 対象のDrawingPdf.id
  int pageNumber; // 何ページ目に配置したか(1始まり)
  double dx; // ページ幅に対する相対X座標(0.0〜1.0)= タップした位置(アンカー)
  double dy; // ページ高さに対する相対Y座標(0.0〜1.0)= タップした位置(アンカー)
  int number; // 表示する番号(番号タイプの時のみ画面に表示される。並び順の基準にも使う)
  String note; // 指摘内容メモ(旧バージョンの名残。現在はUIから入力欄を廃止)
  DateTime createdAt;

  // ---- 表示スタイル ----
  int colorValue; // マーカーの色(ARGB int値)
  double size; // マーカーの直径・長さ(px)

  // ---- マーカー種別・形状 ----
  // markerType: 0=番号 1=線のみ 2=レ点チェック 3=○チェック(中が透明) 4=フリーハンド(自由描画)
  int markerType;
  // shape: 0=円形 1=四角形 (番号タイプの地の形に使用)
  int shape;

  // ---- フリーハンド(自由描画)の軌跡 ----
  // markerType == typeFreehand の場合のみ使用。指でなぞった軌跡を、
  // ページ幅・高さに対する相対座標(0.0〜1.0)のdx,dyを交互に並べた
  // 配列として保持する([dx0, dy0, dx1, dy1, ...])。
  // 旧データ(このフィールドが存在しない)はnullのままとし、
  // 描画時は「点がない」として扱う(後方互換)。
  List<double>? freehandPoints;

  // ---- ラベル位置(アンカーからの相対オフセット) ----
  // アンカー(dx, dy)を基準に、ページ幅/高さに対する相対オフセット値で
  // ラベルの表示位置をずらす。0.0, 0.0の場合はアンカーと同位置に表示される。
  double labelDx;
  double labelDy;

  static const int defaultColorValue = 0xFFE53935; // 従来の赤色
  static const double defaultSize = 28.0;
  static const double minSize = 10.0;
  static const double maxSize = 64.0;

  // マーカー種別の定数
  static const int typeNumber = 0; // 番号ピン
  static const int typeLine = 1; // 線のみ(数字を出さない)
  static const int typeCheckV = 2; // レ点チェック
  static const int typeHollowCircle = 3; // ○チェック(中が透明)
  static const int typeFreehand = 4; // フリーハンド(自由描画の軌跡)

  // 形状の定数
  static const int shapeCircle = 0;
  static const int shapeSquare = 1;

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
    this.markerType = typeNumber,
    this.shape = shapeCircle,
    this.labelDx = 0.0,
    this.labelDy = 0.0,
    this.freehandPoints,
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
      // 以下は追加フィールド。旧データ(フィールドが存在しない)は
      // デフォルト値にフォールバックすることで後方互換性を保つ。
      colorValue: fields[8] as int? ?? PdfMarker.defaultColorValue,
      size: fields[9] as double? ?? PdfMarker.defaultSize,
      labelDx: fields[10] as double? ?? 0.0,
      labelDy: fields[11] as double? ?? 0.0,
      markerType: fields[12] as int? ?? PdfMarker.typeNumber,
      shape: fields[13] as int? ?? PdfMarker.shapeCircle,
      // 旧データ(フィールドが存在しない)はnull(フリーハンド軌跡なし)
      freehandPoints: (fields[14] as List?)?.cast<double>(),
    );
  }

  @override
  void write(BinaryWriter writer, PdfMarker obj) {
    writer
      ..writeByte(15)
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
      ..write(obj.labelDy)
      ..writeByte(12)
      ..write(obj.markerType)
      ..writeByte(13)
      ..write(obj.shape)
      ..writeByte(14)
      ..write(obj.freehandPoints);
  }
}
