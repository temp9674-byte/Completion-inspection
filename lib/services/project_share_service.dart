import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../models/cover_info.dart';
import '../models/inspection_item.dart';
import '../models/inspection_project.dart';
import 'web_download.dart';

/// 点検リストの中身(表紙情報・各所・是正指示事項)だけを他の端末と
/// やり取りするための共有ファイル(JSON)の書き出し・読み込みを行うサービス。
///
/// 添付図面・写真・マーカーは含めない(ファイルサイズを小さく保ち、
/// LINE・メール等でも送りやすくするため)。
///
/// ファイル形式はテキストのJSONで、拡張子は `.json` を使う。独自形式に
/// すると送信アプリ側で「不明なファイル」としてブロックされることがあるため、
/// 汎用的で送りやすい `.json` を採用している(中身の `format` フィールドで
/// このアプリのファイルかどうかを判別する)。
class ProjectShareService {
  static const String _formatId = 'site_inspector_project';
  static const int _formatVersion = 1;

  /// 案件の内容をJSON文字列に変換する(点検リストの中身のみ。図面・写真は含めない)
  static String buildShareJson(InspectionProject project) {
    final map = {
      'format': _formatId,
      'formatVersion': _formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'title': project.title,
      'cover': project.cover.toJson(),
      'items': project.items.map((e) => e.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// JSON文字列から新しい案件(InspectionProject)を組み立てる。
  /// 受け取った側で既存案件とIDが被らないよう、呼び出し元で新しいIDを
  /// 割り当てること([newId]として渡す)。
  ///
  /// フォーマットが不正な場合は [FormatException] を投げる。
  static InspectionProject parseShareJson(String jsonStr, String newId) {
    final dynamic decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('ファイルの形式が正しくありません');
    }
    if (decoded['format'] != _formatId) {
      throw const FormatException('この点検アプリの共有ファイルではないようです');
    }

    final coverJson = decoded['cover'];
    final cover = coverJson is Map<String, dynamic>
        ? CoverInfo.fromJson(coverJson)
        : CoverInfo();

    final itemsJson = decoded['items'];
    final items = <InspectionItem>[];
    if (itemsJson is List) {
      for (final e in itemsJson) {
        if (e is Map<String, dynamic>) {
          items.add(InspectionItem.fromJson(e));
        }
      }
    }
    if (items.isEmpty) {
      throw const FormatException('点検項目のデータが見つかりませんでした');
    }

    final now = DateTime.now();
    final title = (decoded['title'] as String?)?.trim();
    return InspectionProject(
      id: newId,
      title: (title == null || title.isEmpty) ? '受信した点検リスト' : title,
      cover: cover,
      items: items,
      pdfIds: const [],
      createdAt: now,
      updatedAt: now,
      isImported: true,
    );
  }

  static String _fileName(InspectionProject project) {
    final safeTitle = _sanitizeFileName(
      project.cover.constructionName.isNotEmpty
          ? project.cover.constructionName
          : project.title,
    );
    return '$safeTitle.json';
  }

  static String _sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('\n', ' ')
        .trim();
    return cleaned.isEmpty ? '点検リスト' : cleaned;
  }

  /// 案件の中身をファイルとして共有する(Webはダウンロード、Android等は共有シート)
  static Future<void> shareProject(InspectionProject project) async {
    final jsonStr = buildShareJson(project);
    final bytes = Uint8List.fromList(utf8.encode(jsonStr));
    final fileName = _fileName(project);

    if (kIsWeb) {
      downloadBytes(bytes, fileName, 'application/json');
      return;
    }

    final xFile = XFile.fromData(
      bytes,
      name: fileName,
      mimeType: 'application/json',
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [xFile],
        fileNameOverrides: [fileName],
        text: '点検リスト(続きを編集できます): ${project.cover.constructionName}',
      ),
    );
  }

  /// 共有ファイルを選択して読み込み、JSON文字列を返す(キャンセル時はnull)。
  static Future<String?> pickShareFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final bytes = result.files.single.bytes;
    if (bytes == null || bytes.isEmpty) return null;
    return utf8.decode(bytes);
  }
}
