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

/// 画像バイト列をデコードして (幅, 高さ) を返す。
Future<(int, int)> _decodeSize(List<int> bytes) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  final frame = await codec.getNextFrame();
  final size = (frame.image.width, frame.image.height);
  frame.image.dispose();
  return size;
}

/// 画像の中心ピクセルのARGB値を返す。
Future<int> _centerPixelArgb(List<int> bytes) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final rgba = byteData!.buffer.asUint8List();
  final i = ((image.height ~/ 2) * image.width + (image.width ~/ 2)) * 4;
  final argb = (rgba[i + 3] << 24) | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
  image.dispose();
  return argb;
}

/// 白背景に色付き矩形を置いたPNGを作る(切り抜き画像の白余白を再現)。
Future<Uint8List> _createPngWithWhiteMargin({
  required int width,
  required int height,
  required int rectLeft,
  required int rectTop,
  required int rectRight,
  required int rectBottom,
  required int colorArgb,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  canvas.drawRect(
    ui.Rect.fromLTRB(
      rectLeft.toDouble(),
      rectTop.toDouble(),
      rectRight.toDouble(),
      rectBottom.toDouble(),
    ),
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

    // image1.png の中身が、元のサンプル画像ではなく差し替えた画像に
    // なっていること(contain加工で枠のアスペクト比に白パディングされるため
    // バイト列は元と一致しない。中心色とアスペクト比で確認する)
    final image1 = archive.files.firstWhere((f) => f.name == 'xl/media/image1.png').content as List<int>;
    expect(await _centerPixelArgb(image1), 0xFFFF0000);
    final (w1, h1) = await _decodeSize(image1);
    // rId1枠は 3581400x2781300 EMU (aspect約1.288)
    expect(w1 / h1, closeTo(3581400 / 2781300, 0.01));

    // 役割を割り当てなかった枠(rId2〜rId8)は全て削除されていること
    for (var i = 2; i <= 8; i++) {
      expect(drawingXml.contains('r:embed="rId$i"'), false, reason: 'rId$i should be removed');
    }
  });

  test('アスペクト比が合わない画像はsrcRectクロップされず、containで全体が入る', () async {
    final cover = CoverInfo(constructionName: 'containテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    // frame1 の cx/cy は 3581400 x 2781300 (aspect ~1.288)。
    // 明らかに異なる正方形画像(aspect 1.0)を渡す。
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

    // srcRectは全辺0(中央クロップで端が欠けない)
    final srcRectMatch = RegExp(r'<a:srcRect\b[^>]*/>').firstMatch(drawingXml);
    expect(srcRectMatch, isNotNull);
    final srcRectTag = srcRectMatch!.group(0)!;
    for (final attr in ['l', 't', 'r', 'b']) {
      final m = RegExp('$attr="(\\d+)"').firstMatch(srcRectTag);
      expect(m, isNotNull, reason: 'srcRect $attr');
      expect(int.parse(m!.group(1)!), 0, reason: 'srcRect $attr should be 0');
    }

    // 差し替え後の画像は枠のアスペクト比に白パディングされ、
    // 正方形の内容全体(中心の緑)が欠けずに残っている
    final image1 = archive.files.firstWhere((f) => f.name == 'xl/media/image1.png').content as List<int>;
    final (w, h) = await _decodeSize(image1);
    expect(w / h, closeTo(3581400 / 2781300, 0.01));
    expect(h, 1000); // 内容の解像度は保たれる
    expect(await _centerPixelArgb(image1), 0xFF00FF00);
  });

  test('切り抜き画像の白い余白が切り落とされ、図面が枠いっぱいに表示される', () async {
    final cover = CoverInfo(constructionName: '余白切り落としテスト');
    final items = List.generate(10, (i) => InspectionItem(no: i + 1));

    // 1000x1000のうち中央400x400だけが図面(黒)、周囲は白余白。
    // 基礎伏図枠 rId7 (aspect約1.804) に入れる。
    final imageWithMargin = await _createPngWithWhiteMargin(
      width: 1000,
      height: 1000,
      rectLeft: 300,
      rectTop: 300,
      rectRight: 700,
      rectBottom: 700,
      colorArgb: 0xFF000000,
    );

    final bytes = await ExcelTemplateService.buildXlsx(
      cover: cover,
      items: items,
      drawingImagesByRole: {
        DrawingRole.foundation: imageWithMargin,
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final image7 = archive.files.firstWhere((f) => f.name == 'xl/media/image7.png').content as List<int>;
    final (w, h) = await _decodeSize(image7);

    // 枠のアスペクト比に合っている
    expect(w / h, closeTo(1.804, 0.02));
    // 白余白が切り落とされているため、出力は元の1000pxより小さい
    // (余白込みのままなら高さ1000px前後になる)
    expect(h, lessThan(600));
    // 図面部分(黒)が中心に残っている
    expect(await _centerPixelArgb(image7), 0xFF000000);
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
    expect(await _centerPixelArgb(image3), 0xFF0000FF);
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
    expect(await _centerPixelArgb(image3), 0xFF00FF00);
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
    // 平面図3階(赤)が立面図4(青)より優先される
    expect(await _centerPixelArgb(image3), 0xFFFF0000);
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
    // contain加工でバイト列は変わるため、中心色で割り当てを確認する
    expect(await _centerPixelArgb(media('xl/media/image6.png')), 0xFFFF0000);
    expect(await _centerPixelArgb(media('xl/media/image7.png')), 0xFF00FF00);
    expect(await _centerPixelArgb(media('xl/media/image8.png')), 0xFF0000FF);
  });
}
