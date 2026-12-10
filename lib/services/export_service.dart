import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:share_plus/share_plus.dart';

import '../models/inspection_project.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import 'drawing_export_builder.dart';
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

  /// プロジェクトの内容をExcel(xlsx)のバイト列に変換する。
  /// [drawings] と [markersForPdf] を渡すと、各図面の役割タグ(DrawingPdf.role)
  /// に応じてテンプレートのサンプル図面画像を実際の図面に差し替える
  /// (マーカー・メーター情報も焼き込んだ状態で差し込まれる)。
  /// 省略した場合は従来通りテンプレートのサンプル画像の枠を空欄にする。
  static Future<Uint8List> exportToXlsxBytes(
    InspectionProject project, {
    List<DrawingPdf>? drawings,
    List<PdfMarker> Function(String pdfId)? markersForPdf,
  }) async {
    Map<String, Uint8List>? drawingImagesByRole;
    if (drawings != null && drawings.isNotEmpty && markersForPdf != null) {
      drawingImagesByRole = await DrawingExportBuilder.buildRoleImageMap(
        drawings,
        markersForPdf,
        cover: project.cover,
      );
    }
    return ExcelTemplateService.buildXlsx(
      cover: project.cover,
      items: project.items,
      drawingImagesByRole: drawingImagesByRole,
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
  /// [drawings]/[markersForPdf] を渡すと図面の自動差し替えが行われる(exportToXlsxBytes参照)。
  static Future<void> shareXlsx(
    InspectionProject project, {
    List<DrawingPdf>? drawings,
    List<PdfMarker> Function(String pdfId)? markersForPdf,
  }) async {
    final bytes = await exportToXlsxBytes(
      project,
      drawings: drawings,
      markersForPdf: markersForPdf,
    );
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
  ///
  /// 【重要】Webでは複数ファイルを連続して downloadBytes() すると、ブラウザの
  /// 「連続ダウンロードのブロック」機能によって2つ目以降のダウンロードが
  /// サイレントに無視されてしまうことがあり、これが「図面がダウンロードできない」
  /// 不具合の原因だった。これを避けるため、Webでは全ファイルを1つのZIPに
  /// まとめて単一のダウンロードとして書き出す。
  static Future<void> shareXlsxWithPdfs(
    InspectionProject project,
    List<DrawingPdf> pdfs, {
    List<PdfMarker> Function(String pdfId)? markersForPdf,
  }) async {
    final bytes = await exportToXlsxBytes(
      project,
      drawings: pdfs,
      markersForPdf: markersForPdf,
    );
    final xlsxName = _xlsxFileName(project);

    if (kIsWeb) {
      final zipBytes = _buildZip(
        entries: [
          _ZipEntryData(name: xlsxName, bytes: bytes),
          ...pdfs
              .where((p) => p.bytes.isNotEmpty)
              .map((p) => _ZipEntryData(name: p.fileName, bytes: p.bytes)),
        ],
      );
      final safeTitle = _sanitizeFileName(
        project.cover.constructionName.isNotEmpty
            ? project.cover.constructionName
            : project.title,
      );
      downloadBytes(zipBytes, '$safeTitle.zip', 'application/zip');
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
        mimeType: pdf.mimeType,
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

  /// 図面・写真のみをまとめて書き出す(Excelを含めない)。
  /// Webでは1つのZIPファイルとしてダウンロードし、Android等では
  /// OSの共有シートで複数ファイルをまとめて共有する。
  static Future<void> shareDrawingsOnly(
    InspectionProject project,
    List<DrawingPdf> pdfs,
  ) async {
    final validPdfs = pdfs.where((p) => p.bytes.isNotEmpty).toList();
    if (validPdfs.isEmpty) return;

    if (kIsWeb) {
      final zipBytes = _buildZip(
        entries: validPdfs
            .map((p) => _ZipEntryData(name: p.fileName, bytes: p.bytes))
            .toList(),
      );
      final safeTitle = _sanitizeFileName(
        project.cover.constructionName.isNotEmpty
            ? project.cover.constructionName
            : project.title,
      );
      downloadBytes(zipBytes, '${safeTitle}_図面写真.zip', 'application/zip');
      return;
    }

    final files = validPdfs
        .map((p) => XFile.fromData(p.bytes, name: p.fileName, mimeType: p.mimeType))
        .toList();
    final fileNames = validPdfs.map((p) => p.fileName).toList();

    await SharePlus.instance.share(
      ShareParams(
        files: files,
        fileNameOverrides: fileNames,
        text: '図面・写真: ${project.cover.constructionName}',
      ),
    );
  }

  /// 複数バイト列を1つのZIPアーカイブにまとめる
  static Uint8List _buildZip({required List<_ZipEntryData> entries}) {
    final archive = Archive();
    final usedNames = <String>{};
    for (final entry in entries) {
      var name = entry.name;
      var counter = 1;
      while (usedNames.contains(name)) {
        final dot = entry.name.lastIndexOf('.');
        if (dot > 0) {
          name = '${entry.name.substring(0, dot)}_$counter${entry.name.substring(dot)}';
        } else {
          name = '${entry.name}_$counter';
        }
        counter++;
      }
      usedNames.add(name);
      archive.addFile(ArchiveFile(name, entry.bytes.length, entry.bytes));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static String _sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('\n', ' ')
        .trim();
    return cleaned.isEmpty ? '点検リスト' : cleaned;
  }
}

/// ZIP化するファイルのバイト列とファイル名の組
class _ZipEntryData {
  final String name;
  final Uint8List bytes;
  const _ZipEntryData({required this.name, required this.bytes});
}
