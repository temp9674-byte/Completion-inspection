import 'dart:typed_data';

import '../models/cover_info.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import 'marker_burn_service.dart';
import 'pdf_render_service.dart';

/// 図面(PDF)・写真にマーカー・水道電気メーター№情報を焼き込んだ
/// 「書き出し用」のバイト列を生成するヘルパー。
///
/// - PDFの場合: 各ページを画像としてレンダリング → マーカー・メーター情報を
///   焼き込み → 1ページ1画像のPDFとして再構成する(元のPDFのベクター文字
///   情報は失われるが、マーカーを含めた見た目をそのまま保持できる)。
/// - 写真の場合: 画像にマーカー・メーター情報を焼き込んだPNGに差し替える。
/// - マーカーもメーター情報の表示設定も無い場合は、元のバイト列をそのまま
///   使う(無駄な再エンコードを避ける)。
class DrawingExportBuilder {
  /// 書き出し(Excel・PDF)用にPDFページをレンダリングする際の解像度(長辺px)。
  /// 画面プレビュー表示用(drawings_screen.dartの_renderPage、1600px)よりも
  /// 高い値にすることで、印刷・拡大閲覧した際に図面の文字や線がぼやけにくく
  /// なるようにする。値を上げすぎるとレンダリング時間・メモリ使用量・
  /// 書き出しファイルサイズが増えるため、実用的なバランスとして設定する。
  static const double exportTargetLongSide = 2400.0;

