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
  // テンプレートのどの枠(平面図1階/2階/3階・配置図・立面図1〜4・
  // 基礎伏図・その他)にこの図面を割り当てるかを表す。null の場合は
  // 未割り当て(取り込み順による自動割り当てロジックに委ねる)。
  // 値は [DrawingRole] の定数を使う。
  String? role;

  // ---- 切り抜き(トリミング)範囲 ----
  // 平面図シートに1階(左)・2階(右)が並ぶ、立面図シートに4つの立面が
  // 並ぶような図面から、一部だけを切り抜いて別図面として扱うための情報。
  // bytes は元図面のバイト列をそのまま保持し、表示・書き出しの際に
  // cropPage ページ目をレンダリングして相対範囲で切り抜く。
  // 座標はページ/画像の幅・高さに対する相対座標(0.0〜1.0)。
  // マーカー・メーター情報の座標は「切り抜き後の画像」に対する相対座標
  // として扱う(プレビュー表示と書き出しで一致させるため)。
  // いずれかが null の場合は切り抜き無し(従来通り全体を表示)。
  int? cropPage; // 切り抜き対象ページ番号(1始まり。写真は1)
  double? cropLeft;
  double? cropTop;
  double? cropRight;
  double? cropBottom;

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
    this.cropPage,
    this.cropLeft,
    this.cropTop,
    this.cropRight,
    this.cropBottom,
  });

  /// 切り抜き範囲が設定済みで有効か(全フィールドが揃い、面積があること)
  bool get hasCrop =>
      cropPage != null &&
      cropLeft != null &&
      cropTop != null &&
      cropRight != null &&
      cropBottom != null &&
      cropRight! > cropLeft! &&
      cropBottom! > cropTop!;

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
  static const String elevation = 'elevation'; // 立面図1(値は旧「立面図」と互換)
  static const String elevation2 = 'elevation2'; // 立面図2
  static const String elevation3 = 'elevation3'; // 立面図3
  static const String elevation4 = 'elevation4'; // 立面図4
  static const String foundation = 'foundation'; // 基礎伏図
  static const String other = 'other'; // その他

  /// 取り込み順の自動割り当てで使う順序(1枚目→2枚目…の順にこの配列を適用)
  static const List<String> autoAssignOrder = [
    floor1,
    floor2,
    floor3,
    sitePlan,
    elevation,
    elevation2,
    elevation3,
    elevation4,
    foundation,
    other,
  ];

  static const Map<String, String> labels = {
    floor1: '平面図1階',
    floor2: '平面図2階',
    floor3: '平面図3階',
    sitePlan: '配置図',
    elevation: '立面図1',
    elevation2: '立面図2',
    elevation3: '立面図3',
    elevation4: '立面図4',
    foundation: '基礎伏図',
    other: 'その他',
  };

  static String labelOf(String? role) => labels[role] ?? '未割り当て';
}

/// 切り抜き図面を新規作成する際の指定値(切り抜きエディタ→Provider)。
/// 座標はページ/画像に対する相対座標(0.0〜1.0)。
class DrawingCropSpec {
  final int page; // 1始まり(写真は1)
  final double left;
  final double top;
  final double right;
  final double bottom;
  final String? role;

  const DrawingCropSpec({
    required this.page,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.role,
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
      // 切り抜き範囲(追加フィールド)。旧データはnull(切り抜き無し)。
      cropPage: fields[9] as int?,
      cropLeft: fields[10] as double?,
      cropTop: fields[11] as double?,
      cropRight: fields[12] as double?,
      cropBottom: fields[13] as double?,
    );
  }

  @override
  void write(BinaryWriter writer, DrawingPdf obj) {
    writer
      ..writeByte(14)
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
      ..write(obj.role)
      ..writeByte(9)
      ..write(obj.cropPage)
      ..writeByte(10)
      ..write(obj.cropLeft)
      ..writeByte(11)
      ..write(obj.cropTop)
      ..writeByte(12)
      ..write(obj.cropRight)
      ..writeByte(13)
      ..write(obj.cropBottom);
  }
}
