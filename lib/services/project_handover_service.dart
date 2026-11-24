import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../models/inspection_project.dart';
import 'project_share_service.dart';
import 'web_url.dart';

/// 案件の「引き継ぎ」(リンク・QRコード)機能を扱うサービス。
///
/// データの中身は [ProjectShareService.buildShareJson] と全く同じ形式
/// (表紙情報・点検リストの中身のみ。図面・写真は含まない)。それをgzip圧縮
/// してbase64url文字列にし、URLのクエリパラメータに埋め込むことで
/// 「引き継ぎリンク」を作る。QRコードにはこのリンクの文字列をそのまま使う。
///
/// 既存のファイル書き出し・読み込み機能([ProjectShareService.shareProject] /
/// [ProjectShareService.pickShareFile])は一切変更しない(予備として残す)。
class ProjectHandoverService {
  /// 本番公開URL(QRコード・リンクの既定の宛先)。
  /// Web版をこのサンドボックス外のドメインで確認する場合も、
  /// [buildHandoverUrl]に`baseUrlOverride`を渡せば差し替えられる。
  static const String productionBaseUrl =
      'https://site-inspector-check.pages.dev';

  /// 引き継ぎリンクのクエリパラメータ名
  static const String queryParamName = 'd';

  /// QRコード1枚に収めるための、エンコード後データの安全な上限文字数。
  /// (QRコードのバージョン40・誤り訂正レベルLでもバイトモードで約2953バイトが
  /// 上限とされるが、実際のスキャン読み取りやすさを考慮してかなり余裕を
  /// 持たせた値にしている)
  static const int qrSafeMaxLength = 1200;

  /// 案件の中身(表紙・点検リスト)をgzip圧縮してbase64url文字列にする。
  static String encodeProjectData(InspectionProject project) {
    // buildShareJsonは人が読みやすいようインデント付きだが、転送量を
    // 減らすためにここでは一旦デコードしてコンパクトに詰め直す
    // (中身のフォーマットは完全に同じまま)。
    final indented = ProjectShareService.buildShareJson(project);
    final compact = jsonEncode(jsonDecode(indented));
    final bytes = utf8.encode(compact);
    final compressed = GZipEncoder().encode(bytes) ?? bytes;
    return base64Url.encode(compressed).replaceAll('=', '');
  }

  /// エンコードされた文字列から、元のJSON文字列(共有ファイルと同じ形式)を復元する。
  /// 失敗した場合はnullを返す。
  static String? decodeToJsonString(String encoded) {
    try {
      // base64url.decodeはパディング(=)が必要なため補う
      var normalized = encoded;
      final mod = normalized.length % 4;
      if (mod != 0) {
        normalized += '=' * (4 - mod);
      }
      final compressed = base64Url.decode(normalized);
      final bytes = GZipDecoder().decodeBytes(compressed);
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  /// 引き継ぎリンク(URL文字列)を作る。
  ///
  /// [baseUrlOverride]を指定すると、そのURLを使う。
  /// 指定しない場合、Web版では「今このアプリが動いているURL」を自動的に
  /// 使う(本番URL固定にすると、プレビュー環境や別ドメインにデプロイした
  /// 場合にQRコード・リンクが古い/別バージョンのサイトを開いてしまい、
  /// データが読み込まれない不具合につながるため)。
  /// Android(ネイティブ)ではWeb版の仕組みが使えないため、
  /// [productionBaseUrl](AndroidManifestのintent-filterに登録したドメイン)
  /// を使う。
  static String buildHandoverUrl(
    InspectionProject project, {
    String? baseUrlOverride,
  }) {
    final encoded = encodeProjectData(project);
    final base = baseUrlOverride ?? _defaultBaseUrl();
    final uri = Uri.parse(base).replace(
      queryParameters: {queryParamName: encoded},
    );
    return uri.toString();
  }

  static String _defaultBaseUrl() {
    if (kIsWeb) {
      final current = currentWebBaseUrl();
      if (current.isNotEmpty) return current;
    }
    return productionBaseUrl;
  }

  /// エンコード済みデータがQRコード1枚に収まりそうか判定する。
  static bool isTooLargeForQr(String encoded) => encoded.length > qrSafeMaxLength;

  /// URL(Uri)から引き継ぎデータのクエリパラメータを取り出す(なければnull)。
  static String? extractEncodedData(Uri uri) {
    final value = uri.queryParameters[queryParamName];
    if (value == null || value.isEmpty) return null;
    return value;
  }

  /// 入力済み件数(箇所が入力されている行数)を数える。
  /// [ExportScreen]の表示と同じ基準(箇所が入力されているかどうか)を使う。
  static int countFilledItems(InspectionProject project) {
    return project.items.where((e) => e.place.isNotEmpty).length;
  }
}
