import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/drawing_pdf.dart';
import '../providers/project_provider.dart';
import '../services/drawing_export_builder.dart';
import '../services/export_service.dart';
import '../services/project_share_service.dart';
import '../widgets/handover_sheet.dart';
import 'manual_screen.dart';

/// Excel書き出し・共有画面
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('エラーが発生しました: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final project = provider.current;
    final pdfs = provider.currentPdfs;
    final filledCount = project.items.where((e) => e.place.isNotEmpty).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('書き出し'),
        actions: [
          IconButton(
            tooltip: '使い方マニュアル',
            icon: const Icon(Icons.help_outline),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ManualScreen())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.description, color: Color(0xFF1565C0)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          project.cover.constructionName.isEmpty
                              ? project.title
                              : project.cover.constructionName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _InfoRow(label: '工事№', value: project.cover.constructionNo),
                  _InfoRow(label: '営業所', value: project.cover.officeName),
                  _InfoRow(label: '検査日', value: project.cover.inspectionDate),
                  _InfoRow(
                    label: '点検項目入力済み',
                    value: '$filledCount / ${project.items.length} 件',
                  ),
                  _InfoRow(label: '添付図面・写真', value: '${pdfs.length} 件'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    await ExportService.shareXlsx(
                      project,
                      drawings: pdfs,
                      markersForPdf: provider.markersForPdf,
                    );
                  }),
            icon: const Icon(Icons.table_chart),
            label: const Text('Excel(.xlsx)として書き出す・共有'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || pdfs.isEmpty
                ? null
                : () => _run(() async {
                    final exportable = await DrawingExportBuilder.buildAll(
                      pdfs,
                      provider.markersForPdf,
                      cover: project.cover,
                    );
                    await ExportService.shareXlsxWithPdfs(
                      project,
                      exportable,
                      markersForPdf: provider.markersForPdf,
                    );
                  }),
            icon: const Icon(Icons.folder_zip_outlined),
            label: const Text('Excel + 図面・写真をまとめて共有(ZIP)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || pdfs.isEmpty
                ? null
                : () => _run(() async {
                    final exportable = await DrawingExportBuilder.buildAll(
                      pdfs,
                      provider.markersForPdf,
                      cover: project.cover,
                    );
                    await ExportService.shareDrawingsOnly(project, exportable);
                  }),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('図面・写真だけを書き出す'),
          ),
          if (pdfs.isEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                '※ 図面・写真が1件も追加されていないため、上記2つのボタンは利用できません。'
                '「図面・写真」画面から追加してください。',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5),
              ),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 8),
            Center(
              child: Text(
                '書き出し処理中です(マーカーを図面に焼き込んでいます)…',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ),
          ],
          if (pdfs.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              children: const [
                Icon(Icons.map_outlined, color: Color(0xFF1565C0)),
                SizedBox(width: 8),
                Text(
                  '図面の役割(Excel差し替え先)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Excel書き出し時に、各図面がテンプレートのどの枠に差し込まれるかを設定できます。',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (final pdf in pdfs)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        pdf.isImage
                            ? Icons.image_outlined
                            : Icons.picture_as_pdf_outlined,
                      ),
                      title: Text(
                        pdf.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: DropdownButton<String?>(
                        value: pdf.role,
                        hint: const Text('未割り当て'),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('未割り当て'),
                          ),
                          ...DrawingRole.autoAssignOrder.map(
                            (r) => DropdownMenuItem<String?>(
                              value: r,
                              child: Text(DrawingRole.labelOf(r)),
                            ),
                          ),
                        ],
                        onChanged: _busy
                            ? null
                            : (newRole) {
                                provider.setDrawingRole(pdf.id, newRole);
                              },
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 28),
          const Divider(),
          const SizedBox(height: 8),
          Row(
            children: const [
              Icon(Icons.swap_horiz, color: Color(0xFF1565C0)),
              SizedBox(width: 8),
              Text(
                '他の人に続きを書いてもらう',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: () => showHandoverSheet(context, project),
            icon: const Icon(Icons.qr_code_2),
            label: const Text('引き継ぎ(リンク・QRコード)'),
          ),
          const SizedBox(height: 18),
          Text(
            'ファイルでの引き継ぎ(予備)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    await ProjectShareService.shareProject(project);
                  }),
            icon: const Icon(Icons.send_outlined),
            label: const Text('この案件を共有する(続きを編集できる形式)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () {
                    final projectProvider = context.read<ProjectProvider>();
                    final messenger = ScaffoldMessenger.of(context);
                    _run(() async {
                      final jsonStr = await ProjectShareService.pickShareFile();
                      if (jsonStr == null) return;
                      final imported = await projectProvider
                          .importSharedProject(jsonStr);
                      if (!mounted) return;
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            '「${imported.title}」を受信しました。続きを編集できます。',
                          ),
                        ),
                      );
                    });
                  },
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('共有ファイルを読み込む'),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFFFFF8E1),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.orange.shade800),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ここで共有・読み込みされるのは「表紙情報」と「点検リスト(各所・是正指示事項)」'
                      'の中身だけです(添付した図面・写真は含まれません)。\n'
                      '読み込んだ案件は、案件一覧に「受信」のラベル付きで追加されます。',
                      style: TextStyle(
                        color: Colors.grey.shade800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            color: const Color(0xFFEFF5FF),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Color(0xFF1565C0)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '出力されるExcelファイルは、元の点検票フォーマット(セル結合・ドロップダウン付き)'
                      'をそのまま引き継いでいます。PCで開いても各所・是正指示事項のドロップダウンが利用できます。\n'
                      '図面・写真に配置した番号・線・チェック等のマーカーは画像として焼き込んだ状態で書き出されます。',
                      style: TextStyle(
                        color: Colors.grey.shade800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '未入力' : value,
              style: TextStyle(
                fontSize: 13,
                color: value.isEmpty ? Colors.grey.shade400 : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
