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
class ExcelTemplateService {
  static const String _templateAssetPath =
      'assets/templates/inspection_template.xlsx';
  static const String _sheetPath = 'xl/worksheets/sheet1.xml';
  static const String _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

  /// テンプレート側で用意している点検項目行の最大数(2〜501行目 = No.1〜500)。
  /// ドロップダウン(データ検証)とC:D結合セルはこの範囲まで用意済み。
  static const int maxItemCount = 500;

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

    // 点検項目(2〜51行目 = No.1〜50)
    for (final item in items) {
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
    final newContentBytes = Uint8List.fromList(utf8.encode(newXmlString));

    // 新しいアーカイブを構築(対象ファイルのみ差し替え)
    final newArchive = Archive();
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == _sheetPath) {
        newArchive.addFile(
          ArchiveFile(file.name, newContentBytes.length, newContentBytes),
        );
      } else {
        final content = file.content as List<int>;
        newArchive.addFile(
          ArchiveFile(file.name, content.length, content),
        );
      }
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
}

extension _FirstOrNullExt<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
