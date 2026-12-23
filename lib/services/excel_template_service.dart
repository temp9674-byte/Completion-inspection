import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:xml/xml.dart';

import '../models/cover_info.dart';
import '../models/drawing_pdf.dart';
import '../models/inspection_item.dart';

/// Excel出力(ExcelTemplateService.buildXlsx)に渡す「役割タグ付きの代表画像」。
/// [role] は [DrawingRole] の定数。[bytes] はPNG/JPEG等の画像バイト列
/// (PDFの場合は代表ページ、写真の場合はその画像そのもの。いずれもマーカー等を
/// 焼き込んだ「書き出し用」バイト列を渡すことを想定している)。
class DrawingRoleImage {
  final String role;
  final Uint8List bytes;
  const DrawingRoleImage({required this.role, required this.bytes});
}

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
  static const String _stylesPath = 'xl/styles.xml';
  static const String _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const String _rNs =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  // drawing1.xml(図面配置情報)用の名前空間
  static const String _xdrNs =
      'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing';
  static const String _aNs = 'http://schemas.openxmlformats.org/drawingml/2006/main';

  /// テンプレートの画像枠(drawing1.xml内に8個ある<twoCellAnchor>)への
  /// 役割タグ割り当て。枠ごとに候補役割の優先リストを持ち、
  /// drawingImagesByRole に存在する最初の役割の画像を使う。
  ///
  /// 割り当て: rId1=平面図1階 / rId2=平面図2階 / rId3=平面図3階 /
  /// rId4=配置図 / rId5=立面図1 / rId6=立面図2 / rId7=基礎伏図 /
  /// rId8=立面図3。
  ///
  /// 【フォールバック】3階建ては少ないため、平面図3階の画像が無い場合は
  /// rId3枠に立面図4を入れ、それも無ければ「その他」を入れる。
  /// どの枠にも入らなかった役割の画像は単に差し込まれない
  /// (ZIP書き出し等では引き続き全件を参照できる)。
  /// 同じ役割タグが複数の図面に付いている場合も、Excelに差し込めるのは
  /// 役割ごとに1枚のみ(呼び出し側が渡した [Map] の値)。
  static const Map<String, List<String>> _rIdToRoleCandidates = {
    'rId1': [DrawingRole.floor1],
    'rId2': [DrawingRole.floor2],
    'rId3': [DrawingRole.floor3, DrawingRole.elevation4, DrawingRole.other],
    'rId4': [DrawingRole.sitePlan],
    'rId5': [DrawingRole.elevation],
    'rId6': [DrawingRole.elevation2],
    'rId7': [DrawingRole.foundation],
    'rId8': [DrawingRole.elevation3],
  };

  /// テンプレート側で用意している点検項目行の最大数(2〜501行目 = No.1〜500)。
  static const int maxItemCount = 500;

  /// 1枚のワークシートに収める点検項目の件数(50件を超えたら新しいシートに分割する)
  static const int itemsPerSheet = 50;

  /// 「各所」(C列)セルの文字サイズ
  static const double _placeFontSize = 11;

  /// 「是正指示事項」(E列)セルの文字サイズ
  static const double _largeFontSize = 18;

  /// 表紙フッターの電気メーター№・水道メーター№・検査担当者欄の文字サイズ
  static const double _footerFontSize = 16;

  /// 表紙フッターでセル結合して中央寄せ・16ptにする入力欄
  static const List<String> _footerMergedRanges = [
    'G46:H46', // 電気メーター№
    'G47:H47', // 水道メーター№
    'L47:O47', // 検査担当者・立会担当者
    'M50:O51', // 検査担当(テンプレートで結合済み)
  ];

  /// 1枚目シートの点検項目データ行の最終行番号(ヘッダー行1 + 項目50件 = 51行目まで)
  static const int _lastItemRow = itemsPerSheet + 1;

  /// テンプレートを読み込み、cover / items の内容を反映した xlsx バイト列を返す。
  ///
  /// [drawingImagesByRole] を渡すと、テンプレートの固定サンプル画像
  /// (8枠)を該当する役割タグの画像に差し替える
  /// (枠と役割の対応・フォールバックは [_rIdToRoleCandidates] 参照)。
  /// キーは [DrawingRole] の定数、値は焼き込み済みのPNG/JPEG画像バイト列。
  /// 指定しない(null/空)場合やマップに該当する役割が無い枠は、サンプル画像を
  /// 削除して空欄にする(枠ごと取り除く)。
  static Future<Uint8List> buildXlsx({
    required CoverInfo cover,
    required List<InspectionItem> items,
    Map<String, Uint8List>? drawingImagesByRole,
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
    final originalStylesXml = utf8.decode(
      archive.files
          .firstWhere(
            (f) => f.name == _stylesPath,
            orElse: () => throw Exception('テンプレート内に $_stylesPath が見つかりません'),
          )
          .content as List<int>,
    );

    // テンプレート内の元の図面サンプル画像(xl/media/imageN.png)をrIdごとに
    // 引いておく(差し替え判定に使う)。
    final mediaByFileName = <String, List<int>>{
      for (final f in archive.files)
        if (f.name.startsWith('xl/media/')) f.name: f.content as List<int>,
    };

    // drawing1.xml / drawing1.xml.rels を解析し、画像差し替え・空欄化を反映した
    // 新しい drawing XMLバイト列・差し替え後の画像ファイル群を生成する。
    final patched = await _buildPatchedDrawing(
      drawingXmlBytes: Uint8List.fromList(originalDrawingBytes),
      drawingRelsXmlBytes: Uint8List.fromList(originalDrawingRelsBytes),
      mediaByFileName: mediaByFileName,
      drawingImagesByRole: drawingImagesByRole,
    );

    // 「各所」「是正指示事項」「電気/水道メーター№」の文字サイズを指定値に
    // 変更するためのスタイル管理(罫線・配置・結合は元のまま、フォントサイズだけ
    // 変更した新しいスタイルをstyles.xmlに追加して差し替える)。
    final styleSizer = _FontSizeStyleSizer(originalStylesXml);

    // ---- 1枚目のシート(表紙 + No.1〜50)を生成 ----
    final document = XmlDocument.parse(originalSheet1Xml);
    final firstPageItems = items.where((e) => e.no <= itemsPerSheet).toList();
    for (final item in firstPageItems) {
      final row = item.no + 1; // No.1 -> row2
      _setInlineStringCell(document, 'C$row', item.place);
      _setInlineStringCell(document, 'E$row', item.note);
    }
    _applyCoverInfo(document, cover);
    _applyFontSizes(document, styleSizer);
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
      _applyFontSizes(extraDoc, styleSizer);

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
      // 差し替え済み(または空欄化済み)のdrawing1.xml・そのrelsを複製する。
      // これにより51件超過時の追加シートにも、1枚目と同じ差し替え後の
      // 図面画像が反映される。
      extraDrawingFileNames.add(drawingFileName);
      extraDrawingBytesList.add(Uint8List.fromList(patched.drawingXmlBytes));
      extraDrawingRelsFileNames.add(drawingRelsFileName);
      extraDrawingRelsBytesList.add(Uint8List.fromList(patched.drawingRelsXmlBytes));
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
      } else if (file.name == _stylesPath) {
        // 「各所」「是正指示事項」「メーター№」の文字サイズ変更用に追加した
        // フォント・スタイル定義を反映したstyles.xmlに差し替える。
        final b = Uint8List.fromList(utf8.encode(styleSizer.buildModifiedStylesXml()));
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else if (file.name == _drawingPath) {
        // 役割タグに応じて画像を差し替え・空欄化した1枚目シート用drawing1.xml
        final b = patched.drawingXmlBytes;
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else if (file.name == _drawingRelsPath) {
        final b = patched.drawingRelsXmlBytes;
        newArchive.addFile(ArchiveFile(file.name, b.length, b));
      } else if (patched.mediaReplacements.containsKey(file.name)) {
        // xl/media/imageN.png を実際の図面画像(またはサイズ0=削除済み枠の
        // ダミー)に差し替える。
        final b = patched.mediaReplacements[file.name]!;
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

  /// drawing1.xml / drawing1.xml.rels を解析し、[drawingImagesByRole] に
  /// 従って画像を差し替える(枠の位置・サイズ(xfrm)はテンプレートのまま)。
  /// 画像側は、白い余白を自動で切り落としたうえで、枠のアスペクト比に
  /// 合わせて白でパディングする contain 方式に加工してから差し込むため、
  /// 切り抜いた範囲全体が欠けずに枠いっぱいに最大表示される
  /// (srcRectによる中央クロップは行わず、全辺0にする)。
  /// 該当する役割タグの画像が渡されなかった枠は、
  /// <twoCellAnchor>要素ごと削除して空欄にする。
  ///
  /// 戻り値には、差し替え後のdrawing1.xml/.relsバイト列に加えて、
  /// 「xl/media/imageN.png」→「差し替え後の画像バイト列」のマップも含める
  /// (アーカイブ構築時にこのマップのキーに一致するファイルのみ中身を差し替える)。
  static Future<_PatchedDrawing> _buildPatchedDrawing({
    required Uint8List drawingXmlBytes,
    required Uint8List drawingRelsXmlBytes,
    required Map<String, List<int>> mediaByFileName,
    Map<String, Uint8List>? drawingImagesByRole,
  }) async {
    final roleImages = drawingImagesByRole ?? const {};

    final drawingDoc = XmlDocument.parse(utf8.decode(drawingXmlBytes));
    final relsDoc = XmlDocument.parse(utf8.decode(drawingRelsXmlBytes));

    // rId -> 画像ファイル名("xl/media/imageN.png") のマップをrelsから作る
    final rIdToFileName = <String, String>{};
    for (final rel in relsDoc.rootElement.findElements('Relationship')) {
      final id = rel.getAttribute('Id');
      final target = rel.getAttribute('Target');
      if (id == null || target == null) continue;
      // Target は "/xl/media/image1.png" のような絶対パス表記
      final normalized = target.startsWith('/') ? target.substring(1) : target;
      rIdToFileName[id] = normalized;
    }

    final mediaReplacements = <String, List<int>>{};
    final anchors = drawingDoc.rootElement
        .findElements('twoCellAnchor', namespace: _xdrNs)
        .toList();
    final anchorsToRemove = <XmlElement>[];

    for (final anchor in anchors) {
      final pic = anchor.findElements('pic', namespace: _xdrNs).firstOrNull;
      if (pic == null) continue;
      final cNvPr = pic
          .findElements('nvPicPr', namespace: _xdrNs)
          .firstOrNull
          ?.findElements('cNvPr', namespace: _xdrNs)
          .firstOrNull;
      final blipFill = pic.findElements('blipFill', namespace: _xdrNs).firstOrNull;
      final blip = blipFill?.findElements('blip', namespace: _aNs).firstOrNull;
      final rId = blip?.getAttribute('embed', namespace: _rNs);
      if (rId == null) continue;

      // 候補役割の優先順に、画像が渡されている最初の役割を採用する
      // (例: 平面図3階が無ければ立面図4→その他の順でrId3枠に入れる)。
      String? role;
      Uint8List? replacementBytes;
      for (final candidate in _rIdToRoleCandidates[rId] ?? const <String>[]) {
        final bytes = roleImages[candidate];
        if (bytes != null) {
          role = candidate;
          replacementBytes = bytes;
          break;
        }
      }
      final fileName = rIdToFileName[rId];

      if (replacementBytes == null || fileName == null) {
        // この枠に割り当てる図面が無いので、サンプル画像ごと枠を
        // 削除して空欄にする。
        anchorsToRemove.add(anchor);
        continue;
      }

      // 枠の表示サイズ(xfrmのext: cx/cy、EMU単位)に合わせて画像を加工する。
      // 以前はsrcRectで中央クロップ(cover)していたため、切り抜き範囲の端
      // (マーカー等)が欠けたり、切り抜き画像に含まれる白い余白の分だけ
      // 図面が枠の中で小さく表示されたりしていた。現在は、白い余白を
      // 切り落としてから枠のアスペクト比に白パディングする contain 方式で、
      // 切り抜いた範囲全体が欠けずに最大表示される。
      final spPr = pic.findElements('spPr', namespace: _xdrNs).firstOrNull;
      final xfrm = spPr?.findElements('xfrm', namespace: _aNs).firstOrNull;
      final ext = xfrm?.findElements('ext', namespace: _aNs).firstOrNull;
      final frameCx = double.tryParse(ext?.getAttribute('cx') ?? '');
      final frameCy = double.tryParse(ext?.getAttribute('cy') ?? '');

      var fittedBytes = replacementBytes;
      if (frameCx != null && frameCy != null && frameCx > 0 && frameCy > 0) {
        // 加工に失敗した場合(全白・デコード不可等)は元画像のまま使う。
        fittedBytes =
            await _fitImageToFrame(replacementBytes, frameCx / frameCy) ??
                replacementBytes;
        // テンプレート側のsrcRect(サンプル画像用のクロップ指定)が残っていると
        // 差し替え後の画像まで切り取られてしまうため、必ず全辺0にする。
        if (blipFill != null) {
          _applyZeroSrcRect(blipFill);
        }
      }

      // 画像本体(xl/media/imageN.png)を実際の図面画像バイト列に差し替える。
      // rIdやファイル名・拡張子はテンプレートのまま変更しない
      // (内容(PNG/JPEG問わずバイト列)だけをすり替える)。
      mediaReplacements[fileName] = fittedBytes;

      // デバッグ・保守用に枠の名前をわかりやすくしておく(任意)
      if (cNvPr != null) {
        cNvPr.setAttribute('descr', DrawingRole.labelOf(role));
      }
    }

    for (final anchor in anchorsToRemove) {
      anchor.parent?.children.remove(anchor);
    }

    return _PatchedDrawing(
      drawingXmlBytes: Uint8List.fromList(utf8.encode(drawingDoc.toXmlString())),
      drawingRelsXmlBytes: drawingRelsXmlBytes,
      mediaReplacements: mediaReplacements,
    );
  }

  /// 画像バイト列を、枠のアスペクト比([frameAspect] = 幅/高さ)に
  /// 合わせたPNGバイト列に加工して返す。
  ///
  /// 手順:
  /// 1. ほぼ白のピクセルだけの余白を上下左右から切り落とす
  ///    (数px〜1%程度の余白は残す。赤いマーカー等の非白ピクセルは残る)。
  /// 2. 切り落とし後の画像を、枠のアスペクト比の白いキャンバスの中央に
  ///    最大サイズで配置する(contain)。端が欠けることはない。
  ///
  /// 全白画像・デコード失敗・再エンコード失敗の場合は null を返し、
  /// 呼び出し側は元画像をそのまま使う。余白が無くアスペクト比もほぼ
  /// 一致する場合は、再エンコードを避けて元バイト列をそのまま返す。
  static Future<Uint8List?> _fitImageToFrame(
    Uint8List bytes,
    double frameAspect,
  ) async {
    ui.Image? image;
    ui.Image? outputImage;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final width = image.width;
      final height = image.height;
      if (width <= 0 || height <= 0) return null;

      final rgbaData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) return null;
      final rgba = rgbaData.buffer.asUint8List(
        rgbaData.offsetInBytes,
        rgbaData.lengthInBytes,
      );
      final bounds = ExcelDrawingImageFitter.findNonWhiteBounds(
        rgba: rgba,
        width: width,
        height: height,
      );
      if (bounds == null) return null; // 全白(または不正なデータ)

      final contentAspect = bounds.width / bounds.height;
      final coversWholeImage = bounds.left == 0 &&
          bounds.top == 0 &&
          bounds.right == width &&
          bounds.bottom == height;
      if (coversWholeImage && (contentAspect - frameAspect).abs() < 0.005) {
        return bytes;
      }

      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: bounds.width,
        contentHeight: bounds.height,
        frameAspect: frameAspect,
      );

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(
          0,
          0,
          layout.canvasWidth.toDouble(),
          layout.canvasHeight.toDouble(),
        ),
      );
      // パディング部分は白で埋める(Excelのシート背景と馴染ませる)。
      canvas.drawRect(
        ui.Rect.fromLTWH(
          0,
          0,
          layout.canvasWidth.toDouble(),
          layout.canvasHeight.toDouble(),
        ),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTRB(
          bounds.left.toDouble(),
          bounds.top.toDouble(),
          bounds.right.toDouble(),
          bounds.bottom.toDouble(),
        ),
        ui.Rect.fromLTWH(
          layout.destLeft,
          layout.destTop,
          layout.destWidth,
          layout.destHeight,
        ),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );

      final picture = recorder.endRecording();
      outputImage = await picture.toImage(layout.canvasWidth, layout.canvasHeight);
      final byteData = await outputImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      return byteData.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      outputImage?.dispose();
    }
  }

  /// <a:blipFill>内の<a:srcRect>要素を全辺0(クロップ無し)に作成・更新する。
  /// 既存のsrcRect要素があれば属性だけ更新し、無ければ<a:blip>の直後
  /// (<a:stretch>の前)に新規作成する。
  static void _applyZeroSrcRect(XmlElement blipFill) {
    final existing = blipFill.findElements('srcRect', namespace: _aNs).firstOrNull;
    if (existing != null) {
      existing.setAttribute('l', '0');
      existing.setAttribute('t', '0');
      existing.setAttribute('r', '0');
      existing.setAttribute('b', '0');
      return;
    }
    final blip = blipFill.findElements('blip', namespace: _aNs).firstOrNull;
    final newSrcRect = XmlElement(XmlName('srcRect', 'a'));
    newSrcRect.setAttribute('xmlns:a', _aNs);
    newSrcRect.setAttribute('l', '0');
    newSrcRect.setAttribute('t', '0');
    newSrcRect.setAttribute('r', '0');
    newSrcRect.setAttribute('b', '0');
    if (blip != null) {
      final idx = blipFill.children.indexOf(blip);
      blipFill.children.insert(idx + 1, newSrcRect);
    } else {
      blipFill.children.add(newSrcRect);
    }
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

  /// 「各所」(C列)・「是正指示事項」(E列)の文字サイズを変更し、
  /// 表紙フッターの電気メーター№・水道メーター№・検査担当者欄を
  /// セル結合して中央寄せ(水平・垂直)・16ptにする。
  /// 罫線・背景色は元のスタイルのまま、フォントサイズと配置だけを
  /// [_FontSizeStyleSizer] が用意した専用スタイルに差し替える。
  static void _applyFontSizes(XmlDocument document, _FontSizeStyleSizer sizer) {
    for (var row = 2; row <= _lastItemRow; row++) {
      sizer.applyFontSize(document, 'C$row', _placeFontSize);
      sizer.applyFontSize(document, 'E$row', _largeFontSize);
    }
    _ensureMergeCells(document, _footerMergedRanges);
    for (final range in _footerMergedRanges) {
      for (final cellRef in _cellsInRange(range)) {
        sizer.applyFontSize(document, cellRef, _footerFontSize, centered: true);
      }
    }
  }

  /// "G46:H46" のような範囲に含まれるセル参照を列挙する。
  static List<String> _cellsInRange(String range) {
    final parts = range.split(':');
    final start = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(parts[0])!;
    final end = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(parts[1])!;
    int colIndex(String col) =>
        col.codeUnits.fold(0, (acc, c) => acc * 26 + (c - 64));
    String colName(int index) {
      var name = '';
      var i = index;
      while (i > 0) {
        final rem = (i - 1) % 26;
        name = String.fromCharCode(65 + rem) + name;
        i = (i - 1) ~/ 26;
      }
      return name;
    }

    final cells = <String>[];
    for (var r = int.parse(start.group(2)!);
        r <= int.parse(end.group(2)!);
        r++) {
      for (var c = colIndex(start.group(1)!);
          c <= colIndex(end.group(1)!);
          c++) {
        cells.add('${colName(c)}$r');
      }
    }
    return cells;
  }

  /// [ranges] の結合セルが無ければ mergeCells に追加する(既存はそのまま)。
  static void _ensureMergeCells(XmlDocument document, List<String> ranges) {
    final root = document.rootElement;
    var mergeCellsEl =
        root.findElements('mergeCells', namespace: _ns).firstOrNull;
    if (mergeCellsEl == null) {
      mergeCellsEl = XmlElement(XmlName('mergeCells'));
      final sheetData =
          root.findElements('sheetData', namespace: _ns).firstOrNull;
      if (sheetData != null) {
        root.children.insert(root.children.indexOf(sheetData) + 1, mergeCellsEl);
      } else {
        root.children.add(mergeCellsEl);
      }
    }
    final existing = mergeCellsEl
        .findElements('mergeCell', namespace: _ns)
        .map((m) => m.getAttribute('ref'))
        .toSet();
    for (final range in ranges) {
      if (existing.contains(range)) continue;
      final el = XmlElement(XmlName('mergeCell'));
      el.setAttribute('ref', range);
      mergeCellsEl.children.add(el);
    }
    final count =
        mergeCellsEl.findElements('mergeCell', namespace: _ns).length;
    mergeCellsEl.setAttribute('count', '$count');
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

/// [ExcelTemplateService._buildPatchedDrawing] の戻り値。
/// 差し替え・空欄化を反映した drawing1.xml / .rels のバイト列と、
/// 差し替え対象となった画像ファイル(xl/media/imageN.png)のマップを持つ。
class _PatchedDrawing {
  final Uint8List drawingXmlBytes;
  final Uint8List drawingRelsXmlBytes;
  final Map<String, List<int>> mediaReplacements;

  const _PatchedDrawing({
    required this.drawingXmlBytes,
    required this.drawingRelsXmlBytes,
    required this.mediaReplacements,
  });
}

/// 非白ピクセルを含む範囲(右・下は排他)。[ExcelDrawingImageFitter] 用。
class NonWhiteBounds {
  final int left;
  final int top;
  final int right;
  final int bottom;
  const NonWhiteBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  int get width => right - left;
  int get height => bottom - top;
}

/// contain 配置の計算結果。キャンバス寸法と、その中での描画先矩形。
class ContainFitLayout {
  final int canvasWidth;
  final int canvasHeight;
  final double destLeft;
  final double destTop;
  final double destWidth;
  final double destHeight;
  const ContainFitLayout({
    required this.canvasWidth,
    required this.canvasHeight,
    required this.destLeft,
    required this.destTop,
    required this.destWidth,
    required this.destHeight,
  });
}

/// Excel図面枠への画像フィット計算(純粋関数)。
///
/// 切り抜き画像に含まれる白い余白を切り落とし、枠のアスペクト比に
/// 白パディングして全体を欠けずに最大表示するための計算を担う。
class ExcelDrawingImageFitter {
  /// 「ほぼ白」とみなすしきい値。R/G/Bすべてがこの値以上なら白扱い。
  /// JPEGの圧縮ノイズ程度の薄い灰色は余白として切り落とせる一方、
  /// 図面の線や赤いマーカーは非白として必ず残る。
  static const int defaultWhiteThreshold = 248;

  /// RGBAバイト列([rgba]、1ピクセル4バイト)から、非白ピクセルを含む
  /// 範囲を求める。範囲の周囲には数px〜画像寸法の1%程度の余白を残す
  /// (端の線やマーカーが窮屈にならないように)。
  ///
  /// 全白・データ長不足・寸法不正の場合は null を返す。
  /// 透明ピクセル(alphaがほぼ0)は白として扱う。
  static NonWhiteBounds? findNonWhiteBounds({
    required Uint8List rgba,
    required int width,
    required int height,
    int whiteThreshold = defaultWhiteThreshold,
  }) {
    if (width <= 0 || height <= 0) return null;
    if (rgba.length < width * height * 4) return null;

    bool isNonWhite(int x, int y) {
      final i = (y * width + x) * 4;
      final a = rgba[i + 3];
      if (a < 16) return false; // ほぼ透明 = 余白扱い
      return rgba[i] < whiteThreshold ||
          rgba[i + 1] < whiteThreshold ||
          rgba[i + 2] < whiteThreshold;
    }

    bool rowHasContent(int y) {
      for (var x = 0; x < width; x++) {
        if (isNonWhite(x, y)) return true;
      }
      return false;
    }

    bool colHasContent(int x, int top, int bottom) {
      for (var y = top; y < bottom; y++) {
        if (isNonWhite(x, y)) return true;
      }
      return false;
    }

    // 端から内側へ走査し、最初に非白ピクセルを含む行・列で止める
    // (余白部分だけを走査するので、大きな画像でも速い)。
    var top = 0;
    while (top < height && !rowHasContent(top)) {
      top++;
    }
    if (top >= height) return null; // 全白
    var bottom = height;
    while (bottom > top + 1 && !rowHasContent(bottom - 1)) {
      bottom--;
    }
    var left = 0;
    while (left < width && !colHasContent(left, top, bottom)) {
      left++;
    }
    var right = width;
    while (right > left + 1 && !colHasContent(right - 1, top, bottom)) {
      right--;
    }

    // 数px〜1%程度の余白を残す(画像の端でクランプ)。
    final margin = math.max(4, (math.max(width, height) * 0.01).round());
    return NonWhiteBounds(
      left: math.max(0, left - margin),
      top: math.max(0, top - margin),
      right: math.min(width, right + margin),
      bottom: math.min(height, bottom + margin),
    );
  }

  /// [contentWidth] x [contentHeight] の内容を、枠のアスペクト比
  /// ([frameAspect] = 幅/高さ)のキャンバス中央に、欠けずに最大サイズで
  /// 配置するレイアウトを計算する(contain)。
  ///
  /// 内容の解像度はそのまま保ち、不足する辺だけキャンバスを広げて
  /// 白パディング分とする(拡大・縮小による画質劣化を避ける)。
  static ContainFitLayout computeContainLayout({
    required int contentWidth,
    required int contentHeight,
    required double frameAspect,
  }) {
    final safeWidth = math.max(1, contentWidth);
    final safeHeight = math.max(1, contentHeight);
    final safeAspect = frameAspect > 0 ? frameAspect : safeWidth / safeHeight;
    final contentAspect = safeWidth / safeHeight;

    if (contentAspect > safeAspect) {
      // 内容の方が横長 → 上下にパディング
      final canvasHeight =
          math.max(safeHeight, (safeWidth / safeAspect).round());
      return ContainFitLayout(
        canvasWidth: safeWidth,
        canvasHeight: canvasHeight,
        destLeft: 0,
        destTop: (canvasHeight - safeHeight) / 2,
        destWidth: safeWidth.toDouble(),
        destHeight: safeHeight.toDouble(),
      );
    } else {
      // 内容の方が縦長(または同等) → 左右にパディング
      final canvasWidth =
          math.max(safeWidth, (safeHeight * safeAspect).round());
      return ContainFitLayout(
        canvasWidth: canvasWidth,
        canvasHeight: safeHeight,
        destLeft: (canvasWidth - safeWidth) / 2,
        destTop: 0,
        destWidth: safeWidth.toDouble(),
        destHeight: safeHeight.toDouble(),
      );
    }
  }
}

/// 指定セルのフォントサイズだけを変更するためのヘルパー。
///
/// Excelのセル書式(xf)は「fontId」「borderId」「配置」などをまとめて1つの
/// インデックスとして持つため、フォントサイズだけを変えたい場合でも
/// 「元のxfと同じ罫線・配置を保ったまま、fontIdだけ別サイズのフォントを指す
/// 新しいxf」を作って差し替える必要がある。
///
/// 1つのxf・フォントの組み合わせ(例: 「fontId=1を使うxf=98」を11ptに変更)は
/// 複数のセルで共有されていることが多いため、同じ (元xfIndex, 目的サイズ) の
/// 組み合わせに対しては1回だけ新しいfont/xfを作成し、以降はキャッシュを再利用する。
/// これにより styles.xml に無駄な重複エントリが増えるのを防ぐ。
class _FontSizeStyleSizer {
  final XmlDocument _stylesDoc;
  late int _fontCount;
  late int _cellXfsCount;

  // キー: "元のxfインデックス_目的のフォントサイズ" -> 新しく作成したxfインデックス
  final Map<String, int> _xfCache = {};

  static const String _ns =
      'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

  _FontSizeStyleSizer(String originalStylesXml)
      : _stylesDoc = XmlDocument.parse(originalStylesXml) {
    _fontCount = int.tryParse(_fonts.getAttribute('count') ?? '') ??
        _fonts.childElements.length;
    _cellXfsCount = int.tryParse(_cellXfs.getAttribute('count') ?? '') ??
        _cellXfs.childElements.length;
  }

  XmlElement get _fonts =>
      _stylesDoc.rootElement.findElements('fonts', namespace: _ns).first;
  XmlElement get _cellXfs =>
      _stylesDoc.rootElement.findElements('cellXfs', namespace: _ns).first;

  /// [document] 内の [cellRef] セルのフォントサイズを [fontSize] に変更する。
  /// セルが見つからない、またはs属性(スタイルインデックス)を持たない場合は何もしない。
  void applyFontSize(
    XmlDocument document,
    String cellRef,
    double fontSize, {
    bool centered = false,
  }) {
    final cellEl = ExcelTemplateService._findCell(document, cellRef);
    if (cellEl == null) return;

    final sAttr = cellEl.getAttribute('s');
    final currentXfIndex = int.tryParse(sAttr ?? '0') ?? 0;

    final newXfIndex =
        _resolveSizedXfIndex(currentXfIndex, fontSize, centered: centered);
    cellEl.setAttribute('s', '$newXfIndex');
  }

  /// 「元のxfインデックス + 目的のフォントサイズ」の組み合わせに対応する
  /// 新しいxfインデックスを返す(未作成ならこの場で作成してキャッシュする)。
  int _resolveSizedXfIndex(
    int originalXfIndex,
    double fontSize, {
    bool centered = false,
  }) {
    final cacheKey = '${originalXfIndex}_${fontSize}_$centered';
    final cached = _xfCache[cacheKey];
    if (cached != null) return cached;

    final xfs = _cellXfs.findElements('xf', namespace: _ns).toList();
    if (originalXfIndex < 0 || originalXfIndex >= xfs.length) {
      // 想定外のインデックスの場合は変更を諦め、元のインデックスをそのまま返す
      return originalXfIndex;
    }
    final originalXf = xfs[originalXfIndex];
    final originalFontId =
        int.tryParse(originalXf.getAttribute('fontId') ?? '0') ?? 0;

    final newFontId = _resolveSizedFontId(originalFontId, fontSize);

    // 元のxfを複製し、fontIdを新しいものに差し替える(罫線・背景は元のまま)
    final newXf = originalXf.copy();
    newXf.setAttribute('fontId', '$newFontId');
    newXf.setAttribute('applyFont', '1');
    if (centered) {
      newXf.setAttribute('applyAlignment', '1');
      // copy()した要素の子は名前空間が外れるため、ローカル名で探す
      var alignment = newXf.childElements
          .where((e) => e.name.local == 'alignment')
          .firstOrNull;
      if (alignment == null) {
        alignment = XmlElement(XmlName('alignment'));
        newXf.children.add(alignment);
      }
      alignment.setAttribute('horizontal', 'center');
      alignment.setAttribute('vertical', 'center');
      alignment.setAttribute('wrapText', '1');
    }

    _cellXfs.children.add(newXf);
    final newIndex = _cellXfsCount;
    _cellXfsCount++;
    _cellXfs.setAttribute('count', '$_cellXfsCount');

    _xfCache[cacheKey] = newIndex;
    return newIndex;
  }

  // キー: "元のfontId_目的のフォントサイズ" -> 新しく作成したfontId
  final Map<String, int> _fontCache = {};

  /// 「元のfontId + 目的のフォントサイズ」の組み合わせに対応する
  /// 新しいfontIdを返す(未作成ならこの場で作成してキャッシュする)。
  int _resolveSizedFontId(int originalFontId, double fontSize) {
    final cacheKey = '${originalFontId}_$fontSize';
    final cached = _fontCache[cacheKey];
    if (cached != null) return cached;

    final fonts = _fonts.findElements('font', namespace: _ns).toList();
    final XmlElement originalFont = (originalFontId >= 0 && originalFontId < fonts.length)
        ? fonts[originalFontId]
        : fonts.first;

    final newFont = originalFont.copy();
    final sizeStr = fontSize == fontSize.roundToDouble()
        ? '${fontSize.toInt()}'
        : '$fontSize';
    // copy()した要素の子は名前空間が外れるため、ローカル名で探す
    final existingSz =
        newFont.childElements.where((e) => e.name.local == 'sz').firstOrNull;
    if (existingSz != null) {
      existingSz.setAttribute('val', sizeStr);
    } else {
      final szEl = XmlElement(XmlName('sz'));
      szEl.setAttribute('val', sizeStr);
      newFont.children.add(szEl);
    }

    _fonts.children.add(newFont);
    final newId = _fontCount;
    _fontCount++;
    _fonts.setAttribute('count', '$_fontCount');

    _fontCache[cacheKey] = newId;
    return newId;
  }

  /// 変更を反映したstyles.xmlの文字列を返す
  String buildModifiedStylesXml() => _stylesDoc.toXmlString();
}
