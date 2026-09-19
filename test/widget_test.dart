// Basic smoke test: ensure the app builds without throwing.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:site_inspector/main.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // StorageService.init()内のHive.initFlutter()がpath_providerプラグインの
    // アプリケーションドキュメントディレクトリを要求するため、テスト環境用に
    // プラットフォームチャンネルをモックして一時ディレクトリを返す。
    final tempDir = await Directory.systemTemp.createTemp('site_inspector_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    await StorageService.init();
  });

  testWidgets('App launches without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const SiteInspectorApp());
    // 点検リスト画面の自動スクロール(Future.delayedやアニメーション)が
    // 完了するまで待つ。pump()だけではタイマーが残り、テストが失敗する。
    await tester.pumpAndSettle();
  });
}
