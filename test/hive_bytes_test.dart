// Hiveボックスへの実際の保存・取得でbytes(Uint8List)が正しくラウンドトリップすることを確認するテスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:site_inspector/models/drawing_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Hiveボックス経由でDrawingPdfのbytesが正しく保存・復元される', () async {
    final tempDir = await Directory.systemTemp.createTemp('hive_bytes_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });

    await Hive.initFlutter();
    Hive.registerAdapter(DrawingPdfAdapter());
    final box = await Hive.openBox<DrawingPdf>('test_drawings');

    // 1MB程度のダミーPDFバイト列(擬似)
    final dummyBytes = Uint8List.fromList(
      List.generate(1024 * 1024, (i) => i % 256),
    );

    final pdf = DrawingPdf(
      id: 'pdf-1',
      fileName: '図面A.pdf',
      bytes: dummyBytes,
      addedAt: DateTime(2025, 6, 1),
    );

    await box.put(pdf.id, pdf);

    // ボックスを閉じて再オープンし、実際にディスクへの書き込み・読み込みを経由させる
    await box.close();
    final reopened = await Hive.openBox<DrawingPdf>('test_drawings');
    final restored = reopened.get('pdf-1');

    expect(restored, isNotNull);
    expect(restored!.fileName, '図面A.pdf');
    expect(restored.bytes.length, dummyBytes.length);
    expect(restored.bytes, dummyBytes);

    await reopened.deleteFromDisk();
  });
}
