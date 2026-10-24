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
/// ワークシートを追加している。
///
/// 追加ワークシートは「1枚目のシートのXML構造(罫線・列幅・セル結合・図面画像・
/// 表紙情報欄)をそのまま複製」し、No列(A列)だけ51〜100等にずらし、
/// 各所(C列)・是正指示事項(E列)の内容を該当する項目で差し替える方式を採用する。
/// これにより追加シートも1〜50ページ目と完全に同じ見た目(罫線・図面・表紙情報つき)
/// になる。図面画像(drawing1.xml)も追加シートごとに複製して埋め込む。
class ExcelTemplateService {
  static const String _templateAssetPath =
      'assets/templates/inspection_template.xlsx';
  static const String _sheetPath = 'xl/worksheets/sheet1.xml';
  static const String _sheetRelsPath = 'xl/worksheets/_rels/sheet1.xml.rels';
  static const String _drawingPath = 'xl/drawings/drawing1.xml';
  static const String _drawingRelsPath = 'xl/drawings/_rels/drawing1.xml.rels';
  static const String _workbookPath = 'xl/workbook.xml';
  static const String _workbookRelsPath = 'xl/_rels/workbook.xml.rels';
  static const String _contentTypesPath = '[Content_Types].xml';
  static const String _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const String _rNs =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  /// テンプレート側で用意している点検項目行の最大数(2〜501行目 = No.1〜500)。
  static const int maxItemCount = 500;

  /// 1枚のワークシートに収める点検項目の件数(50件を超えたら新しいシートに分割する)
  static const int itemsPerSheet = 50;

  /// 1枚目シートの点検項目データ行の最終行番号(ヘッダー行1 + 項目50件 = 51行目まで)
  static const int _lastItemRow = itemsPerSheet + 1;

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

    final originalSheet1Xml = utf8.decode(
      archive.files
          .firstWhere(
            (f) => f.name == _sheetPath,
            orElse: () => throw Exception('テンプレート内に $_sheetPath が見つかりません'),
          )
          .content as List<int>,
    );
    final originalSheetRelsXml = utf8.decode(
      archive.files
          .firstWhere(
            (f) => f.name == _sheetRelsPath,
            orElse: () => throw Exception('テンプレート内に $_sheetRelsPath が見つかりません'),
          )
          .content as List<int>,
    );
    final originalDrawingBytes = archive.files
        .firstWhere(
          (f) => f.name == _drawingPath,
          orElse: () => throw Exception('テンプレート内に $_drawingPath が見つかりません'),
        )
        .content as List<int>;
    final originalDrawingRelsBytes = archive.files
        .firstWhere(
          (f) => f.name == _drawingRelsPath,
          orElse: () => throw Exception('テンプレート内に $_drawingRelsPath が見つかりません'),
        )
        .content as List<int>;

    // ---- 1枚目のシート(表紙 + No.1〜50)を生成 ----
    final document = XmlDocument.parse(originalSheet1Xml);
    final firstPageItems = items.where((e) => e.no <= itemsPerSheet).toList();
    for (final item in firstPageItems) {
      final row = item.no + 1; // No.1 -> row2
      _setInlineStringCell(document, 'C$row', item.place);
      _setInlineStringCell(document, 'E$row', item.note);
    }
    _applyCoverInfo(document, cover);
    final sheet1Bytes = Uint8List.fromList(utf8.encode(document.toXmlString()));

    // ---- 51件目以降: 50件ごとに追加シートを作成 ----
    // 項目数そのものではなく「最大No.」を基準にシート数を決める(連番前提のため)。
    final maxNo = items.isEmpty ? 0 : items.map((e) => e.no).reduce((a, b) => a > b ? a : b);
    final totalSheetsNeeded = maxNo <= itemsPerSheet
        ? 1
        : (maxNo / itemsPerSheet).ceil();
    final extraSheetCount = totalSheetsNeeded - 1;

