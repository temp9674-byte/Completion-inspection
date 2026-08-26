import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/drawing_pdf.dart';

/// PDF図面の選択・保存・削除を扱うサービス
class PdfService {
  static const _uuid = Uuid();

  /// 複数のPDFファイルを選択し、アプリの保存領域にコピーして
  /// DrawingPdf のリストとして返す
  static Future<List<DrawingPdf>> pickAndSavePdfs() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: true,
      withData: true,
    );

    if (result == null || result.files.isEmpty) return [];

    final appDir = await getApplicationDocumentsDirectory();
    final pdfDir = Directory('${appDir.path}/drawings');
    if (!await pdfDir.exists()) {
      await pdfDir.create(recursive: true);
    }

    final List<DrawingPdf> saved = [];
    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null) continue;
      final id = _uuid.v4();
      final safeName = file.name;
      final destPath = '${pdfDir.path}/${id}_$safeName';
      final destFile = File(destPath);
      await destFile.writeAsBytes(bytes);

      saved.add(DrawingPdf(
        id: id,
        fileName: safeName,
        filePath: destPath,
        addedAt: DateTime.now(),
      ));
    }
    return saved;
  }

  static Future<void> deleteFile(String filePath) async {
    final f = File(filePath);
    if (await f.exists()) {
      await f.delete();
    }
  }
}
