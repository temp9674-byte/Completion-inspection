import 'dart:typed_data';
import 'package:pdfx/pdfx.dart';

/// PDFファイルを画面表示・書き出し用に画像レンダリングする共通サービス。
class PdfRenderService {
  /// PDFバイト列から、各ページをPNG画像としてレンダリングした結果を返す。
  ///
  /// 【重要】Web版ではpdf.jsがArrayBufferの所有権を移動(transfer)させ、
  /// 渡した元データを空にしてしまう仕様がある。呼び出し元の保存データが
  /// 空になってしまわないよう、常にコピーを渡して元データを保護する。
  static Future<List<RenderedPdfPage>> renderAllPages(
    Uint8List pdfBytes, {
    double targetLongSide = 1600.0,
  }) async {
    if (pdfBytes.isEmpty) {
      throw Exception('PDFデータが空です');
    }
    final doc = await PdfDocument.openData(Uint8List.fromList(pdfBytes));
    final results = <RenderedPdfPage>[];
    try {
      for (int i = 1; i <= doc.pagesCount; i++) {
        final page = await doc.getPage(i);
        final scale = targetLongSide / (page.width > page.height ? page.width : page.height);
        final renderWidth = page.width * scale;
        final renderHeight = page.height * scale;
        final image = await page.render(
          width: renderWidth,
          height: renderHeight,
          format: PdfPageImageFormat.png,
        );
        await page.close();
        if (image != null) {
          results.add(RenderedPdfPage(pageNumber: i, bytes: image.bytes));
        }
      }
    } finally {
      await doc.close();
    }
    return results;
  }
}

/// レンダリング済みの1ページ分の画像情報
class RenderedPdfPage {
  final int pageNumber;
  final Uint8List bytes;
  const RenderedPdfPage({required this.pageNumber, required this.bytes});
}
