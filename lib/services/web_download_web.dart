import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Web環境で確実に動作するファイルダウンロード処理。
///
/// navigator.share() はサンドボックス(iframe)のPermissions Policyによって
/// 使用が拒否されることがあり、その場合share_plusのフォールバック処理を
/// 経由せずに例外がそのまま呼び出し元へ伝播してしまう。
/// これを避けるため、Blob + <a download> による直接ダウンロードのみを使う。
void downloadBytes(Uint8List bytes, String fileName, String mimeType) {
  final blob = web.Blob(
    <JSUint8Array>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..style.display = 'none'
    ..download = fileName;
  web.document.body!.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}
