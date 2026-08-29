import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:share_plus/share_plus.dart';

import '../models/inspection_project.dart';
import '../models/drawing_pdf.dart';
import 'excel_template_service.dart';
import 'web_download.dart';

/// Excel生成・共有をまとめるサービス
///
/// Web・Androidの両方で確実に動作させるため、アプリ内のファイルシステムには
/// 一切保存せず、生成したバイト列を直接扱う。
/// (path_provider は Web 版の実装が存在しないため、getApplicationDocumentsDirectory()
/// を経由するファイル保存はWebプレビューで必ず失敗し、「書き出しエラー」の原因になっていた)
///
/// Web環境では navigator.share() がサンドボックス(iframe)のPermissions Policyに
/// よって使用を拒否されることがあり、その場合share_plusのフォールバック処理を
/// 経由せずに例外がそのまま伝播してしまう。そのためWebでは常に
/// Blobダウンロード(downloadBytes)を直接使い、Android等のネイティブ環境でのみ
/// share_plusの共有シートを使う。
class ExportService {
  static const String _xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// プロジェクトの内容をExcel(xlsx)のバイト列に変換する
  static Future<Uint8List> exportToXlsxBytes(InspectionProject project) {
    return ExcelTemplateService.buildXlsx(
      cover: project.cover,
      items: project.items,
    );
  }

  static String _xlsxFileName(InspectionProject project) {
    final safeTitle = _sanitizeFileName(
      project.cover.constructionName.isNotEmpty
          ? project.cover.constructionName
          : project.title,
    );
    return '$safeTitle.xlsx';
  }

  /// Excelファイルを書き出す。
  /// Webではブラウザのダウンロードとして保存し、Android等ではOSの共有シートを開く。
  static Future<void> shareXlsx(InspectionProject project) async {
    final bytes = await exportToXlsxBytes(project);
    final fileName = _xlsxFileName(project);

    if (kIsWeb) {
      downloadBytes(bytes, fileName, _xlsxMimeType);
      return;
    }

    final xFile = XFile.fromData(
      bytes,
      name: fileName,
      mimeType: _xlsxMimeType,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [xFile],
        fileNameOverrides: [fileName],
        text: '点検リスト: ${project.cover.constructionName}',
      ),
    );
  }

  /// Excel + 添付PDF図面をまとめて書き出す。
  /// Webでは各ファイルを順にダウンロードし、Android等ではOSの共有シートを開く。
  static Future<void> shareXlsxWithPdfs(
    InspectionProject project,
    List<DrawingPdf> pdfs,
  ) async {
    final bytes = await exportToXlsxBytes(project);
    final xlsxName = _xlsxFileName(project);

    if (kIsWeb) {
      downloadBytes(bytes, xlsxName, _xlsxMimeType);
      for (final pdf in pdfs) {
        if (pdf.bytes.isEmpty) continue;
        downloadBytes(pdf.bytes, pdf.fileName, 'application/pdf');
      }
      return;
    }

    final files = <XFile>[
      XFile.fromData(bytes, name: xlsxName, mimeType: _xlsxMimeType),
    ];
    final fileNames = <String>[xlsxName];

    for (final pdf in pdfs) {
      if (pdf.bytes.isEmpty) continue;
      files.add(XFile.fromData(
        pdf.bytes,
        name: pdf.fileName,
        mimeType: 'application/pdf',
      ));
      fileNames.add(pdf.fileName);
    }

    await SharePlus.instance.share(
      ShareParams(
        files: files,
        fileNameOverrides: fileNames,
        text: '点検リスト・図面一式: ${project.cover.constructionName}',
      ),
    );
  }

  static String _sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('\n', ' ')
        .trim();
    return cleaned.isEmpty ? '点検リスト' : cleaned;
  }
}
