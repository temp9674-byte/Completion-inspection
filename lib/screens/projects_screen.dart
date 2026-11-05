import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/project_provider.dart';

/// 保存済みの点検案件一覧・新規作成・削除・切り替え画面
class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final projects = provider.allProjects;

    return Scaffold(
      appBar: AppBar(title: const Text('案件一覧')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.read<ProjectProvider>().createNewProject();
          if (context.mounted) Navigator.pop(context);
        },
        icon: const Icon(Icons.add),
        label: const Text('新規案件'),
      ),
      body: projects.isEmpty
          ? const Center(child: Text('案件がありません'))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: projects.length,
              itemBuilder: (context, index) {
                final p = projects[index];
                final isCurrent = p.id == provider.current.id;
                return Card(
                  color: isCurrent ? const Color(0xFFE3F0FF) : null,
                  child: ListTile(
                    leading: Icon(
                      Icons.description,
                      color: isCurrent ? const Color(0xFF1565C0) : Colors.grey,
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            p.cover.constructionName.isEmpty
                                ? p.title
                                : p.cover.constructionName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (p.isImported) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE65100),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '受信',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      '更新: ${p.updatedAt.year}/${p.updatedAt.month}/${p.updatedAt.day} '
                      '${p.updatedAt.hour.toString().padLeft(2, '0')}:${p.updatedAt.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '各所・是正指示事項をクリアして複製',
                          icon: const Icon(
                            Icons.copy_outlined,
                            color: Color(0xFF1565C0),
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('複製確認'),
                                content: const Text(
                                  'この案件を複製しますか?\n'
                                  '表紙情報・図面・写真はそのまま引き継ぎ、\n'
                                  '「各所」「是正指示事項」の入力内容だけを\n'
                                  '空にした新しい案件を作成します。',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('キャンセル'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('複製する'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && context.mounted) {
                              await context
                                  .read<ProjectProvider>()
                                  .duplicateProject(p.id);
                              if (context.mounted) Navigator.pop(context);
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.redAccent,
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('削除確認'),
                                content: const Text('この案件を削除しますか?'),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('キャンセル'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('削除'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && context.mounted) {
                              await context
                                  .read<ProjectProvider>()
                                  .deleteProject(p.id);
                            }
                          },
                        ),
                      ],
                    ),
                    onTap: () {
                      context.read<ProjectProvider>().selectProject(p.id);
                      Navigator.pop(context);
                    },
                  ),
                );
              },
            ),
    );
  }
}
