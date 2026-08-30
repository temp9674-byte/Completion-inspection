import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../models/drawing_pdf.dart';

/// PDF図面・写真の選択を扱うサービス
///
/// Web・Androidの両方で確実に動作させるため、ファイルシステムへの保存は行わず、
/// file_picker/image_picker が返すバイト列(bytes)をそのまま DrawingPdf として保持する。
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
        mimeType: 'application/pdf',
      ));
    }

    return PdfPickResult(pdfs: picked, skippedTooLarge: skipped);
  }

  /// カメラで写真を1枚撮影し、DrawingPdf として返す(取り消し時はnull)。
  static Future<PdfPickResult> takePhoto() async {
    final picker = ImagePicker();
    final XFile? photo = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 90, // ファイルサイズを抑えつつ十分な精細さを保つ
    );
    return _toPickResult(photo == null ? [] : [photo]);
  }

  /// ギャラリー(端末の写真アルバム)から画像を複数選択し、DrawingPdf のリストとして返す。
  static Future<PdfPickResult> pickPhotosFromGallery() async {
    final picker = ImagePicker();
    final List<XFile> photos = await picker.pickMultiImage(imageQuality: 90);
    return _toPickResult(photos);
  }

  static Future<PdfPickResult> _toPickResult(List<XFile> files) async {
    final List<DrawingPdf> picked = [];
    final List<String> skipped = [];

    for (final file in files) {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;

      if (bytes.length > recommendedMaxFileSizeBytes) {
        skipped.add(file.name);
        continue;
      }

      picked.add(DrawingPdf(
        id: _uuid.v4(),
        fileName: file.name,
        bytes: bytes,
        addedAt: DateTime.now(),
        mimeType: file.mimeType ?? _guessImageMimeType(file.name),
      ));
    }

    return PdfPickResult(pdfs: picked, skippedTooLarge: skipped);
  }

  static String _guessImageMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
    return 'image/jpeg';
  }
}

/// ファイル選択結果(取り込めたファイルと、サイズ上限超えでスキップしたファイル名)
class PdfPickResult {
  final List<DrawingPdf> pdfs;
  final List<String> skippedTooLarge;
  PdfPickResult({required this.pdfs, required this.skippedTooLarge});
}
