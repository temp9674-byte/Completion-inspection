import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/inspection_project.dart';
import '../models/drawing_pdf.dart';
import 'excel_template_service.dart';

/// Excel生成・保存・共有をまとめるサービス
class ExportService {
  /// プロジェクトの内容をExcel(xlsx)に変換し、アプリ内に保存してパスを返す
  static Future<String> exportToXlsxFile(InspectionProject project) async {
    final bytes = await ExcelTemplateService.buildXlsx(
      cover: project.cover,
      items: project.items,
    );

    final appDir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${appDir.path}/exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }

    final safeTitle = _sanitizeFileName(
      project.cover.constructionName.isNotEmpty
          ? project.cover.constructionName
          : project.title,
    );
    final path = '${exportDir.path}/$safeTitle.xlsx';
    final file = File(path);
    await file.writeAsBytes(bytes);
    return path;
  }

  static Future<Uint8List> exportToXlsxBytes(InspectionProject project) {
    return ExcelTemplateService.buildXlsx(
      cover: project.cover,
      items: project.items,
    );
  }

  /// Excelファイルを共有(端末の共有シート経由でLINE/メール/保存等)
  static Future<void> shareXlsx(InspectionProject project) async {
    final path = await exportToXlsxFile(project);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: '点検リスト: ${project.cover.constructionName}',
      ),
    );
  }

  /// Excel + 添付PDF図面をまとめて共有
  static Future<void> shareXlsxWithPdfs(
    InspectionProject project,
    List<DrawingPdf> pdfs,
  ) async {
    final xlsxPath = await exportToXlsxFile(project);
    final files = <XFile>[XFile(xlsxPath)];
    for (final pdf in pdfs) {
      final f = File(pdf.filePath);
      if (await f.exists()) {
        files.add(XFile(pdf.filePath));
      }
    }
    await SharePlus.instance.share(
      ShareParams(
        files: files,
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
