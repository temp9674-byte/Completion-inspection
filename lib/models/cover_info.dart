import 'package:hive/hive.dart';

/// 表紙(点検票ヘッダー)情報
/// 元Excelの46〜51行目に対応する情報
class CoverInfo extends HiveObject {
  String department; // 部署 (I46)
  String officeName; // 営業所 (K46 / G50)
  String electricMeterNo; // 電気メータ№ (F46 -> value)
  String waterMeterNo; // 水道メータ№ (F47 -> value)
  String constructionNo; // 工事№ (F48 -> G48)
  String constructionName; // 工事名 (I48 -> J48)
  String inspectionDate; // 検査日 (I50 -> J50)
  String inspectionTime; // 検査時間 (I51 -> J51)
  String constructionManager; // 工事担当者 (F51 -> G51)
  String inspector; // 検査担当 (L50 -> M50 の押印欄名前として利用)
  String qualityDept; // 品質管理部 (I47)

  CoverInfo({
    this.department = '品質管理部',
    this.officeName = '',
    this.electricMeterNo = '',
    this.waterMeterNo = '',
    this.constructionNo = '',
    this.constructionName = '',
    this.inspectionDate = '',
    this.inspectionTime = '',
    this.constructionManager = '',
    this.inspector = '',
    this.qualityDept = '品質管理部',
  });

  /// 案件共有ファイル(JSON)への書き出し用
  Map<String, dynamic> toJson() => {
    'department': department,
    'officeName': officeName,
    'electricMeterNo': electricMeterNo,
    'waterMeterNo': waterMeterNo,
    'constructionNo': constructionNo,
    'constructionName': constructionName,
    'inspectionDate': inspectionDate,
    'inspectionTime': inspectionTime,
    'constructionManager': constructionManager,
    'inspector': inspector,
    'qualityDept': qualityDept,
  };

  /// 案件共有ファイル(JSON)からの読み込み用
  factory CoverInfo.fromJson(Map<String, dynamic> json) => CoverInfo(
    department: json['department'] as String? ?? '品質管理部',
    officeName: json['officeName'] as String? ?? '',
    electricMeterNo: json['electricMeterNo'] as String? ?? '',
    waterMeterNo: json['waterMeterNo'] as String? ?? '',
    constructionNo: json['constructionNo'] as String? ?? '',
    constructionName: json['constructionName'] as String? ?? '',
    inspectionDate: json['inspectionDate'] as String? ?? '',
    inspectionTime: json['inspectionTime'] as String? ?? '',
    constructionManager: json['constructionManager'] as String? ?? '',
    inspector: json['inspector'] as String? ?? '',
    qualityDept: json['qualityDept'] as String? ?? '品質管理部',
  );
}

class CoverInfoAdapter extends TypeAdapter<CoverInfo> {
  @override
  final int typeId = 0;

  @override
  CoverInfo read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CoverInfo(
      department: fields[0] as String? ?? '品質管理部',
      officeName: fields[1] as String? ?? '',
      electricMeterNo: fields[2] as String? ?? '',
      waterMeterNo: fields[3] as String? ?? '',
      constructionNo: fields[4] as String? ?? '',
      constructionName: fields[5] as String? ?? '',
      inspectionDate: fields[6] as String? ?? '',
      inspectionTime: fields[7] as String? ?? '',
      constructionManager: fields[8] as String? ?? '',
      inspector: fields[9] as String? ?? '',
      qualityDept: fields[10] as String? ?? '品質管理部',
    );
  }

  @override
  void write(BinaryWriter writer, CoverInfo obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.department)
      ..writeByte(1)
      ..write(obj.officeName)
      ..writeByte(2)
      ..write(obj.electricMeterNo)
      ..writeByte(3)
      ..write(obj.waterMeterNo)
      ..writeByte(4)
      ..write(obj.constructionNo)
      ..writeByte(5)
      ..write(obj.constructionName)
      ..writeByte(6)
      ..write(obj.inspectionDate)
      ..writeByte(7)
      ..write(obj.inspectionTime)
      ..writeByte(8)
      ..write(obj.constructionManager)
      ..writeByte(9)
      ..write(obj.inspector)
      ..writeByte(10)
      ..write(obj.qualityDept);
  }
}
