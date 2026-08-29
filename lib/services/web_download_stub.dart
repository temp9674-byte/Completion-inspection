import 'dart:typed_data';

/// Web以外のプラットフォーム用のスタブ(呼ばれない想定)
void downloadBytes(Uint8List bytes, String fileName, String mimeType) {
  throw UnsupportedError('downloadBytes is only supported on the web platform');
}
