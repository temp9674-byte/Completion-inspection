import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/place_notes.dart';
import '../providers/project_provider.dart';
import '../widgets/confirm_delete_dialog.dart';

/// 各所ごとの是正指示事項「候補」を管理する画面。
///
/// 「定型文」タブ: 新規追加・編集・削除・並び替え(上へ/下へ)ができる。
/// 「最近使った文章」タブ: これまでに使われた/登録された全ての文章を表示し、
/// 複数選択して「非表示」にできる(非表示にしても削除はされず、再度その
/// 文章を入力欄で使えばまた「最近使った文章」に戻る)。
/// どちらの操作も、既に保存されている点検記録(InspectionItem.note)の
/// 内容には一切影響しない。
///
/// [initialPlace] を省略した場合(点検リスト画面上部の「定型文を管理」から
/// 開いた場合など)は、各所の選択肢の先頭を初期表示にし、画面上部の
/// ドロップダウンでいつでも他の各所に切り替えられる。
class NoteListEditorScreen extends StatefulWidget {
  /// 最初に表示する各所。省略した場合は各所選択肢の先頭を使う。
  /// どちらの場合も、画面上部のドロップダウンでいつでも切り替えられる。
  final String? place;
  const NoteListEditorScreen({super.key, this.place});

  @override
  State<NoteListEditorScreen> createState() => _NoteListEditorScreenState();
}