    final itemsByNo = {for (final it in items) it.no: it};

    final extraSheetFileNames = <String>[];
    final extraSheetNames = <String>[];
    final extraSheetBytesList = <Uint8List>[];
    final extraSheetRelsFileNames = <String>[];
    final extraSheetRelsBytesList = <Uint8List>[];
    final extraDrawingFileNames = <String>[];
    final extraDrawingBytesList = <Uint8List>[];
    final extraDrawingRelsFileNames = <String>[];
    final extraDrawingRelsBytesList = <Uint8List>[];

    for (var k = 0; k < extraSheetCount; k++) {
      final rangeStart = itemsPerSheet * (k + 1) + 1;
      final rangeEnd = itemsPerSheet * (k + 2);

      // 1枚目のシートと全く同じ構造(罫線・結合セル・図面画像・表紙情報欄)を
      // 複製するため、未編集のオリジナルXML文字列から毎回新しくパースする。
      final extraDoc = XmlDocument.parse(originalSheet1Xml);

      for (var i = 0; i < itemsPerSheet; i++) {
        final no = rangeStart + i;
        final row = i + 2; // テンプレートのNo.1〜50と同じ行位置(2〜51行目)を再利用
        _setNumericCellValue(extraDoc, 'A$row', no);
        final item = itemsByNo[no];
        _setInlineStringCell(extraDoc, 'C$row', item?.place ?? '');
        _setInlineStringCell(extraDoc, 'E$row', item?.note ?? '');
      }
      // 表紙情報(工事名・検査日・メーター№等)は1枚目と同じ内容を継続表示する
      _applyCoverInfo(extraDoc, cover);

      // 51行目より下(テンプレートの未使用行52〜501)は不要なため取り除き、
      // ファイルサイズと処理量を抑える。
      _trimSheetRowsBeyond(extraDoc, _lastItemRow);
      _trimMergeCellsBeyond(extraDoc, _lastItemRow);
      _trimDataValidationRanges(extraDoc, _lastItemRow);
      _updateDimension(extraDoc, 'A1:Q$_lastItemRow');

      final sheetFileName = 'xl/worksheets/sheet_ext${k + 1}.xml';
      final sheetRelsFileName = 'xl/worksheets/_rels/sheet_ext${k + 1}.xml.rels';
      final drawingFileName = 'xl/drawings/drawing_ext${k + 1}.xml';
      final drawingRelsFileName = 'xl/drawings/_rels/drawing_ext${k + 1}.xml.rels';

      extraSheetFileNames.add(sheetFileName);
      extraSheetNames.add('点検項目($rangeStart~$rangeEnd)');
      extraSheetBytesList
          .add(Uint8List.fromList(utf8.encode(extraDoc.toXmlString())));

      // sheetのrelsは元のsheet1.xml.rels(drawingへの参照)の内容をそのまま使い、
      // 参照先ファイル名だけこの追加シート専用のdrawingファイルに差し替える
      extraSheetRelsFileNames.add(sheetRelsFileName);
      extraSheetRelsBytesList.add(Uint8List.fromList(utf8.encode(
        originalSheetRelsXml.replaceAll(
          '/xl/drawings/drawing1.xml',
          '/$drawingFileName',
        ),
      )));

      // 図面画像の配置(位置・サイズ)はテンプレートと全く同じでよいため、
      // drawing1.xml・そのrelsをバイト列のまま複製する
      extraDrawingFileNames.add(drawingFileName);
      extraDrawingBytesList.add(Uint8List.fromList(originalDrawingBytes));
      extraDrawingRelsFileNames.add(drawingRelsFileName);
      extraDrawingRelsBytesList.add(Uint8List.fromList(originalDrawingRelsBytes));
    }

