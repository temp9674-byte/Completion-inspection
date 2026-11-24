import 'package:flutter/material.dart';

/// 引き継ぎリンク・QRコードから案件を取り込む前に表示する確認ダイアログ。
/// 「（案件名）を取り込みますか？」+ 入力済みの件数を表示し、
/// 「取り込む」を押した場合のみtrueを返す。
Future<bool> showImportConfirmDialog(
  BuildContext context, {
  required String projectName,
  required int filledCount,
  required int totalCount,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('案件の取り込み'),
      content: Text(
        '「$projectName」を取り込みますか?\n'
        '(入力済みの件数: $filledCount / $totalCount 件)\n\n'
        '取り込むと、今お使いの端末に新しい案件として追加されます。'
        '既存の案件が上書きされることはありません。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('キャンセル'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('取り込む'),
        ),
      ],
    ),
  );
  return result == true;
}
