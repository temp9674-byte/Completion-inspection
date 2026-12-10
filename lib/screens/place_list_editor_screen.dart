import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/project_provider.dart';

/// 「各所」選択肢リストを編集する画面
/// ここで追加・編集・削除・並び替えした内容は点検リストのドロップダウンに反映される
class PlaceListEditorScreen extends StatefulWidget {
  const PlaceListEditorScreen({super.key});

  @override
  State<PlaceListEditorScreen> createState() => _PlaceListEditorScreenState();
}

class _PlaceListEditorScreenState extends State<PlaceListEditorScreen> {
  late List<String> _places;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ProjectProvider>();
    _places = List<String>.from(provider.placeOptions);
  }

  void _save() {
    context.read<ProjectProvider>().savePlaceOptions(_places);
  }

  void _addPlace() async {
    final text = await _showEditDialog();
    if (text != null && text.trim().isNotEmpty) {
      if (_places.contains(text.trim())) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('すでに同じ名前の各所があります')),
          );
        }
        return;
      }
      setState(() => _places.add(text.trim()));
      _save();
    }
  }

  void _editPlace(int index) async {
    final text = await _showEditDialog(initial: _places[index]);
    if (text != null && text.trim().isNotEmpty) {
      final trimmed = text.trim();
      // 自分自身以外に同じ名前がすでに存在する場合は、重複登録を防ぐため警告する。
      final duplicateIndex = _places.indexWhere((p) => p == trimmed);
      if (duplicateIndex != -1 && duplicateIndex != index) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('すでに同じ名前の各所があります')),
          );
        }
        return;
      }
      setState(() => _places[index] = trimmed);
      _save();
    }
  }

  void _deletePlace(int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('削除確認'),
        content: Text('「${_places[index]}」を削除しますか?\n(この各所を使用している点検項目は選択が解除されません)'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _places.removeAt(index));
      _save();
    }
  }

  Future<String?> _showEditDialog({String? initial}) {
    final controller = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(initial == null ? '各所を追加' : '各所を編集'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '例: 玄関',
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
        title: const Text('「各所」の編集'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPlace,
        icon: const Icon(Icons.add),
        label: const Text('各所を追加'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFE3F0FF),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Text(
              'ここで編集した「各所」は、点検リストのドロップダウンに反映されます。'
              '長押し(またはドラッグハンドル)で並び順を変更できます。',
              style: TextStyle(fontSize: 13, color: Color(0xFF1565C0)),
            ),
          ),
          Expanded(
            child: _places.isEmpty
                ? const Center(child: Text('各所がありません。右下の+から追加してください'))
                : ReorderableListView.builder(
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: _places.length,
                    onReorder: (oldIndex, newIndex) {
                      setState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final item = _places.removeAt(oldIndex);
                        _places.insert(newIndex, item);
                      });
                      _save();
                    },
                    itemBuilder: (context, index) {
                      final place = _places[index];
                      return ListTile(
                        key: ValueKey('$index-$place'),
                        leading: const Icon(Icons.drag_indicator),
                        title: Text(place),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, size: 20),
                              onPressed: () => _editPlace(index),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  size: 20, color: Colors.redAccent),
                              onPressed: () => _deletePlace(index),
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
