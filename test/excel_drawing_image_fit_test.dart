import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/services/excel_template_service.dart';

/// 白背景のRGBAバイト列を作る。
Uint8List _whiteRgba(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    rgba[i] = 255;
    rgba[i + 1] = 255;
    rgba[i + 2] = 255;
    rgba[i + 3] = 255;
  }
  return rgba;
}

void _setPixel(
  Uint8List rgba,
  int width,
  int x,
  int y, {
  required int r,
  required int g,
  required int b,
  int a = 255,
}) {
  final i = (y * width + x) * 4;
  rgba[i] = r;
  rgba[i + 1] = g;
  rgba[i + 2] = b;
  rgba[i + 3] = a;
}

void _fillRect(
  Uint8List rgba,
  int width, {
  required int left,
  required int top,
  required int right,
  required int bottom,
  required int r,
  required int g,
  required int b,
}) {
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      _setPixel(rgba, width, x, y, r: r, g: g, b: b);
    }
  }
}

void main() {
  group('findNonWhiteBounds(白い余白の切り落とし範囲)', () {
    test('図面部分だけが残り、周囲に1%程度の余白が付く', () {
      const width = 1000;
      const height = 800;
      final rgba = _whiteRgba(width, height);
      // 図面(黒い矩形)を x=200..599, y=150..449 に置く
      _fillRect(rgba, width,
          left: 200, top: 150, right: 600, bottom: 450, r: 0, g: 0, b: 0);

      final bounds = ExcelDrawingImageFitter.findNonWhiteBounds(
        rgba: rgba,
        width: width,
        height: height,
      );

      expect(bounds, isNotNull);
      // margin = max(4, 1000の1%) = 10px
      expect(bounds!.left, 190);
      expect(bounds.top, 140);
      expect(bounds.right, 610);
      expect(bounds.bottom, 460);
    });

    test('端にある赤いマーカーのピクセルは切り落とされない', () {
      const width = 1000;
      const height = 800;
      final rgba = _whiteRgba(width, height);
      _fillRect(rgba, width,
          left: 200, top: 150, right: 600, bottom: 450, r: 0, g: 0, b: 0);
      // 左の余白の中に赤いマーカー(1px)を置く
      _setPixel(rgba, width, 50, 400, r: 255, g: 0, b: 0);

      final bounds = ExcelDrawingImageFitter.findNonWhiteBounds(
        rgba: rgba,
        width: width,
        height: height,
      );

      expect(bounds, isNotNull);
      expect(bounds!.left, lessThanOrEqualTo(50));
    });

    test('ほぼ白(250)のピクセルは余白、薄い灰色(240)は内容として残る', () {
      const width = 200;
      const height = 200;
      final rgba = _whiteRgba(width, height);
      _fillRect(rgba, width,
          left: 80, top: 80, right: 120, bottom: 120, r: 0, g: 0, b: 0);
      _setPixel(rgba, width, 10, 100, r: 250, g: 250, b: 250);
      _setPixel(rgba, width, 190, 100, r: 240, g: 240, b: 240);

      final bounds = ExcelDrawingImageFitter.findNonWhiteBounds(
        rgba: rgba,
        width: width,
        height: height,
      );

      expect(bounds, isNotNull);
      // 左端のほぼ白ピクセル(x=10)は範囲に含まれない
      expect(bounds!.left, greaterThan(10));
      // 右端の薄い灰色ピクセル(x=190)は範囲に含まれる
      expect(bounds.right, greaterThan(190));
    });

    test('全白・全透明の画像はnull(元画像のまま使う)', () {
      const width = 100;
      const height = 100;
      final white = _whiteRgba(width, height);
      expect(
        ExcelDrawingImageFitter.findNonWhiteBounds(
          rgba: white,
          width: width,
          height: height,
        ),
        isNull,
      );

      final transparent = Uint8List(width * height * 4);
      expect(
        ExcelDrawingImageFitter.findNonWhiteBounds(
          rgba: transparent,
          width: width,
          height: height,
        ),
        isNull,
      );
    });

    test('データ長が不足している場合はnull', () {
      expect(
        ExcelDrawingImageFitter.findNonWhiteBounds(
          rgba: Uint8List(16),
          width: 100,
          height: 100,
        ),
        isNull,
      );
    });
  });

  group('computeContainLayout(枠へのcontain配置)', () {
    test('横長図面(基礎伏図)を横長枠(rId7, aspect約1.80)に入れると上下に白パディングが付く', () {
      // 基礎伏図のような横長内容 1600x600 (aspect 2.67) を
      // 基礎伏図枠 rId7 (3.65x2.02in, aspect約1.804) へ
      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: 1600,
        contentHeight: 600,
        frameAspect: 1.804,
      );

      expect(layout.canvasWidth, 1600);
      expect(layout.canvasHeight, 887); // 1600 / 1.804 ≒ 887
      expect(layout.destLeft, 0);
      expect(layout.destTop, closeTo((887 - 600) / 2, 0.01));
      expect(layout.destWidth, 1600);
      expect(layout.destHeight, 600);
      // キャンバスのアスペクト比が枠とほぼ一致する
      expect(layout.canvasWidth / layout.canvasHeight, closeTo(1.804, 0.01));
    });

    test('正方形に近い立面図を横長枠(rId8, aspect約1.41)に入れると左右に白パディングが付く', () {
      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: 800,
        contentHeight: 800,
        frameAspect: 1.415,
      );

      expect(layout.canvasHeight, 800);
      expect(layout.canvasWidth, 1132); // 800 * 1.415 = 1132
      expect(layout.destTop, 0);
      expect(layout.destLeft, closeTo((1132 - 800) / 2, 0.01));
      expect(layout.destWidth, 800);
      expect(layout.destHeight, 800);
    });

    test('立面図4の小さい枠(rId3, aspect約1.12)でも全体が欠けずに入る', () {
      // 横長の立面図 1200x700 を rId3 枠 (2.01x1.80in, aspect約1.116) へ
      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: 1200,
        contentHeight: 700,
        frameAspect: 1.116,
      );

      // 内容の解像度は保たれ、上下パディングで枠のアスペクト比に合わせる
      expect(layout.canvasWidth, 1200);
      expect(layout.destWidth, 1200);
      expect(layout.destHeight, 700);
      expect(layout.canvasWidth / layout.canvasHeight, closeTo(1.116, 0.01));
    });

    test('アスペクト比が一致する場合はパディング無し', () {
      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: 1288,
        contentHeight: 1000,
        frameAspect: 1.288,
      );

      expect(layout.canvasWidth, 1288);
      expect(layout.canvasHeight, 1000);
      expect(layout.destLeft, 0);
      expect(layout.destTop, 0);
    });

    test('不正なframeAspectでも落ちない', () {
      final layout = ExcelDrawingImageFitter.computeContainLayout(
        contentWidth: 800,
        contentHeight: 600,
        frameAspect: 0,
      );

      expect(layout.canvasWidth, 800);
      expect(layout.canvasHeight, 600);
    });
  });
}
