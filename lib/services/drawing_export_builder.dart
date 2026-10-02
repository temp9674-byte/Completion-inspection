import 'dart:typed_data';

import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import 'marker_burn_service.dart';
import 'pdf_render_service.dart';

/// 図面(PDF)・写真にマーカーを焼き込んだ「書き出し用」のバイト列を
/// 生成するヘルパー。
///
/// - PDFの場合: 各ページを画像としてレンダリング → マーカーを焼き込み
///   → 1ページ1画像のPDFとして再構成する(元のPDFのベクター文字情報は
///   失われるが、マーカーを含めた見た目をそのまま保持できる)。
/// - 写真の場合: 画像にマーカーを焼き込んだPNGに差し替える。
/// - マーカーが1つも配置されていない場合は、元のバイト列をそのまま使う
///   (無駄な再エンコードを避ける)。
class DrawingExportBuilder {
  /// 指定した図面(PDF/写真)について、マーカー付きの書き出し用DrawingPdfを作る。
  /// [markersForPdf] は対象PDFIDに紐づくマーカー一覧を返す関数。
  static Future<DrawingPdf> buildExportableDrawing(
    DrawingPdf original,
    List<PdfMarker> Function(String pdfId) markersForPdf,
  ) async {
    final markers = markersForPdf(original.id);
    if (markers.isEmpty || original.bytes.isEmpty) {
      return original;
    }

    if (original.isImage) {
      final burned = await MarkerBurnService.burnMarkersOnImage(
        imageBytes: original.bytes,
        markers: markers,
      );
      return DrawingPdf(
        id: original.id,
        fileName: original.fileName,
        bytes: burned,
        addedAt: original.addedAt,
        mimeType: 'image/png',
      );
    }

    // PDFの場合: 各ページをレンダリング→マーカー焼き込み→画像PDFとして再構成
    final pages = await PdfRenderService.renderAllPages(original.bytes);
    final burnedPages = <Uint8List>[];
    for (final page in pages) {
      final pageMarkers = markers.where((m) => m.pageNumber == page.pageNumber).toList();
      if (pageMarkers.isEmpty) {
        burnedPages.add(page.bytes);
      } else {
        final burned = await MarkerBurnService.burnMarkersOnImage(
          imageBytes: page.bytes,
          markers: pageMarkers,
        );
        burnedPages.add(burned);
      }
    }
    final newPdfBytes = await MarkerBurnService.buildPdfFromImages(burnedPages);
    return DrawingPdf(
      id: original.id,
      fileName: original.fileName,
      bytes: newPdfBytes,
      addedAt: original.addedAt,
      mimeType: 'application/pdf',
    );
  }

  /// 複数の図面について、マーカー付きの書き出し用DrawingPdfリストを作る。
  static Future<List<DrawingPdf>> buildAll(
    List<DrawingPdf> originals,
    List<PdfMarker> Function(String pdfId) markersForPdf,
  ) async {
    final result = <DrawingPdf>[];
    for (final d in originals) {
      result.add(await buildExportableDrawing(d, markersForPdf));
    }
    return result;
  }
}
