import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:site_inspector/services/excel_template_service.dart';
import 'package:site_inspector/models/cover_info.dart';
import 'package:site_inspector/models/inspection_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Excelテンプレートにデータを差し込んで出力できる', () async {
    final cover = CoverInfo(
      constructionName: 'テスト現場 第1(2号棟)',
      constructionNo: '99999999999',
      officeName: '東京',
      inspectionDate: '2026年8月27日',
      inspectionTime: '10:00〜11:00(60分)',
      constructionManager: 'テスト太郎',
      inspector: 'テスト花子',
    );
    final items = List.generate(50, (i) => InspectionItem(no: i + 1));
    items[0].place = 'LDK';
    items[0].note = '収納を開ける';
    items[1].place = 'UB';
    items[1].note = '換気扇カバーを開ける';

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);

    // 生成されたバイト列が有効なzip(xlsx)であることを確認
    expect(bytes.isNotEmpty, true);
    final archive = ZipDecoder().decodeBytes(bytes);

    // 元のシート構造(点検リストシート + 隠しリストシート)が保持されていること
    final sheetNames = archive.files.map((f) => f.name).toList();
    expect(sheetNames.contains('xl/worksheets/sheet1.xml'), true);
    expect(sheetNames.contains('xl/worksheets/sheet2.xml'), true);

    // 書き込んだセル値がXML内に反映されていることを確認
    final sheetXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>,
    );
    expect(sheetXml.contains('収納を開ける'), true);
    expect(sheetXml.contains('換気扇カバーを開ける'), true);
    expect(sheetXml.contains('テスト現場 第1(2号棟)'), true);
    expect(sheetXml.contains('テスト太郎'), true);

    // データ検証(ドロップダウン)定義が保持されていることを確認
    expect(sheetXml.contains('dataValidation'), true);
  });

  test('水道メーター№・電気メーター№がExcelに正しく出力される', () async {
    final cover = CoverInfo(
      constructionName: 'メーターテスト現場',
      waterMeterNo: '82837 13mm',
      electricMeterNo: 'M26G406186',
    );
    final items = List.generate(50, (i) => InspectionItem(no: i + 1));

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    final archive = ZipDecoder().decodeBytes(bytes);
    final sheetXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>,
    );

    // 水道メーター№(G47)・電気メーター№(G46)の値がそれぞれ書き込まれていること
    expect(sheetXml.contains('82837 13mm'), true);
    expect(sheetXml.contains('M26G406186'), true);
  });

  test('50件を超えて追加した項目もExcelに正しく出力できる', () async {
    final cover = CoverInfo(constructionName: '50件超えテスト');
    // 標準50件 + 追加10件 = 60件
    final items = List.generate(60, (i) => InspectionItem(no: i + 1));
    items[59].place = '外';
    items[59].note = '追加項目の動作確認テキスト';

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    expect(bytes.isNotEmpty, true);

    final archive = ZipDecoder().decodeBytes(bytes);
    final sheetXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>,
    );

    // No.60はrow61(=no+1)に書き込まれているはず
    expect(sheetXml.contains('<c r="A61"'), true);
    expect(sheetXml.contains('追加項目の動作確認テキスト'), true);

    // テンプレート側の上限(500件)を超えないことを確認
    expect(ExcelTemplateService.maxItemCount, greaterThanOrEqualTo(60));
  });
}
