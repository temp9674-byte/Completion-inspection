import 'dart:typed_data';
import 'package:hive/hive.dart';

/// 添付図面(PDFまたは写真画像)
///
/// Web/Androidの両方で確実に動作させるため、ファイルパスではなく
/// 本体のバイト列(Uint8List)をそのままHiveデータベースに保存する。
/// (path_providerはWeb版の実装が存在しないため、ファイルシステム経由の
/// 保存はWebプレビューで失敗する。バイト列直接保存であればどちらでも動作する)
///
/// PDFだけでなく、カメラ撮影・ギャラリー選択した写真も同じモデルで扱う。
/// mimeType が 'image/' で始まる場合は写真として扱う(isImage参照)。
class DrawingPdf extends HiveObject {
  String id;
  String fileName;
  Uint8List bytes; // PDF/画像本体のバイト列
  DateTime addedAt;
  String mimeType; // 例: 'application/pdf', 'image/jpeg', 'image/png'

  // ---- 水道・電気メーター№の自動表示位置 ----
  // 配置図面上の1箇所(ページ・相対座標)に、表紙情報で入力した
  // 「水道メーター№」(上段)「電気メーター№」(下段)をまとめて自動表示する。
  // 位置は該当ページの幅・高さに対する相対座標(0.0〜1.0)。
  // meterInfoPage が null の場合は未設定(表示しない)。
  int? meterInfoPage; // メーター情報を表示するページ番号(1始まり)
  double? meterInfoDx;
  double? meterInfoDy;

  // ---- Excel出力時の図面差し替え用「役割タグ」 ----
  // テンプレートのどの枠(平面図1階/2階/3階・配置図・立面図・その他)に
  // この図面を割り当てるかを表す。null の場合は未割り当て(取り込み順に
  // よる自動割り当てロジックに委ねる)。値は [DrawingRole] の定数を使う。
  String? role;

  DrawingPdf({
    required this.id,
    required this.fileName,
    required this.bytes,
    required this.addedAt,
    this.mimeType = 'application/pdf',
    this.meterInfoPage,
    this.meterInfoDx,
    this.meterInfoDy,
    this.role,
  });

  /// メーター情報(水道・電気メーター№)の表示位置が設定済みか
  bool get hasMeterInfoPosition =>
      meterInfoPage != null && meterInfoDx != null && meterInfoDy != null;

  /// 写真(画像ファイル)として追加されたものかどうか
  bool get isImage => mimeType.startsWith('image/');

  /// PDF/画像のファイルサイズ(バイト数)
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

/// Excel出力時の図面差し替えで使う「役割タグ」の定数・表示名・並び順。
/// テンプレート(inspection_template.xlsx)側の画像枠に対応する。
class DrawingRole {
  static const String floor1 = 'floor1'; // 平面図1階
  static const String floor2 = 'floor2'; // 平面図2階
  static const String floor3 = 'floor3'; // 平面図3階
  static const String sitePlan = 'site_plan'; // 配置図
  static const String elevation = 'elevation'; // 立面図
  static const String foundation = 'foundation'; // 基礎伏図
  static const String other = 'other'; // その他

  /// 取り込み順の自動割り当てで使う順序(1枚目→2枚目…の順にこの配列を適用)
  static const List<String> autoAssignOrder = [
    floor1,
    floor2,
    floor3,
    sitePlan,
    elevation,
    foundation,
    other,
  ];

  static const Map<String, String> labels = {
    floor1: '平面図1階',
    floor2: '平面図2階',
    floor3: '平面図3階',
    sitePlan: '配置図',
    elevation: '立面図',
    foundation: '基礎伏図',
    other: 'その他',
  };

  static String labelOf(String? role) => labels[role] ?? '未割り当て';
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
      // 旧データ(mimeTypeフィールドが存在しない)はすべてPDFとして扱う
      mimeType: fields[4] as String? ?? 'application/pdf',
      // 以下は追加フィールド。旧データ(フィールドが存在しない)はnull(未設定)になる。
      meterInfoPage: fields[5] as int?,
      meterInfoDx: fields[6] as double?,
      meterInfoDy: fields[7] as double?,
      // 追加フィールド。旧データ(フィールドが存在しない)はnull
      // (未割り当て=取り込み順による自動割り当てロジックに委ねる)。
      role: fields[8] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, DrawingPdf obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.fileName)
      ..writeByte(2)
      ..write(obj.bytes)
      ..writeByte(3)
      ..write(obj.addedAt)
      ..writeByte(4)
      ..write(obj.mimeType)
      ..writeByte(5)
      ..write(obj.meterInfoPage)
      ..writeByte(6)
      ..write(obj.meterInfoDx)
      ..writeByte(7)
      ..write(obj.meterInfoDy)
      ..writeByte(8)
      ..write(obj.role);
  }
}
