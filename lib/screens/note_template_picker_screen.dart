import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/place_notes.dart';
import '../providers/project_provider.dart';

/// 「定型文から選ぶ」ボタンから開く選択画面。
/// 「定型文」と「最近使った文章」の2グループに分けて表示し、
/// どちらを選んでもその文章が呼び出し元の入力欄に反映されるだけで、
/// 他のデータ(候補の中身・過去の点検記録)には一切影響しない。
class NoteTemplatePickerScreen extends StatelessWidget {
  final String place;
  const NoteTemplatePickerScreen({super.key, required this.place});

  Future<void> _registerFromHistory(BuildContext context, ProjectProvider provider, String text) async {
    final added = await provider.starNote(place, text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(added ? '定型文に登録しました' : 'この文章は既に登録されています')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final starred = provider.starredNotesForPlace(place);
    final recent = provider.recentNotesForPlace(place);

    return Scaffold(
      appBar: AppBar(
        title: Text('「$place」の定型文から選ぶ'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _SectionHeader(
            icon: Icons.star,
            color: Colors.amber.shade800,
            title: '定型文',
          ),
          if (starred.isEmpty)
            const _EmptyHint(text: 'まだ定型文が登録されていません。\n入力欄で［☆ 定型文に登録］を押すと、ここに表示されます。')
          else
            ...starred.map(
              (e) => _NoteTile(
                entry: e,
                icon: Icons.star,
                iconColor: Colors.amber.shade800,
                onTap: () => Navigator.pop(context, e.text),
              ),
            ),
          const Divider(height: 24),
          _SectionHeader(
            icon: Icons.history,
            color: Colors.blueGrey,
            title: '最近の入力(履歴)',
          ),
          if (recent.isEmpty)
            const _EmptyHint(text: 'まだ使用履歴がありません。\n入力した文章を確定すると、ここに表示されます。')
          else
            ...recent.map(
              (e) => _NoteTile(
                entry: e,
                icon: Icons.history,
                iconColor: Colors.blueGrey,
                onTap: () => Navigator.pop(context, e.text),
                trailing: e.isStarred
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.star_border, size: 20),
                        tooltip: '定型文に登録',
                        onPressed: () => _registerFromHistory(context, provider, e.text),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  const _SectionHeader({required this.icon, required this.color, required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  const _EmptyHint({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        text,
        style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
      ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  final PlaceNoteEntry entry;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;
  final Widget? trailing;
  const _NoteTile({
    required this.entry,
    required this.icon,
    required this.iconColor,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 18, color: iconColor),
      title: Text(entry.text),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
