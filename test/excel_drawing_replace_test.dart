import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:site_inspector/services/excel_template_service.dart';
import 'package:site_inspector/models/cover_info.dart';
import 'package:site_inspector/models/inspection_item.dart';
import 'package:site_inspector/models/drawing_pdf.dart';

Future<Uint8List> _createSolidPng({required int width, required int height, required int colorArgb}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = ui.Color(colorArgb),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('役割タグに対応する画像がxl/mediaに差し替えられる', () async {
    final cover = CoverInfo(constructionName: '図面差し替えテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final floor1Image = await _createSolidPng(width: 800, height: 600, colorArgb: 0xFFFF0000);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.floor1: floor1Image,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );

    // rId1(floor1相当の枠)が残っていること
    expect(drawingXml.contains('r:embed="rId1"'), true);

    // image1.png の中身が、元のサンプル画像ではなく差し替えた画像(floor1Image)
    // になっていること
    final image1 = archive.files.firstWhere((f) => f.name == 'xl/media/image1.png').content as List<int>;
    expect(Uint8List.fromList(image1), floor1Image);

    // 役割を割り当てなかった枠(rId2〜rId8)は全て削除されていること
    for (var i = 2; i <= 8; i++) {
      expect(drawingXml.contains('r:embed="rId$i"'), false, reason: 'rId$i should be removed');
    }
  });

  test('アスペクト比が合わない画像はsrcRectでクロップされ、引き伸ばされない', () async {
    final cover = CoverInfo(constructionName: 'クロップテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    // frame1 の cx/cy は 3581400 x 2781300 (aspect ~1.288)。
    // 明らかに異なる正方形画像(aspect 1.0)を渡してクロップを強制する。
    final squareImage = await _createSolidPng(width: 1000, height: 1000, colorArgb: 0xFF00FF00);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.floor1: squareImage,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );

    // frame1(横長)に正方形画像を入れると縦方向(上下)がクロップされる
    final srcRectMatch = RegExp(r'<a:srcRect\b[^>]*/>').firstMatch(drawingXml);
    expect(srcRectMatch, isNotNull);
    final srcRectTag = srcRectMatch!.group(0)!;
    final tMatch = RegExp(r't="(\d+)"').firstMatch(srcRectTag);
    final bMatch = RegExp(r'b="(\d+)"').firstMatch(srcRectTag);
    expect(tMatch, isNotNull);
    expect(bMatch, isNotNull);
    final t = int.parse(tMatch!.group(1)!);
    final b = int.parse(bMatch!.group(1)!);
    expect(t, greaterThan(0));
    expect(b, greaterThan(0));
  });

  test('何も渡さない場合は全ての画像枠が空欄(削除)になる(既存動作の確認)', () async {
    final cover = CoverInfo(constructionName: '空欄テスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final bytes = await ExcelTemplateService.buildXlsx(cover: cover, items: items);
    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );
    for (var i = 1; i <= 8; i++) {
      expect(drawingXml.contains('r:embed="rId$i"'), false);
    }
  });

  test('51件超過の追加シートにも、1枚目と同じ差し替え済み図面が反映される', () async {
    final cover = CoverInfo(constructionName: '追加シート図面反映テスト');
    final items = List.generate(60, (i) => InspectionItem(no: i + 1));

    final floor1Image = await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF0000FF);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.floor1: floor1Image,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final extDrawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing_ext1.xml').content as List<int>,
    );
    expect(extDrawingXml.contains('r:embed="rId1"'), true);
    for (var i = 2; i <= 8; i++) {
      expect(extDrawingXml.contains('r:embed="rId$i"'), false);
    }
  });

  test('平面図3階が無い場合は立面図4がrId3枠に入る(フォールバック)', () async {
    final cover = CoverInfo(constructionName: 'フォールバックテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final elevation4Image =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF0000FF);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.elevation4: elevation4Image,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );
    expect(drawingXml.contains('r:embed="rId3"'), true);
    final image3 = archive.files.firstWhere((f) => f.name == 'xl/media/image3.png').content as List<int>;
    expect(Uint8List.fromList(image3), elevation4Image);
  });

  test('平面図3階も立面図4も無い場合はその他がrId3枠に入る(フォールバック)', () async {
    final cover = CoverInfo(constructionName: 'フォールバックテスト2');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final otherImage =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF00FF00);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.other: otherImage,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );
    expect(drawingXml.contains('r:embed="rId3"'), true);
    final image3 = archive.files.firstWhere((f) => f.name == 'xl/media/image3.png').content as List<int>;
    expect(Uint8List.fromList(image3), otherImage);
  });

  test('平面図3階がある場合は立面図4より平面図3階が優先される', () async {
    final cover = CoverInfo(constructionName: '優先順位テスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final floor3Image =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFFFF0000);
    final elevation4Image =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF0000FF);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.floor3: floor3Image,
        DrawingRole.elevation4: elevation4Image,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final image3 = archive.files.firstWhere((f) => f.name == 'xl/media/image3.png').content as List<int>;
    expect(Uint8List.fromList(image3), floor3Image);
  });

  test('立面図2はrId6、基礎伏図はrId7、立面図3はrId8の枠に入る', () async {
    final cover = CoverInfo(constructionName: '枠割り当てテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    final elevation2Image =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFFFF0000);
    final foundationImage =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF00FF00);
    final elevation3Image =
        await _createSolidPng(width: 800, height: 600, colorArgb: 0xFF0000FF);

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.elevation2: elevation2Image,
        DrawingRole.foundation: foundationImage,
        DrawingRole.elevation3: elevation3Image,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final drawingXml = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'xl/drawings/drawing1.xml').content as List<int>,
    );
    expect(drawingXml.contains('r:embed="rId6"'), true);
    expect(drawingXml.contains('r:embed="rId7"'), true);
    expect(drawingXml.contains('r:embed="rId8"'), true);

    Uint8List media(String name) => Uint8List.fromList(
          archive.files.firstWhere((f) => f.name == name).content as List<int>,
        );
    expect(media('xl/media/image6.png'), elevation2Image);
    expect(media('xl/media/image7.png'), foundationImage);
    expect(media('xl/media/image8.png'), elevation3Image);
  });
}
