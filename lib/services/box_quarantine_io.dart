import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 破損したBoxファイル(.hive/.hivec/.lock)を削除せず、
/// 「(name).corrupted-(timestamp)」というファイル名にリネームして隔離する。
/// (Android等、`dart:io`が利用可能なプラットフォーム専用の実装)
///
/// 戻り値: 隔離処理を試みた場合は true(成否に関わらず)。
Future<bool> quarantineCorruptedBoxFiles(String name) async {
  final dir = await getApplicationDocumentsDirectory();
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  for (final ext in ['.hive', '.hivec', '.lock']) {
    final file = File('${dir.path}/$name$ext');
    if (await file.exists()) {
      await file.rename('${dir.path}/$name$ext.corrupted-$timestamp');
    }
  }
  return true;
}
