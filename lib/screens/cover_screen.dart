import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/project_provider.dart';
import '../widgets/confirm_delete_dialog.dart';
import 'home_shell.dart';
import 'manual_screen.dart';

/// 表紙情報編集画面(工事名・工事番号・検査日など)
class CoverScreen extends StatelessWidget {
  const CoverScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final cover = provider.current.cover;

    return Scaffold(
      appBar: AppBar(
        title: const Text('表紙情報'),
        actions: [
          IconButton(
            tooltip: '使い方マニュアル',
            icon: const Icon(Icons.help_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ManualScreen()),
            ),
          ),
          IconButton(
            tooltip: '案件一覧',
            icon: const Icon(Icons.folder_open),
            onPressed: () => openProjectsScreen(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _SectionCard(
            title: '工事情報',
            icon: Icons.construction,
            children: [
              _LabeledField(
                label: '工事名',
                initialValue: cover.constructionName,
                hint: '例: 亀岡市柳町 第1(2号棟)',
                maxLines: 2,
                onChanged: (v) => provider.updateCoverField(
                  () => cover.constructionName = v,
                ),
              ),
              _LabeledField(
                label: '工事№',
                initialValue: cover.constructionNo,
                hint: '例: 27514100200',
                keyboardType: TextInputType.number,
                onChanged: (v) => provider.updateCoverField(
                  () => cover.constructionNo = v,
                ),
              ),
              _LabeledField(
                label: '工事担当者',
                initialValue: cover.constructionManager,
                hint: '例: 山田 太郎',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.constructionManager = v,
                ),
              ),
            ],
          ),
          _SectionCard(
            title: '検査情報',
            icon: Icons.fact_check,
            children: [
              _LabeledField(
                label: '営業所',
                initialValue: cover.officeName,
                hint: '例: 京都',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.officeName = v,
                ),
              ),
              _LabeledField(
                label: '検査日',
                initialValue: cover.inspectionDate,
                hint: '例: 20　　年　　月　　日',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.inspectionDate = v,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.calendar_month),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      locale: const Locale('ja', 'JP'),
                      helpText: '検査日を選択',
                      cancelText: 'キャンセル',
                      confirmText: 'OK',
                    );
                    if (picked != null) {
                      final text =
                          '${picked.year}年${picked.month}月${picked.day}日';
                      provider.updateCoverField(
                        () => cover.inspectionDate = text,
                      );
                    }
                  },
                ),
              ),
              _LabeledField(
                label: '検査時間',
                initialValue: cover.inspectionTime,
                hint: '例: 10:00〜11:00(60分)',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.inspectionTime = v,
                ),
              ),
              _LabeledField(
                label: '検査担当',
                initialValue: cover.inspector,
                hint: '例: 佐藤 一郎',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.inspector = v,
                ),
              ),
              _LabeledField(
                label: '品質管理部',
                initialValue: cover.qualityDept,
                onChanged: (v) => provider.updateCoverField(
                  () => cover.qualityDept = v,
                ),
              ),
              _LabeledField(
                label: '水道メーター№',
                initialValue: cover.waterMeterNo,
                hint: '例: 12345678',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.waterMeterNo = v,
                ),
              ),
              _LabeledField(
                label: '電気メーター№',
                initialValue: cover.electricMeterNo,
                hint: '例: 87654321',
                onChanged: (v) => provider.updateCoverField(
                  () => cover.electricMeterNo = v,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            color: const Color(0xFFEFF5FF),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Color(0xFF1565C0)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ここで入力した内容は「書き出し」タブでExcelに変換されます。'
                      '「点検リスト」タブで各所と是正指示事項を入力してください。',
                      style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () async {
              final name = cover.constructionName.trim().isEmpty
                  ? provider.current.title
                  : cover.constructionName.trim();
              final ok = await showDeleteConfirmDialog(
                context,
                title: '案件の削除',
                content:
                    '案件「$name」を削除しますか?表紙・点検項目・図面のすべてが削除され、元に戻せません。',
              );
              if (!ok || !context.mounted) return;
              final projectProvider = context.read<ProjectProvider>();
              final messenger = ScaffoldMessenger.of(context);
              final id = provider.current.id;
              try {
                await projectProvider.deleteProject(id);
                messenger.showSnackBar(
                  const SnackBar(content: Text('案件を削除しました')),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(content: Text('削除に失敗しました: $e'), backgroundColor: Colors.redAccent),
                );
              }
            },
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            label: const Text('案件を削除', style: TextStyle(color: Colors.redAccent)),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Colors.redAccent),
              minimumSize: const Size(double.infinity, 44),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: const Color(0xFF1565C0)),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _LabeledField extends StatefulWidget {
  final String label;
  final String initialValue;
  final String? hint;
  final int maxLines;
  final TextInputType? keyboardType;
  final ValueChanged<String> onChanged;
  final Widget? trailing;

  const _LabeledField({
    required this.label,
    required this.initialValue,
    required this.onChanged,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.trailing,
  });

  @override
  State<_LabeledField> createState() => _LabeledFieldState();
}

class _LabeledFieldState extends State<_LabeledField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void didUpdateWidget(covariant _LabeledField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != _controller.text &&
        widget.initialValue != oldWidget.initialValue) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _controller,
            maxLines: widget.maxLines,
            keyboardType: widget.keyboardType,
            decoration: InputDecoration(
              hintText: widget.hint,
              suffixIcon: widget.trailing,
            ),
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}
