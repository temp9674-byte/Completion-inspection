import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:xml/xml.dart';

import '../models/cover_info.dart';
import '../models/inspection_item.dart';

/// テンプレートExcel(ドロップダウン・セル結合済み)を読み込み、
/// アプリ内の入力データでセルの値だけを差し替えて新しいxlsxバイト列を生成するサービス。
///
/// excel パッケージはデータ検証(ドロップダウン)を書き出せないため、
/// あらかじめ用意したテンプレートの xl/worksheets/sheet1.xml を直接編集する方式を採用する。
///
/// 【ワークシート分割について】
/// テンプレートの1枚目のシート(表紙+点検項目No.1〜50)はA1:P51の範囲のみが
/// 印刷範囲(Print_Area)として設定されているため、51件目以降の項目をそのまま
/// 書き込んでも「1ページ目の下に埋もれて印刷されない/印刷時にレイアウトが崩れる」
/// 問題が発生していた。これを避けるため、51件目以降は50件ごとに新しい
/// ワークシートを追加し、各シートが独立して正しく印刷できるようにしている。
class ExcelTemplateService {
  static const String _templateAssetPath =
      'assets/templates/inspection_template.xlsx';
  static const String _sheetPath = 'xl/worksheets/sheet1.xml';
  static const String _workbookPath = 'xl/workbook.xml';
  static const String _workbookRelsPath = 'xl/_rels/workbook.xml.rels';
  static const String _contentTypesPath = '[Content_Types].xml';
  static const String _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const String _rNs =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  /// テンプレート側で用意している点検項目行の最大数(2〜501行目 = No.1〜500)。
  /// ドロップダウン(データ検証)とC:D結合セルはこの範囲まで用意済み。
  static const int maxItemCount = 500;

  /// 1枚のワークシートに収める点検項目の件数(50件を超えたら新しいシートに分割する)
  static const int itemsPerSheet = 50;

  /// テンプレートを読み込み、cover / items の内容を反映した xlsx バイト列を返す
  static Future<Uint8List> buildXlsx({
    required CoverInfo cover,
    required List<InspectionItem> items,
  }) async {
    final byteData = await rootBundle.load(_templateAssetPath);
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );

    final archive = ZipDecoder().decodeBytes(bytes);

    final targetFile = archive.files.firstWhere(
      (f) => f.name == _sheetPath,
      orElse: () => throw Exception('テンプレート内に $_sheetPath が見つかりません'),
    );

    final xmlString = utf8.decode(targetFile.content as List<int>);
    final document = XmlDocument.parse(xmlString);

    // ---- セルへの書き込みヘルパー ----
    void setCellText(String ref, String text) {
      _setInlineStringCell(document, ref, text);
    }

    // 点検項目(2〜51行目 = No.1〜50)。1枚目のシートには最初の50件のみ書き込む。
    final firstPageItems = items.where((e) => e.no <= itemsPerSheet).toList();
    for (final item in firstPageItems) {
      final row = item.no + 1; // No.1 -> row2
      setCellText('C$row', item.place);
      setCellText('E$row', item.note);
    }

    // 表紙情報
    setCellText('K47', cover.officeName.isEmpty ? '' : '　　　　　　${cover.officeName}');
    setCellText('G48', cover.constructionNo);
    setCellText('J48', cover.constructionName);
    setCellText('G50', cover.officeName);
    setCellText('J50', cover.inspectionDate);
    setCellText('G51', cover.constructionManager);
    setCellText('J51', cover.inspectionTime);
    setCellText('I47', cover.qualityDept);
    setCellText('M50', cover.inspector);
    // 電気メータ№(F46「電気メータ№」の値セル)・水道メータ№(F47「水道メータ№」の値セル)
    setCellText('G46', cover.electricMeterNo);
    setCellText('G47', cover.waterMeterNo);

    final newXmlString = document.toXmlString();
    final sheet1Bytes = Uint8List.fromList(utf8.encode(newXmlString));

    // 51件目以降を50件ずつのチャンクに分割し、それぞれ新しいワークシートにする
    final extraItems = items.where((e) => e.no > itemsPerSheet).toList();
    final extraChunks = <List<InspectionItem>>[];
    for (var i = 0; i < extraItems.length; i += itemsPerSheet) {
      final end =
          (i + itemsPerSheet > extraItems.length) ? extraItems.length : i + itemsPerSheet;
      extraChunks.add(extraItems.sublist(i, end));
    }

    // 追加シートのファイル名・シート名を決定
    final extraSheetFileNames = <String>[];
    final extraSheetNames = <String>[];
    for (var idx = 0; idx < extraChunks.length; idx++) {
      final chunk = extraChunks[idx];
      extraSheetFileNames.add('xl/worksheets/sheet_ext${idx + 1}.xml');
      extraSheetNames.add('点検項目(${chunk.first.no}~${chunk.last.no})');
    }

