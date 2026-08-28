import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';

import '../models/drawing_pdf.dart';

/// PDF図面の選択を扱うサービス
///
/// Web・Androidの両方で確実に動作させるため、ファイルシステムへの保存は行わず、
/// file_picker が返すバイト列(bytes)をそのまま DrawingPdf として保持する。
/// (path_provider は Web 版の実装が存在しないため、getApplicationDocumentsDirectory()
/// を経由するファイル保存はWebプレビューで必ず失敗する)
class PdfService {
  static const _uuid = Uuid();

  /// 1ファイルあたりの推奨上限(50MB)。file_pickerでメモリに読み込む方式のため、
  /// 大きすぎるファイルはブラウザ/端末のメモリを圧迫する可能性がある。
  static const int recommendedMaxFileSizeBytes = 50 * 1024 * 1024;

  /// 複数のPDFファイルを選択し、DrawingPdf のリストとして返す。
  /// 戻り値の2番目の要素には、サイズ上限を超えたためスキップされたファイル名が入る。
  static Future<PdfPickResult> pickPdfs() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: true,
      withData: true, // Web/モバイル問わずbytesをメモリに読み込む(ファイルパス非依存)
    );

    if (result == null || result.files.isEmpty) {
      return PdfPickResult(pdfs: [], skippedTooLarge: []);
    }

    final List<DrawingPdf> picked = [];
    final List<String> skipped = [];

    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) continue;

      if (bytes.length > recommendedMaxFileSizeBytes) {
        skipped.add(file.name);
        continue;
      }

      picked.add(DrawingPdf(
        id: _uuid.v4(),
        fileName: file.name,
        bytes: bytes,
        addedAt: DateTime.now(),
      ));
    }

    return PdfPickResult(pdfs: picked, skippedTooLarge: skipped);
  }
}

/// PDF選択結果(取り込めたPDFと、サイズ上限超えでスキップしたファイル名)
class PdfPickResult {
  final List<DrawingPdf> pdfs;
  final List<String> skippedTooLarge;
  PdfPickResult({required this.pdfs, required this.skippedTooLarge});
}
