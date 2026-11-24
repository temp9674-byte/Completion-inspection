import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../models/inspection_project.dart';
import '../services/project_handover_service.dart';

/// 「引き継ぎ」ボタンを押した時に表示するボトムシート。
/// 引き継ぎリンクを作成し、「リンクを共有」「QRコードを表示」の2つの
/// アクションを提供する。データが多すぎてQRコードに収まらない場合は
/// QR表示ボタンを無効化し、案内メッセージを表示する。
Future<void> showHandoverSheet(
  BuildContext context,
  InspectionProject project,
) async {
  final String link;
  final String encoded;
  try {
    encoded = ProjectHandoverService.encodeProjectData(project);
    link = ProjectHandoverService.buildHandoverUrl(project);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('引き継ぎリンクの作成に失敗しました: $e')),
    );
    return;
  }

  final tooLargeForQr = ProjectHandoverService.isTooLargeForQr(encoded);
  final projectName = project.cover.constructionName.isNotEmpty
      ? project.cover.constructionName
      : project.title;

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return _HandoverSheetContent(
        link: link,
        projectName: projectName,
        tooLargeForQr: tooLargeForQr,
      );
    },
  );
}

class _HandoverSheetContent extends StatelessWidget {
  final String link;
  final String projectName;
  final bool tooLargeForQr;

  const _HandoverSheetContent({
    required this.link,
    required this.projectName,
    required this.tooLargeForQr,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.link, color: Color(0xFF1565C0)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '引き継ぎリンクを作成しました',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '「$projectName」の表紙・点検リストの内容を引き継げます(図面・写真は含まれません)。',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => _shareLink(context),
                icon: const Icon(Icons.ios_share),
                label: const Text('リンクを共有'),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: link));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('リンクをコピーしました')),
                  );
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('リンクをコピー'),
              ),
              const SizedBox(height: 10),
              if (tooLargeForQr)
                Card(
                  color: const Color(0xFFFFF3E0),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: Colors.orange.shade800),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'データが多いためリンクで送ってください',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: () => _showQrDialog(context),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('QRコードを表示'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareLink(BuildContext context) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: '点検リストの引き継ぎリンクです(続きを編集できます): $link',
          subject: '点検リストの引き継ぎ: $projectName',
        ),
      );
    } catch (_) {
      // Web版のプレビュー環境(iframe)などではnavigator.share()自体が
      // ブラウザのセキュリティポリシーで拒否されることがある。
      // その場合はクリップボードにコピーして代替手段を案内する。
      if (!context.mounted) return;
      await Clipboard.setData(ClipboardData(text: link));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('共有メニューを開けなかったため、リンクをコピーしました。LINEなどに貼り付けて送ってください。'),
        ),
      );
    }
  }

  void _showQrDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('QRコード'),
        content: SizedBox(
          width: 280,
          height: 280,
          child: QrImageView(
            data: link,
            version: QrVersions.auto,
            size: 280,
            backgroundColor: Colors.white,
            errorStateBuilder: (ctx, err) => const Center(
              child: Text(
                'QRコードを表示できませんでした。\nリンクでの共有をお試しください。',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }
}