    // rId・sheetId の採番は workbook.xml.rels 側(styles/theme等も含めた
    // 全リレーションシップを把握できる方)を基準に一括計算し、
    // workbook.xml 側のID重複(styles.xmlやtheme1.xmlのrIdとの衝突)を防ぐ。
    final workbookRelsFile = archive.files.firstWhere(
      (f) => f.name == _workbookRelsPath,
      orElse: () => throw Exception('$_workbookRelsPath が見つかりません'),
    );
    final workbookRelsOriginal = utf8.decode(workbookRelsFile.content as List<int>);
    final ridMatches =
        RegExp(r'[Ii]d="rId(\d+)"').allMatches(workbookRelsOriginal);
    var maxRid = 0;
    for (final m in ridMatches) {
      final v = int.parse(m.group(1)!);
      if (v > maxRid) maxRid = v;
    }
    final newRids = List.generate(
      extraSheetFileNames.length,
      (i) => 'rId${maxRid + 1 + i}',
    );

    // 新しいアーカイブを構築(sheet1・workbook関連ファイルのみ差し替え、他はそのままコピー)
    final newArchive = Archive();
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == _sheetPath) {
        newArchive.addFile(
          ArchiveFile(file.name, sheet1Bytes.length, sheet1Bytes),
        );
      } else if (file.name == _workbookPath) {
        final original = utf8.decode(file.content as List<int>);
        final modified = _buildModifiedWorkbookXml(
          original,
          extraSheetNames: extraSheetNames,
          newRids: newRids,
        );
        final b = Uint8List.fromList(utf8.encode(modified));
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else if (file.name == _workbookRelsPath) {
        final modified = _buildModifiedWorkbookRels(
          workbookRelsOriginal,
          extraSheetFileNames: extraSheetFileNames,
          newRids: newRids,
        );
        final b = Uint8List.fromList(utf8.encode(modified));
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else if (file.name == _contentTypesPath) {
        final original = utf8.decode(file.content as List<int>);
        final modified = _buildModifiedContentTypesXml(
          original,
          extraSheetFileNames: extraSheetFileNames,
        );
        final b = Uint8List.fromList(utf8.encode(modified));
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else {
        final content = file.content as List<int>;
        newArchive.addFile(
          ArchiveFile(file.name, content.length, content),
        );
      }
    }

    // 追加のワークシートファイルをアーカイブに追加
    for (var idx = 0; idx < extraChunks.length; idx++) {
      final xml = _buildExtraSheetXml(extraChunks[idx]);
      final b = Uint8List.fromList(utf8.encode(xml));
      newArchive.addFile(ArchiveFile(extraSheetFileNames[idx], b.length, b));
    }

    final encoded = ZipEncoder().encode(newArchive);
    if (encoded == null) {
      throw Exception('xlsxファイルの生成に失敗しました');
    }
    return Uint8List.fromList(encoded);
  }

  /// XML内の指定セル(例: "C2")に文字列値をインラインストリングとして設定する
  static void _setInlineStringCell(
    XmlDocument document,
    String cellRef,
    String text,
  ) {
    final sheetData = document.rootElement
        .findElements('sheetData', namespace: _ns)
        .firstOrNull;
    if (sheetData == null) return;

    // 行番号を抽出 (例: "C123" -> 123)
    final rowNumMatch = RegExp(r'\d+').firstMatch(cellRef);
    if (rowNumMatch == null) return;
    final rowNum = rowNumMatch.group(0);

    XmlElement? rowEl;
    for (final r in sheetData.findElements('row', namespace: _ns)) {
      if (r.getAttribute('r') == rowNum) {
        rowEl = r;
        break;
      }
    }
    if (rowEl == null) return;

    XmlElement? cellEl;
    for (final c in rowEl.findElements('c', namespace: _ns)) {
      if (c.getAttribute('r') == cellRef) {
        cellEl = c;
        break;
      }
    }
    if (cellEl == null) return;

    // 既存の子要素(v, is, f以外は保持しないシンプル構成なので全削除)をクリア
    cellEl.children.removeWhere((node) => node is XmlElement);

    if (text.isEmpty) {
      // 空にする場合は t="n" のまま値なし(数値タイプの空セルとして扱う)
      cellEl.setAttribute('t', 'n');
      return;
    }

    cellEl.setAttribute('t', 'inlineStr');
    final isEl = XmlElement(XmlName('is'));
    final tEl = XmlElement(XmlName('t'));
    // 前後の空白を保持するため xml:space="preserve" を付与
    tEl.setAttribute('xml:space', 'preserve');
    tEl.children.add(XmlText(text));
    isEl.children.add(tEl);
    cellEl.children.add(isEl);
  }

  /// 51件目以降用の追加ワークシートXMLを生成する。
  /// ヘッダー行(No/各所/是正指示事項) + chunkの件数分の行で構成されるシンプルな
  /// シートで、1枚目のシートと同じドロップダウン(データ検証)を持たせる。
  static String _buildExtraSheetXml(List<InspectionItem> chunk) {
    final lastRow = chunk.length + 1; // ヘッダー行 + データ行数

    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8" standalone="yes"');
    builder.element('worksheet', namespaces: {_ns: null}, nest: () {
      builder.element('sheetPr', nest: () {
        builder.element('pageSetUpPr', attributes: {'fitToPage': '1'});
      });
      builder.element('dimension', attributes: {'ref': 'A1:E$lastRow'});
      builder.element('sheetViews', nest: () {
        builder.element('sheetView', attributes: {'workbookViewId': '0'});
      });
      builder.element('sheetFormatPr', attributes: {
        'baseColWidth': '8',
        'defaultColWidth': '8.99609375',
        'defaultRowHeight': '23.25',
        'customHeight': '1',
      });
      builder.element('cols', nest: () {
        builder.element('col', attributes: {
          'width': '4.08984375',
          'customWidth': '1',
          'min': '1',
          'max': '1',
        });
        builder.element('col', attributes: {
          'width': '1.08984375',
          'customWidth': '1',
          'min': '2',
          'max': '2',
        });
        builder.element('col', attributes: {
          'width': '5.453125',
          'customWidth': '1',
          'min': '3',
          'max': '4',
        });
        builder.element('col', attributes: {
          'width': '113.86328125',
          'customWidth': '1',
          'min': '5',
          'max': '5',
        });
      });
      builder.element('sheetData', nest: () {
        // ヘッダー行
        builder.element('row', attributes: {
          'r': '1',
          'ht': '23.25',
          'customHeight': '1',
          'thickBot': '1',
        }, nest: () {
          _writeCell(builder, 'A1', text: 'No');
          _writeCell(builder, 'B1');
          _writeCell(builder, 'C1', text: '各所');
          _writeCell(builder, 'D1');
          _writeCell(builder, 'E1', text: '是正指示事項');
        });
        // データ行
        for (var i = 0; i < chunk.length; i++) {
          final item = chunk[i];
          final row = i + 2;
          builder.element('row', attributes: {
            'r': '$row',
            'ht': '23.25',
            'customHeight': '1',
          }, nest: () {
            _writeCell(builder, 'A$row', number: item.no);
            _writeCell(builder, 'B$row');
            _writeCell(builder, 'C$row', text: item.place);
            _writeCell(builder, 'D$row');
            _writeCell(builder, 'E$row', text: item.note);
          });
        }
      });
      builder.element('mergeCells', attributes: {'count': '$lastRow'}, nest: () {
        builder.element('mergeCell', attributes: {'ref': 'C1:D1'});
        for (var i = 0; i < chunk.length; i++) {
          final row = i + 2;
          builder.element('mergeCell', attributes: {'ref': 'C$row:D$row'});
        }
      });
      builder.element('dataValidations', attributes: {'count': '2'}, nest: () {
        builder.element('dataValidation', attributes: {
          'sqref': 'C2:C$lastRow',
          'showDropDown': '0',
          'showInputMessage': '1',
          'showErrorMessage': '1',
          'allowBlank': '1',
          'type': 'list',
          'errorStyle': 'stop',
          'errorTitle': '入力エラー',
          'error': 'リストの中から選択してください。',
          'promptTitle': '各所選択',
          'prompt': '各所を選択してください',
        }, nest: () {
          builder.element('formula1', nest: () {
            builder.text(
                '"外,LDK,UB,洗面,洋1,洋2,洋3,寝室,小屋裏,床下,ユーティリティ"');
          });
        });
        builder.element('dataValidation', attributes: {
          'sqref': 'E2:E$lastRow',
          'showDropDown': '0',
          'showInputMessage': '1',
          'showErrorMessage': '1',
          'allowBlank': '1',
          'type': 'list',
          'errorStyle': 'warning',
          'errorTitle': '確認',
          'error': 'リストにない内容です。このまま入力を続けますか?',
          'promptTitle': '是正指示事項',
          'prompt': '各所を選ぶと候補が表示されます。自由に書き換えも可能です。',
        }, nest: () {
          builder.element('formula1', nest: () {
            builder.text(r'INDIRECT($C2)');
          });
        });
      });
      builder.element('printOptions', attributes: {'horizontalCentered': '1'});
      builder.element('pageMargins', attributes: {
        'left': '0.3',
        'right': '0.3',
        'top': '0.5',
        'bottom': '0.3',
        'header': '0.1',
        'footer': '0.1',
      });
      builder.element('pageSetup', attributes: {
        'orientation': 'portrait',
        'paperSize': '9',
        'scale': '90',
        'fitToWidth': '1',
        'fitToHeight': '0',
      });
    });

    return builder.buildDocument().toXmlString();
  }

  /// 追加ワークシート用のセル要素を書き込むヘルパー。
  /// text が指定されていればインライン文字列、number が指定されていれば数値、
  /// どちらも未指定なら空の数値型セル(既存テンプレートと同じ空セル表現)を書く。
  static void _writeCell(
    XmlBuilder builder,
    String ref, {
    String? text,
    int? number,
  }) {
    if (number != null) {
      builder.element('c', attributes: {'r': ref, 't': 'n'}, nest: () {
        builder.element('v', nest: () => builder.text('$number'));
      });
      return;
    }
    if (text != null && text.isNotEmpty) {
      builder.element('c', attributes: {'r': ref, 't': 'inlineStr'}, nest: () {
        builder.element('is', nest: () {
          builder.element('t', attributes: {'xml:space': 'preserve'}, nest: () {
            builder.text(text);
          });
        });
      });
      return;
    }
    builder.element('c', attributes: {'r': ref, 't': 'n'});
  }

  /// workbook.xml に追加ワークシートの sheet エントリと
  /// 各シートの印刷範囲(Print_Area)を追加する。
  /// [newRids] は workbook.xml.rels 側と共通で使用する採番済みのrId一覧。
  static String _buildModifiedWorkbookXml(
    String originalXml, {
    required List<String> extraSheetNames,
    required List<String> newRids,
  }) {
    if (extraSheetNames.isEmpty) return originalXml;

    final sheetIdMatches = RegExp(r'sheetId="(\d+)"').allMatches(originalXml);
    var maxSheetId = 1;
    for (final m in sheetIdMatches) {
      final v = int.parse(m.group(1)!);
      if (v > maxSheetId) maxSheetId = v;
    }

    // workbook.xml内の<sheets>要素中の既存シート数(= 新シートのlocalSheetId開始位置)
    final existingSheetCount = RegExp(r'<sheet[ >]').allMatches(originalXml).length;

    final sheetsBuffer = StringBuffer();
    final namesBuffer = StringBuffer();
    for (var i = 0; i < extraSheetNames.length; i++) {
      final sheetId = maxSheetId + 1 + i;
      final rId = newRids[i];
      final localSheetId = existingSheetCount + i;
      final name = _escapeXmlAttr(extraSheetNames[i]);
      sheetsBuffer.write(
        '<sheet xmlns:r="$_rNs" name="$name" sheetId="$sheetId" state="visible" r:id="$rId"/>',
      );
      namesBuffer.write(
        '<definedName name="_xlnm.Print_Area" localSheetId="$localSheetId">'
        '\'$name\'!\$A\$1:\$E\$501</definedName>',
      );
    }

    var result = originalXml.replaceFirst('</sheets>', '${sheetsBuffer.toString()}</sheets>');
    if (result.contains('</definedNames>')) {
      result = result.replaceFirst(
          '</definedNames>', '${namesBuffer.toString()}</definedNames>');
    } else {
      // definedNamesタグ自体が無い場合は</workbook>の直前に追加
      result = result.replaceFirst(
        '</workbook>',
        '<definedNames>${namesBuffer.toString()}</definedNames></workbook>',
      );
    }
    return result;
  }

  /// workbook.xml.rels に追加ワークシートへのリレーションシップを追加する。
  /// [newRids] は workbook.xml 側と共通で使用する採番済みのrId一覧。
  static String _buildModifiedWorkbookRels(
    String originalXml, {
    required List<String> extraSheetFileNames,
    required List<String> newRids,
  }) {
    if (extraSheetFileNames.isEmpty) return originalXml;

    final buffer = StringBuffer();
    for (var i = 0; i < extraSheetFileNames.length; i++) {
      final rId = newRids[i];
      final target = '/${extraSheetFileNames[i]}';
      buffer.write(
        '<Relationship Type="$_rNs/worksheet" Target="$target" Id="$rId"/>',
      );
    }
    return originalXml.replaceFirst('</Relationships>', '${buffer.toString()}</Relationships>');
  }

  /// [Content_Types].xml に追加ワークシートのContent-Type宣言を追加する
  static String _buildModifiedContentTypesXml(
    String originalXml, {
    required List<String> extraSheetFileNames,
  }) {
    if (extraSheetFileNames.isEmpty) return originalXml;

    final buffer = StringBuffer();
    for (final fileName in extraSheetFileNames) {
      buffer.write(
        '<Override PartName="/$fileName" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    return originalXml.replaceFirst('</Types>', '${buffer.toString()}</Types>');
  }

  static String _escapeXmlAttr(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }
}

extension _FirstOrNullExt<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