    // rId・sheetId の採番は workbook.xml.rels 側(styles/theme等も含めた
    // 全リレーションシップを把握できる方)を基準に一括計算し、
    // workbook.xml 側のID重複(styles.xmlやtheme1.xmlのrIdとの衝突)を防ぐ。
    final workbookRelsOriginal = utf8.decode(
      archive.files
          .firstWhere(
            (f) => f.name == _workbookRelsPath,
            orElse: () => throw Exception('$_workbookRelsPath が見つかりません'),
          )
          .content as List<int>,
    );
    final ridMatches = RegExp(r'[Ii]d="rId(\d+)"').allMatches(workbookRelsOriginal);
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
        newArchive.addFile(ArchiveFile(file.name, sheet1Bytes.length, sheet1Bytes));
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
          extraDrawingFileNames: extraDrawingFileNames,
        );
        final b = Uint8List.fromList(utf8.encode(modified));
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else {
        final content = file.content as List<int>;
        newArchive.addFile(ArchiveFile(file.name, content.length, content));
      }
    }

    // 追加ワークシート・そのrels・複製した図面ファイル一式をアーカイブに追加
    for (var idx = 0; idx < extraSheetFileNames.length; idx++) {
      newArchive.addFile(ArchiveFile(
        extraSheetFileNames[idx],
        extraSheetBytesList[idx].length,
        extraSheetBytesList[idx],
      ));
      newArchive.addFile(ArchiveFile(
        extraSheetRelsFileNames[idx],
        extraSheetRelsBytesList[idx].length,
        extraSheetRelsBytesList[idx],
      ));
      newArchive.addFile(ArchiveFile(
        extraDrawingFileNames[idx],
        extraDrawingBytesList[idx].length,
        extraDrawingBytesList[idx],
      ));
      newArchive.addFile(ArchiveFile(
        extraDrawingRelsFileNames[idx],
        extraDrawingRelsBytesList[idx].length,
        extraDrawingRelsBytesList[idx],
      ));
    }

    final encoded = ZipEncoder().encode(newArchive);
    if (encoded == null) {
      throw Exception('xlsxファイルの生成に失敗しました');
    }
    return Uint8List.fromList(encoded);
  }

  /// 表紙情報(工事名・検査日・メーター№等)を指定ドキュメントに書き込む。
  /// 1枚目のシートと追加シートの両方で同じ内容を表示するために共通化している。
  static void _applyCoverInfo(XmlDocument document, CoverInfo cover) {
    void setCellText(String ref, String text) {
      _setInlineStringCell(document, ref, text);
    }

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
  }

  /// 指定セル(例: "C2")の XmlElement を探す。見つからなければ null。
  static XmlElement? _findCell(XmlDocument document, String cellRef) {
    final sheetData =
        document.rootElement.findElements('sheetData', namespace: _ns).firstOrNull;
    if (sheetData == null) return null;

    final rowNumMatch = RegExp(r'\d+').firstMatch(cellRef);
    if (rowNumMatch == null) return null;
    final rowNum = rowNumMatch.group(0);

    XmlElement? rowEl;
    for (final r in sheetData.findElements('row', namespace: _ns)) {
      if (r.getAttribute('r') == rowNum) {
        rowEl = r;
        break;
      }
    }
    if (rowEl == null) return null;

    for (final c in rowEl.findElements('c', namespace: _ns)) {
      if (c.getAttribute('r') == cellRef) return c;
    }
    return null;
  }

  /// XML内の指定セル(例: "C2")に文字列値をインラインストリングとして設定する
  static void _setInlineStringCell(
    XmlDocument document,
    String cellRef,
    String text,
  ) {
    final cellEl = _findCell(document, cellRef);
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

  /// XML内の指定セル(例: "A2")に数値を設定する(No列の再採番用)。
  /// スタイル(s属性)はそのまま保持し、罫線・書式を崩さない。
  static void _setNumericCellValue(
    XmlDocument document,
    String cellRef,
    int value,
  ) {
    final cellEl = _findCell(document, cellRef);
    if (cellEl == null) return;
    cellEl.children.removeWhere((node) => node is XmlElement);
    cellEl.setAttribute('t', 'n');
    final vEl = XmlElement(XmlName('v'));
    vEl.children.add(XmlText('$value'));
    cellEl.children.add(vEl);
  }

  /// sheetData内で行番号が maxRow を超える <row> 要素を削除する
  static void _trimSheetRowsBeyond(XmlDocument document, int maxRow) {
    final sheetData =
        document.rootElement.findElements('sheetData', namespace: _ns).firstOrNull;
    if (sheetData == null) return;
    final toRemove = sheetData.findElements('row', namespace: _ns).where((r) {
      final n = int.tryParse(r.getAttribute('r') ?? '');
      return n != null && n > maxRow;
    }).toList();
    for (final r in toRemove) {
      sheetData.children.remove(r);
    }
  }

  /// mergeCells内で参照行番号が maxRow を超える <mergeCell> 要素を削除する
  static void _trimMergeCellsBeyond(XmlDocument document, int maxRow) {
    final mergeCellsEl =
        document.rootElement.findElements('mergeCells', namespace: _ns).firstOrNull;
    if (mergeCellsEl == null) return;
    final toRemove = mergeCellsEl.findElements('mergeCell', namespace: _ns).where((m) {
      final ref = m.getAttribute('ref') ?? '';
      final nums = RegExp(r'\d+').allMatches(ref).map((mm) => int.parse(mm.group(0)!));
      return nums.any((n) => n > maxRow);
    }).toList();
    for (final m in toRemove) {
      mergeCellsEl.children.remove(m);
    }
    final remaining = mergeCellsEl.findElements('mergeCell', namespace: _ns).length;
    if (remaining == 0) {
      mergeCellsEl.parent?.children.remove(mergeCellsEl);
    } else {
      mergeCellsEl.setAttribute('count', '$remaining');
    }
  }

  /// dataValidationのsqref範囲(例: "C2:C501")の終端行を maxRow に短縮する
  static void _trimDataValidationRanges(XmlDocument document, int maxRow) {
    final dvsEl =
        document.rootElement.findElements('dataValidations', namespace: _ns).firstOrNull;
    if (dvsEl == null) return;
    for (final dv in dvsEl.findElements('dataValidation', namespace: _ns)) {
      final sqref = dv.getAttribute('sqref');
      if (sqref == null) continue;
      final updated = sqref.replaceAllMapped(RegExp(r':([A-Z]+)(\d+)'), (m) {
        final col = m.group(1)!;
        final row = int.parse(m.group(2)!);
        final newRow = row > maxRow ? maxRow : row;
        return ':$col$newRow';
      });
      dv.setAttribute('sqref', updated);
    }
  }

  /// <dimension ref="..."/> を更新する
  static void _updateDimension(XmlDocument document, String ref) {
    final dim = document.rootElement.findElements('dimension', namespace: _ns).firstOrNull;
    dim?.setAttribute('ref', ref);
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
      // 1枚目のシートと同じ印刷範囲(A1:P51)を各追加シートにも設定する
      namesBuffer.write(
        '<definedName name="_xlnm.Print_Area" localSheetId="$localSheetId">'
        '\'$name\'!\$A\$1:\$P\$$_lastItemRow</definedName>',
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

  /// [Content_Types].xml に追加ワークシート・追加図面のContent-Type宣言を追加する
  static String _buildModifiedContentTypesXml(
    String originalXml, {
    required List<String> extraSheetFileNames,
    required List<String> extraDrawingFileNames,
  }) {
    if (extraSheetFileNames.isEmpty) return originalXml;

    final buffer = StringBuffer();
    for (final fileName in extraSheetFileNames) {
      buffer.write(
        '<Override PartName="/$fileName" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    for (final fileName in extraDrawingFileNames) {
      buffer.write(
        '<Override PartName="/$fileName" '
        'ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>',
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
