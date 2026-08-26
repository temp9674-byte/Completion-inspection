import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/project_provider.dart';

/// 各所ごとの是正指示事項の候補リストを編集する画面
/// ここで追加・編集・削除した内容は次回以降のドロップダウンに反映される
class NoteListEditorScreen extends StatefulWidget {
  final String place;
  const NoteListEditorScreen({super.key, required this.place});

  @override
  State<NoteListEditorScreen> createState() => _NoteListEditorScreenState();
}

class _NoteListEditorScreenState extends State<NoteListEditorScreen> {
  late List<String> _notes;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ProjectProvider>();
    _notes = List<String>.from(provider.notesForPlace(widget.place));
  }

  void _save() {
    context.read<ProjectProvider>().saveNotesForPlace(widget.place, _notes);
  }

  void _addNote() async {
    final text = await _showEditDialog();
    if (text != null && text.trim().isNotEmpty) {
      setState(() => _notes.add(text.trim()));
      _save();
    }
  }

  void _editNote(int index) async {
    final text = await _showEditDialog(initial: _notes[index]);
    if (text != null && text.trim().isNotEmpty) {
      setState(() => _notes[index] = text.trim());
      _save();
    }
  }

  void _deleteNote(int index) {
    setState(() => _notes.removeAt(index));
    _save();
  }

  Future<String?> _showEditDialog({String? initial}) {
    final controller = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(initial == null ? '候補を追加' : '候補を編集'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: '例: 収納を開ける',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('「${widget.place}」の候補一覧'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addNote,
        icon: const Icon(Icons.add),
        label: const Text('候補を追加'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFE3F0FF),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Text(
              'ここで編集した候補は、この各所を選んだときのドロップダウンに反映されます。',
              style: TextStyle(fontSize: 13, color: Color(0xFF1565C0)),
            ),
          ),
          Expanded(
            child: _notes.isEmpty
                ? const Center(child: Text('候補がありません。右下の+から追加してください'))
                : ReorderableListView.builder(
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: _notes.length,
                    onReorder: (oldIndex, newIndex) {
                      setState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final item = _notes.removeAt(oldIndex);
                        _notes.insert(newIndex, item);
                      });
                      _save();
                    },
                    itemBuilder: (context, index) {
                      final note = _notes[index];
                      return ListTile(
                        key: ValueKey('$index-$note'),
                        leading: const Icon(Icons.drag_indicator),
                        title: Text(note),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, size: 20),
                              onPressed: () => _editNote(index),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  size: 20, color: Colors.redAccent),
                              onPressed: () => _deleteNote(index),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
