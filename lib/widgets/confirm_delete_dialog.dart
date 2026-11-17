import 'package:flutter/material.dart';

/// アプリ全体で統一した「削除確認ダイアログ」。
/// ボタンは必ず「キャンセル」と赤色の「削除する」(または指定したラベル)にする。
/// trueが返るのはユーザーが削除を確定した場合のみ。
Future<bool> showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String content,
  String confirmLabel = '削除する',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('キャンセル'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

/// 削除処理を実行し、失敗した場合はエラーをSnackBarで表示する共通ヘルパー。
/// 成功した場合は [successMessage] をSnackBarで表示する。
Future<void> runDeleteWithFeedback(
  BuildContext context, {
  required Future<void> Function() action,
  required String successMessage,
}) async {
  try {
    await action();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(successMessage)),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('削除に失敗しました: $e'), backgroundColor: Colors.redAccent),
    );
  }
}