  /// 指定した図面(PDF/写真)について、マーカー・メーター情報付きの
  /// 書き出し用DrawingPdfを作る。
  /// [markersForPdf] は対象PDFIDに紐づくマーカー一覧を返す関数。
  /// [cover] は表紙情報(水道・電気メーター№の値の取得元)。null の場合は
  /// メーター情報の焼き込みを行わない。
  static Future<DrawingPdf> buildExportableDrawing(
    DrawingPdf original,
    List<PdfMarker> Function(String pdfId) markersForPdf, {
    CoverInfo? cover,
  }) async {
    final markers = markersForPdf(original.id);
    final needsMeterInfo = cover != null && original.hasMeterInfoPosition;

    if (markers.isEmpty && !needsMeterInfo) {
      return original;
    }
    if (original.bytes.isEmpty) {
      return original;
    }

    if (original.isImage) {
      // 写真は常にページ1扱い。meterInfoPage も 1 のはずだが、念のため確認する。
      final meterSpec = needsMeterInfo && original.meterInfoPage == 1
          ? MeterInfoBurnSpec(
              dx: original.meterInfoDx!,
              dy: original.meterInfoDy!,
              waterMeterNo: cover.waterMeterNo,
              electricMeterNo: cover.electricMeterNo,
            )
          : null;
      final burned = await MarkerBurnService.burnMarkersOnImage(
        imageBytes: original.bytes,
        markers: markers,
        meterInfo: meterSpec,
      );
      return DrawingPdf(
        id: original.id,
        fileName: original.fileName,
        bytes: burned,
        addedAt: original.addedAt,
        mimeType: 'image/png',
        role: original.role,
      );
    }

    // PDFの場合: 各ページをレンダリング→マーカー・メーター情報焼き込み→画像PDFとして再構成
    // (書き出し用は画面プレビューより高解像度でレンダリングする)
    final pages = await PdfRenderService.renderAllPages(
      original.bytes,
      targetLongSide: exportTargetLongSide,
    );
    final burnedPages = <Uint8List>[];
    for (final page in pages) {
      final pageMarkers = markers.where((m) => m.pageNumber == page.pageNumber).toList();
      final meterSpec = needsMeterInfo && original.meterInfoPage == page.pageNumber
          ? MeterInfoBurnSpec(
              dx: original.meterInfoDx!,
              dy: original.meterInfoDy!,
              waterMeterNo: cover.waterMeterNo,
              electricMeterNo: cover.electricMeterNo,
            )
          : null;
      if (pageMarkers.isEmpty && meterSpec == null) {
        burnedPages.add(page.bytes);
      } else {
        final burned = await MarkerBurnService.burnMarkersOnImage(
          imageBytes: page.bytes,
          markers: pageMarkers,
          meterInfo: meterSpec,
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
      role: original.role,
    );
  }

  /// 複数の図面について、マーカー・メーター情報付きの書き出し用DrawingPdfリストを作る。
  static Future<List<DrawingPdf>> buildAll(
    List<DrawingPdf> originals,
    List<PdfMarker> Function(String pdfId) markersForPdf, {
    CoverInfo? cover,
  }) async {
    final result = <DrawingPdf>[];
    for (final d in originals) {
      result.add(await buildExportableDrawing(d, markersForPdf, cover: cover));
    }
    return result;
  }

  /// Excel出力(ExcelTemplateService.buildXlsx の drawingImagesByRole)に渡すための
  /// 「役割タグ → 代表1枚の画像バイト列(PNG)」マップを作る。
  ///
  /// - 写真(isImage)の場合: マーカー等を焼き込んだ画像そのものを使う。
  /// - PDFの場合: マーカー等を焼き込んだ後、1ページ目をPNGとして使う
  ///   (Excelの画像枠には1枚しか配置できないため)。
  /// - 同じ役割タグの図面が複数ある場合は、[original.id]の取り込み順の先勝ちとし、
  ///   以降の重複は無視する(書き出し画面での手動割り当てで一意性を担保する想定)。
  /// - role が未設定(null)の図面は対象外(Excel差し込みには使われない)。
  static Future<Map<String, Uint8List>> buildRoleImageMap(
    List<DrawingPdf> originals,
    List<PdfMarker> Function(String pdfId) markersForPdf, {
    CoverInfo? cover,
  }) async {
    final result = <String, Uint8List>{};
    for (final original in originals) {
      final role = original.role;
      if (role == null || result.containsKey(role)) continue;
      if (original.bytes.isEmpty) continue;

      final markers = markersForPdf(original.id);
      final needsMeterInfo = cover != null && original.hasMeterInfoPosition;

      if (original.isImage) {
        final meterSpec = needsMeterInfo && original.meterInfoPage == 1
            ? MeterInfoBurnSpec(
                dx: original.meterInfoDx!,
                dy: original.meterInfoDy!,
                waterMeterNo: cover.waterMeterNo,
                electricMeterNo: cover.electricMeterNo,
              )
            : null;
        final burned = await MarkerBurnService.burnMarkersOnImage(
          imageBytes: original.bytes,
          markers: markers,
          meterInfo: meterSpec,
        );
        result[role] = burned;
      } else {
        // PDFの場合は1ページ目だけをレンダリングして使う(Excel側は1枠1画像のため)。
        // (書き出し用は画面プレビューより高解像度でレンダリングする)
        final pages = await PdfRenderService.renderAllPages(
          original.bytes,
          targetLongSide: exportTargetLongSide,
        );
        if (pages.isEmpty) continue;
        final firstPage = pages.first;
        final pageMarkers =
            markers.where((m) => m.pageNumber == firstPage.pageNumber).toList();
        final meterSpec =
            needsMeterInfo && original.meterInfoPage == firstPage.pageNumber
                ? MeterInfoBurnSpec(
                    dx: original.meterInfoDx!,
                    dy: original.meterInfoDy!,
                    waterMeterNo: cover.waterMeterNo,
                    electricMeterNo: cover.electricMeterNo,
                  )
                : null;
        if (pageMarkers.isEmpty && meterSpec == null) {
          result[role] = firstPage.bytes;
        } else {
          final burned = await MarkerBurnService.burnMarkersOnImage(
            imageBytes: firstPage.bytes,
            markers: pageMarkers,
            meterInfo: meterSpec,
          );
          result[role] = burned;
        }
      }
    }
    return result;
  }
}
