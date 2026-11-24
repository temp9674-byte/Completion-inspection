import 'package:web/web.dart' as web;

/// 引き継ぎリンクを処理した後、ブラウザのアドレスバーからクエリパラメータ
/// (`?d=...`)を取り除く。これをしないと、ページを再読み込みするたびに
/// 取り込み確認ダイアログが再表示されてしまうため。
void clearHandoverQueryParam() {
  final location = web.window.location;
  final cleanUrl = '${location.origin}${location.pathname}';
  web.window.history.replaceState(null, '', cleanUrl);
}
