import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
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

  test('50件を超えて追加した項目は新しいワークシートに出力される', () async {
    final cover = CoverInfo(constructionName: '50件超えテスト');
    // 標準50件 + 追加10件 = 60件
    final items = List.generate(60, (i) => InspectionItem(no: i + 1));
    items[59].place = '外';
    items[59].note = '追加項目の動作確認テキスト';

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    expect(bytes.isNotEmpty, true);

    final archive = ZipDecoder().decodeBytes(bytes);

    // 1枚目のシートにはNo.60(行61)の内容が書き込まれていないこと(=下に埋もれない)
    final sheet1Xml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>,
    );
    expect(sheet1Xml.contains('追加項目の動作確認テキスト'), false);

    // 51件目以降用の新しいワークシートファイルが追加されていること
    final extSheet = archive.files.firstWhere(
      (f) => f.name == 'xl/worksheets/sheet_ext1.xml',
      orElse: () => throw Exception('追加ワークシートが見つかりません'),
    );
    final extXml = utf8.decode(extSheet.content as List<int>);
    // No.51は新シートの行2(ヘッダー行の次)に書き込まれているはず
    // (元テンプレートのスタイル属性 s="..." は保持されるため、A2セルの
    // タグ全体ではなく値部分のみで判定する)
    expect(
      RegExp(r'<c r="A2"[^>]*t="n"><v>51</v></c>').hasMatch(extXml),
      true,
    );
    // No.60(10件目)は新シートの行11
    expect(extXml.contains('追加項目の動作確認テキスト'), true);

    // workbook.xml に新しいシート(51から始まるシート名)が登録されていること
    final workbookXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/workbook.xml').content as List<int>,
    );
    expect(workbookXml.contains('51'), true);

    // workbook.xml.rels / [Content_Types].xml にも追加シートの定義が反映されていること
    final relsXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/_rels/workbook.xml.rels').content as List<int>,
    );
    expect(relsXml.contains('sheet_ext1.xml'), true);

    final contentTypesXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == '[Content_Types].xml').content as List<int>,
    );
    expect(contentTypesXml.contains('sheet_ext1.xml'), true);

    // テンプレート側の上限(500件)を超えないことを確認
    expect(ExcelTemplateService.maxItemCount, greaterThanOrEqualTo(60));

    // 追加シートが1枚目と同じ罫線・書式(mergeCells)を保持していること
    expect(extXml.contains('mergeCell'), true);
    // 追加シートにも表紙情報(工事名)が同じ内容で表示されていること
    expect(extXml.contains('50件超えテスト'), true);
    // 追加シート専用の図面(drawing)ファイルが生成され、関連付けられていること
    final extSheetRels = archive.files.firstWhere(
      (f) => f.name == 'xl/worksheets/_rels/sheet_ext1.xml.rels',
      orElse: () => throw Exception('追加シートのrelsが見つかりません'),
    );
    final extSheetRelsXml = utf8.decode(extSheetRels.content as List<int>);
    expect(extSheetRelsXml.contains('drawing_ext1.xml'), true);
    final extDrawing = archive.files.firstWhere(
      (f) => f.name == 'xl/drawings/drawing_ext1.xml',
      orElse: () => throw Exception('追加シートの図面ファイルが見つかりません'),
    );
    expect((extDrawing.content as List<int>).isNotEmpty, true);
  });

  test('100件を超える場合は2枚以上の追加ワークシートに分割される', () async {
    final cover = CoverInfo(constructionName: '2枚分割テスト');
    // 標準50件 + 追加70件 = 120件 (51-100が1枚目の追加シート、101-120が2枚目)
    final items = List.generate(120, (i) => InspectionItem(no: i + 1));
    items[119].place = 'LDK';
    items[119].note = '2枚目シートの最終項目';

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    final archive = ZipDecoder().decodeBytes(bytes);

    final sheetNames = archive.files.map((f) => f.name).toList();
    expect(sheetNames.contains('xl/worksheets/sheet_ext1.xml'), true);
    expect(sheetNames.contains('xl/worksheets/sheet_ext2.xml'), true);

    final ext2Xml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/worksheets/sheet_ext2.xml').content as List<int>,
    );
    expect(ext2Xml.contains('2枚目シートの最終項目'), true);
  });

  Future<Archive> buildFooterArchive() async {
    final cover = CoverInfo(
      constructionName: 'フッターテスト現場',
      waterMeterNo: '82837',
      electricMeterNo: 'M26G406186',
      inspector: 'テスト花子',
    );
    final items = List.generate(60, (i) => InspectionItem(no: i + 1));
    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    return ZipDecoder().decodeBytes(bytes);
  }

  XmlDocument footerXmlOf(Archive archive, String name) =>
      XmlDocument.parse(utf8.decode(
        archive.files.firstWhere((f) => f.name == name).content as List<int>,
      ));

  const footerNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

  Set<String?> footerMerges(Archive archive, String sheetName) =>
      footerXmlOf(archive, sheetName)
          .rootElement
          .findAllElements('mergeCell', namespace: footerNs)
          .map((m) => m.getAttribute('ref'))
          .toSet();

  void expectFooterStyle(Archive archive, String cellRef) {
    final styles = footerXmlOf(archive, 'xl/styles.xml');
    final fonts = styles.rootElement
        .findElements('fonts', namespace: footerNs)
        .first
        .findElements('font', namespace: footerNs)
        .toList();
    final xfs = styles.rootElement
        .findElements('cellXfs', namespace: footerNs)
        .first
        .findElements('xf', namespace: footerNs)
        .toList();
    final sheet = footerXmlOf(archive, 'xl/worksheets/sheet1.xml');
    final cell = sheet.rootElement
        .findAllElements('c', namespace: footerNs)
        .firstWhere((c) => c.getAttribute('r') == cellRef);
    final xf = xfs[int.parse(cell.getAttribute('s')!)];
    final font = fonts[int.parse(xf.getAttribute('fontId')!)];
    expect(font.findElements('sz', namespace: footerNs).first.getAttribute('val'),
        '16', reason: '$cellRef font size');
    final alignment = xf.findElements('alignment', namespace: footerNs).first;
    expect(alignment.getAttribute('horizontal'), 'center',
        reason: '$cellRef horizontal');
    expect(alignment.getAttribute('vertical'), 'center',
        reason: '$cellRef vertical');
  }

  test('フッター結合セルが1枚目にある', () async {
    final merges = footerMerges(await buildFooterArchive(), 'xl/worksheets/sheet1.xml');
    for (final range in ['G46:H46', 'G47:H47', 'L47:O47', 'M50:O51']) {
      expect(merges, contains(range), reason: range);
    }
  });

  test('フッター結合セルが追加シートにある', () async {
    final merges = footerMerges(await buildFooterArchive(), 'xl/worksheets/sheet_ext1.xml');
    for (final range in ['G46:H46', 'G47:H47', 'L47:O47', 'M50:O51']) {
      expect(merges, contains(range), reason: range);
    }
  });

  test('電気メーター欄が中央寄せ16pt', () async {
    expectFooterStyle(await buildFooterArchive(), 'G46');
  });

  test('水道メーター欄が中央寄せ16pt', () async {
    expectFooterStyle(await buildFooterArchive(), 'G47');
  });

  test('検査担当者欄が中央寄せ16pt', () async {
    expectFooterStyle(await buildFooterArchive(), 'L47');
  });

  test('検査担当欄が中央寄せ16pt', () async {
    expectFooterStyle(await buildFooterArchive(), 'M50');
  });

}
