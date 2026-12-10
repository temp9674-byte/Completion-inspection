// 破損したHive Boxファイルを隔離(リネーム)する処理のプラットフォーム分岐。
//
// Web版は `dart:io`(File/Directory)が使えず、かつそもそもIndexedDBを
// 使うためファイル操作という概念自体が存在しない。そのため、`dart:io`が
// 利用可能なプラットフォーム(Android等)でのみ実際にファイル操作を行う
// 実装(box_quarantine_io.dart)を使い、それ以外(Web版)では何もしない
// スタブ(box_quarantine_stub.dart)を使うよう条件付きexportで切り替える。
//
// これにより、storage_service.dart 本体は `dart:io` を直接importせずに
// 済み、Flutter Webビルドへの悪影響を避けられる
// (既存の web_download.dart / web_url.dart と同じパターン)。
export 'box_quarantine_stub.dart' if (dart.library.io) 'box_quarantine_io.dart';