class _NoteListEditorScreenState extends State<NoteListEditorScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final Set<String> _selectedForHide = {};
  bool _selectMode = false;
  late String _place;
  bool _placeInitialized = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _place = widget.place ?? '';
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _editStarredText(ProjectProvider provider, String oldText) async {
    final controller = TextEditingController(text: oldText);
    final newText = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('定型文を編集'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '例: 収納を開ける'),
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
    if (newText == null) return;
    final trimmed = newText.trim();
    if (trimmed.isEmpty || trimmed == oldText) return;
    await provider.editStarredNoteText(_place, oldText, trimmed);
  }

  Future<void> _addNewTemplate(ProjectProvider provider) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「$_place」に定型文を追加'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '例: 収納を開ける'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('登録'),
          ),
        ],
      ),
    );
    if (text == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final added = await provider.starNote(_place, trimmed);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(added ? '定型文に登録しました' : 'この文章は既に登録されています'),
      ),
    );
  }

  Future<void> _deleteStarred(ProjectProvider provider, String text) async {
    final ok = await showDeleteConfirmDialog(
      context,
      title: '削除確認',
      content: 'この定型文を削除しますか?',
    );
    if (!ok || !mounted) return;
    await runDeleteWithFeedback(
      context,
      action: () => provider.unstarNote(_place, text),
      successMessage: '定型文を削除しました',
    );
  }

  Future<void> _hideSelected(ProjectProvider provider) async {
    if (_selectedForHide.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('非表示にしますか?'),
        content: Text(
          '選択した${_selectedForHide.length}件を「最近使った文章」一覧から非表示にします。\n'
          '文章自体は削除されず、再度入力して使うと履歴に戻ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('非表示にする'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await provider.hideNotes(_place, _selectedForHide.toList());
    setState(() {
      _selectedForHide.clear();
      _selectMode = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final placeOptions = provider.placeOptions;
    if (!_placeInitialized) {
      if (_place.isEmpty || !placeOptions.contains(_place)) {
        _place = placeOptions.isNotEmpty ? placeOptions.first : _place;
      }
      _placeInitialized = true;
    }
    final dropdownOptions = [
      ...placeOptions,
      if (_place.isNotEmpty && !placeOptions.contains(_place)) _place,
    ];

    final starred = provider.starredNotesForPlace(_place);
    // 履歴タブには、非表示のものも含めた全候補を表示する(完全に消えることは
    // ないという方針を画面上でも分かるようにするため)。非表示中のものは
    // グレーアウトして区別する。
    final all = provider.allNotesForPlace(_place);
    final historyVisible = all.where((e) => !e.isHidden).toList()
      ..sort((a, b) {
        final at = a.lastUsedAt;
        final bt = b.lastUsedAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    final historyHidden = all.where((e) => e.isHidden).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('定型文を管理'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '定型文'),
            Tab(text: '最近使った文章'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (dropdownOptions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  const Text('各所: ', style: TextStyle(fontWeight: FontWeight.bold)),
                  Expanded(
                    child: DropdownButton<String>(
                      value: _place.isEmpty ? null : _place,
                      isExpanded: true,
                      items: dropdownOptions
                          .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _place = value;
                          _selectedForHide.clear();
                          _selectMode = false;
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _StarredTab(
                  starred: starred,
                  onEdit: (text) => _editStarredText(provider, text),
                  onDelete: (text) => _deleteStarred(provider, text),
                  onMoveUp: (text) => provider.reorderStarredNote(_place, text, moveUp: true),
                  onMoveDown: (text) => provider.reorderStarredNote(_place, text, moveUp: false),
                  onAdd: () => _addNewTemplate(provider),
                ),
                _HistoryTab(
                  visible: historyVisible,
                  hidden: historyHidden,
                  selectMode: _selectMode,
                  selected: _selectedForHide,
                  onToggleSelectMode: () {
                    setState(() {
                      _selectMode = !_selectMode;
                      if (!_selectMode) _selectedForHide.clear();
                    });
                  },
                  onToggleSelected: (text) {
                    setState(() {
                      if (_selectedForHide.contains(text)) {
                        _selectedForHide.remove(text);
                      } else {
                        _selectedForHide.add(text);
                      }
                    });
                  },
                  onHideSelected: () => _hideSelected(provider),
                  onStar: (text) => provider.starNote(_place, text),
                  onUnhideOne: (text) => provider.recordNoteUsed(_place, text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StarredTab extends StatelessWidget {
  final List<PlaceNoteEntry> starred;
  final void Function(String text) onEdit;
  final void Function(String text) onDelete;
  final void Function(String text) onMoveUp;
  final void Function(String text) onMoveDown;
  final VoidCallback onAdd;
  const _StarredTab({
    required this.starred,
    required this.onEdit,
    required this.onDelete,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: const Text('定型文を追加'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFFFF8E1),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Text(
              'ここで編集・削除・並び替えしても、既に保存済みの点検記録には影響しません。',
              style: TextStyle(fontSize: 13, color: Color(0xFF8D6E00)),
            ),
          ),
          Expanded(
            child: starred.isEmpty
                ? const Center(child: Text('まだ定型文がありません。右下の+から追加してください'))
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: starred.length,
                    itemBuilder: (context, index) {
                      final e = starred[index];
                      return ListTile(
                        leading: const Icon(Icons.star, color: Color(0xFFB28704)),
                        title: Text(e.text),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward, size: 18),
                              tooltip: '上へ',
                              onPressed: index == 0 ? null : () => onMoveUp(e.text),
                            ),
                            IconButton(
                              icon: const Icon(Icons.arrow_downward, size: 18),
                              tooltip: '下へ',
                              onPressed:
                                  index == starred.length - 1 ? null : () => onMoveDown(e.text),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit, size: 20),
                              tooltip: '編集',
                              onPressed: () => onEdit(e.text),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                              tooltip: '削除',
                              onPressed: () => onDelete(e.text),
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

class _HistoryTab extends StatelessWidget {
  final List<PlaceNoteEntry> visible;
  final List<PlaceNoteEntry> hidden;
  final bool selectMode;
  final Set<String> selected;
  final VoidCallback onToggleSelectMode;
  final void Function(String text) onToggleSelected;
  final VoidCallback onHideSelected;
  final void Function(String text) onStar;
  final void Function(String text) onUnhideOne;
  const _HistoryTab({
    required this.visible,
    required this.hidden,
    required this.selectMode,
    required this.selected,
    required this.onToggleSelectMode,
    required this.onToggleSelected,
    required this.onHideSelected,
    required this.onStar,
    required this.onUnhideOne,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: selectMode
          ? FloatingActionButton.extended(
              onPressed: selected.isEmpty ? null : onHideSelected,
              icon: const Icon(Icons.visibility_off),
              label: Text('非表示にする(${selected.length})'),
            )
          : null,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFE3F0FF),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'これまでに使った・登録した文章の履歴です(各所ごとに新しい順に最大10件)。'
                    '非表示にしても文章は削除されません。',
                    style: TextStyle(fontSize: 13, color: Color(0xFF1565C0)),
                  ),
                ),
                TextButton(
                  onPressed: onToggleSelectMode,
                  child: Text(selectMode ? '完了' : '選択して非表示'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 80),
              children: [
                if (visible.isEmpty && hidden.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('まだ履歴がありません')),
                  ),
                ...visible.map((e) => ListTile(
                      leading: selectMode
                          ? Checkbox(
                              value: selected.contains(e.text),
                              onChanged: (_) => onToggleSelected(e.text),
                            )
                          : Icon(
                              e.isStarred ? Icons.star : Icons.history,
                              color: e.isStarred
                                  ? const Color(0xFFB28704)
                                  : Colors.blueGrey,
                            ),
                      title: Text(e.text),
                      onTap: selectMode ? () => onToggleSelected(e.text) : null,
                      trailing: selectMode || e.isStarred
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.star_border, size: 20),
                              tooltip: '定型文に登録',
                              onPressed: () => onStar(e.text),
                            ),
                    )),
                if (hidden.isNotEmpty) ...[
                  const Divider(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      '非表示中(${hidden.length}件)',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                    ),
                  ),
                  ...hidden.map((e) => ListTile(
                        leading: Icon(Icons.visibility_off, color: Colors.grey.shade400),
                        title: Text(
                          e.text,
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                        trailing: TextButton(
                          onPressed: () => onUnhideOne(e.text),
                          child: const Text('再表示'),
                        ),
                      )),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
