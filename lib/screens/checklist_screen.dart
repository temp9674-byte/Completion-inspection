import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/inspection_item.dart';
import '../providers/project_provider.dart';
import '../services/excel_template_service.dart';
import '../widgets/confirm_delete_dialog.dart';
import 'note_list_editor_screen.dart';
import 'note_template_picker_screen.dart';
import 'place_list_editor_screen.dart';

/// 点検リスト画面: 各項目で「各所」と「是正指示事項」を編集する(項目は50件から自由に追加可能)
class ChecklistScreen extends StatefulWidget {
  const ChecklistScreen({super.key});

  @override
  State<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends State<ChecklistScreen> {
  bool _onlyFilled = false;
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};

  // 文字入力中(TextFieldにフォーカスがある間)は true になる。
  // この間は「項目を追加」ボタンを透明にして、入力中の文字に被らないようにする。
  bool _isTextInputFocused = false;

  // 「並び替えモード」中かどうか。このモードの間だけ、行を長押しして
  // ドラッグし、好きな位置まで移動できる。通常時は移動操作を一切できない
  // ようにして、誤操作で行が動いてしまうことを防ぐ。
  bool _reorderMode = false;

  GlobalKey _keyForNo(int no) => _itemKeys.putIfAbsent(no, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    // 画面を開いた時、自動的に最後に入力した行までスクロールする
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToLastEntry());
    FocusManager.instance.addListener(_onGlobalFocusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onGlobalFocusChanged);
    _scrollController.dispose();
    super.dispose();
  }

  /// アプリ全体のフォーカス状態を監視し、文字入力欄(TextField/TextFormField)に
  /// フォーカスが当たっている間だけ _isTextInputFocused を true にする。
  /// (ドロップダウンのフォーカスでは反応させず、あくまで「文字を打っている最中」のみを検知する)
  void _onGlobalFocusChanged() {
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    final isTextInput = focusedWidget is EditableText;
    if (isTextInput != _isTextInputFocused) {
      setState(() => _isTextInputFocused = isTextInput);
    }
  }

  /// 最後に入力した行(「各所」または「是正指示事項」が入っている一番下の行)
  /// までスクロールする。何も入力されていない場合は一番下の行へ移動する。
  void _jumpToLastEntry() async {
    final provider = context.read<ProjectProvider>();
    final items = provider.current.items;
    final list = _onlyFilled
        ? items.where((e) => e.place.isNotEmpty || e.note.isNotEmpty).toList()
        : items;
    if (list.isEmpty || !_scrollController.hasClients) return;

    InspectionItem? target;
    for (final item in list.reversed) {
      if (item.place.isNotEmpty || item.note.isNotEmpty) {
        target = item;
        break;
      }
    }
    target ??= list.last;
    final targetIndex = list.indexOf(target);

    // まず全体の行数に対する割合でおおまかな位置までジャンプする
    // (カードの高さはほぼ一定のため、割合ベースの移動で十分近い位置に到達できる)
    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent > 0 && list.length > 1) {
      final ratio = targetIndex / (list.length - 1);
      await _scrollController.animateTo(
        maxExtent * ratio,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    }
    if (!mounted) return;

    // 対象行がビューポート付近まで来ていれば(ListViewのcacheExtent内で
    // 既に構築されていれば)、画面内に正確に収まるよう微調整する。
    // まだ構築されていない場合は、上記の割合ベース移動で十分近い位置に
    // 到達しているとみなし、そのままにする(余計なタイマーは使わない)。
    final ctx = _keyForNo(target.no).currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
        alignment: 0.1,
      );
    }
  }

  void _enterReorderMode() {
    setState(() {
      _reorderMode = true;
      // 並び替え中はNo.とリスト上の位置が1対1になるよう、フィルターを解除する
      // (フィルター中だと「上から何番目」が実際のデータ上の位置とズレるため)
      _onlyFilled = false;
    });
  }

  void _exitReorderMode() {
    setState(() => _reorderMode = false);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final items = provider.current.items;
    final filtered = (!_reorderMode && _onlyFilled)
        ? items.where((e) => e.place.isNotEmpty || e.note.isNotEmpty).toList()
        : items;

    final filledCount = items.where((e) => e.place.isNotEmpty).length;
    final canAdd = provider.canAddItem;

    return Scaffold(
      appBar: AppBar(
        title: Text(_reorderMode ? '並び替えモード' : '点検リスト'),
        actions: _reorderMode
            ? [
                TextButton.icon(
                  onPressed: _exitReorderMode,
                  icon: const Icon(Icons.check, color: Colors.white),
                  label: const Text(
                    '完了',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ]
            : [
                IconButton(
                  tooltip: '並び替えモード(長押しでドラッグして移動)',
                  icon: const Icon(Icons.swap_vert),
                  onPressed: _enterReorderMode,
                ),
                IconButton(
                  tooltip: '入力中の最後の行へ移動',
                  icon: const Icon(Icons.vertical_align_bottom),
                  onPressed: _jumpToLastEntry,
                ),
                IconButton(
                  tooltip: '定型文を管理',
                  icon: const Icon(Icons.star_outline),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const NoteListEditorScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: '「各所」を編集',
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PlaceListEditorScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: _onlyFilled ? 'すべて表示' : '入力済みのみ表示',
                  icon: Icon(
                    _onlyFilled ? Icons.filter_alt : Icons.filter_alt_outlined,
                  ),
                  onPressed: () => setState(() => _onlyFilled = !_onlyFilled),
                ),
              ],
      ),
      floatingActionButton: (!_reorderMode && canAdd)
          ? AnimatedOpacity(
              opacity: _isTextInputFocused ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 150),
              // 文字入力中はタップも無効化し、誤って裏の文字をタップしてしまわないようにする
              child: IgnorePointer(
                ignoring: _isTextInputFocused,
                child: FloatingActionButton.extended(
                  onPressed: () async {
                    await provider.addItem();
                    // 追加後、末尾までスクロールできるようにフィルターを解除
                    if (_onlyFilled) setState(() => _onlyFilled = false);
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('項目を追加'),
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          if (_reorderMode)
            Container(
              width: double.infinity,
              color: const Color(0xFFFFF3E0),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: const Row(
                children: [
                  Icon(Icons.drag_handle, size: 18, color: Color(0xFFBF6000)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '右端の「≡」を長押ししたまま、動かしたい位置までドラッグしてください。',
                      style: TextStyle(fontSize: 13, color: Color(0xFFBF6000)),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              color: const Color(0xFFE3F0FF),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Color(0xFF1565C0),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '入力済み $filledCount / ${items.length} 件',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1565C0),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '各所をタップして選択',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _reorderMode
                ? ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
                    buildDefaultDragHandles: false,
                    itemCount: filtered.length,
                    onReorder: (oldIndex, newIndex) {
                      provider.reorderItem(oldIndex, newIndex);
                    },
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return _ReorderableItemTile(
                        key: _keyForNo(item.no),
                        item: item,
                        index: index,
                      );
                    },
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(0, 8, 0, 90),
                    itemCount: filtered.length + 1,
                    itemBuilder: (context, index) {
                      if (index == filtered.length) {
                        // リスト末尾: 項目追加カード
                        // 入力中(フォーカス中)は透明にして、文字入力の視認性を優先する
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                          child: canAdd
                              ? AnimatedOpacity(
                                  opacity: _isTextInputFocused ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 150),
                                  child: IgnorePointer(
                                    ignoring: _isTextInputFocused,
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        await provider.addItem();
                                      },
                                      icon: const Icon(Icons.add),
                                      label: Text(
                                        '項目を追加(現在 ${items.length} 件)',
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(
                                          double.infinity,
                                          48,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : Center(
                                  child: Text(
                                    '項目数の上限(${ExcelTemplateService.maxItemCount}件)に達しました',
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                        );
                      }
                      final item = filtered[index];
                      return _ChecklistItemCard(
                        key: _keyForNo(item.no),
                        item: item,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 並び替えモード中に表示する簡易行。長押しでドラッグして移動できる
/// ハンドル(≡アイコン)以外は編集操作を一切できないようにして、
/// 誤操作で内容が変わったり移動してしまったりしないようにする。
class _ReorderableItemTile extends StatelessWidget {
  final InspectionItem item;
  final int index;
  const _ReorderableItemTile({
    super.key,
    required this.item,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    final hasPlace = item.place.isNotEmpty;
    final subtitle = [
      if (hasPlace) item.place,
      if (item.note.isNotEmpty) item.note,
    ].join(' / ');

    return Card(
      key: ValueKey('reorder_${item.no}'),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: hasPlace ? const Color(0xFFE3F0FF) : Colors.grey.shade200,
            shape: BoxShape.circle,
          ),
          child: Text(
            '${item.no}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: hasPlace ? const Color(0xFF1565C0) : Colors.grey.shade600,
            ),
          ),
        ),
        title: Text(
          subtitle.isEmpty ? '(未入力)' : subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: subtitle.isEmpty ? Colors.grey.shade500 : null,
          ),
        ),
        trailing: ReorderableDelayedDragStartListener(
          index: index,
          child: Container(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.drag_handle, color: Colors.grey.shade700),
          ),
        ),
      ),
    );
  }
}

class _ChecklistItemCard extends StatelessWidget {
  final InspectionItem item;
  const _ChecklistItemCard({super.key, required this.item});

  Color _placeColor(String place) {
    const colors = {
      '外': Color(0xFF66BB6A),
      'LDK': Color(0xFFFFA726),
      'UB': Color(0xFF29B6F6),
      '洗面': Color(0xFF26C6DA),
      '洋1': Color(0xFFAB47BC),
      '洋2': Color(0xFF7E57C2),
      '洋3': Color(0xFF5C6BC0),
      '寝室': Color(0xFFEC407A),
      '小屋裏': Color(0xFF8D6E63),
      '床下': Color(0xFF78909C),
      'ユーティリティ': Color(0xFFFF7043),
    };
    return colors[place] ?? Colors.grey;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<ProjectProvider>();
    final hasPlace = item.place.isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hasPlace
                        ? _placeColor(item.place).withValues(alpha: 0.15)
                        : Colors.grey.shade200,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${item.no}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: hasPlace
                          ? _placeColor(item.place)
                          : Colors.grey.shade600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _PlaceDropdown(item: item)),
                PopupMenuButton<String>(
                  tooltip: 'その他の操作',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) async {
                    if (value == 'insert') {
                      await provider.insertItemAfter(item.no);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('この行の下に空行を挿入しました')),
                      );
                    } else if (value == 'delete') {
                      final ok = await showDeleteConfirmDialog(
                        context,
                        title: '削除確認',
                        content: 'この項目を削除しますか?入力した内容は元に戻せません。',
                      );
                      if (ok && context.mounted) {
                        await runDeleteWithFeedback(
                          context,
                          action: () => provider.removeItem(item.no),
                          successMessage: '項目を削除しました',
                        );
                      }
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'insert',
                      child: ListTile(
                        leading: Icon(Icons.playlist_add),
                        title: Text('この行の下に空行を挿入'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                        ),
                        title: Text('この項目を削除'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            _NoteDropdown(item: item, provider: provider),
          ],
        ),
      ),
    );
  }
}

class _PlaceDropdown extends StatelessWidget {
  final InspectionItem item;
  const _PlaceDropdown({required this.item});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final options = provider.placeOptions;
    // 既存データに保存されている値が現在の選択肢一覧に無い場合(削除済み等)も
    // 表示上は選べるように選択肢へ追加しておく
    final dropdownOptions = [
      ...options,
      if (item.place.isNotEmpty && !options.contains(item.place)) item.place,
    ];
    return DropdownButtonFormField<String>(
      initialValue: item.place.isEmpty ? null : item.place,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: '各所',
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      hint: const Text('各所を選択'),
      items: dropdownOptions
          .map((p) => DropdownMenuItem(value: p, child: Text(p)))
          .toList(),
      onChanged: (value) async {
        if (value == null) return;
        // 同じ値を選び直しただけ(誤タップでドロップダウンを開いて同じ項目を
        // 選んだ場合など)は何もしない。これにより誤操作で内容が消えるのを防ぐ。
        if (value == item.place) return;

        // 既に是正指示事項が入力済みの状態で「各所」を別の値に変更しようとした
        // 場合は、内容が消えてしまうことを事前に確認する。
        if (item.note.isNotEmpty) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('各所の変更確認'),
              content: Text(
                '「各所」を「$value」に変更すると、入力済みの是正指示事項\n'
                '「${item.note}」\n'
                'が消去されます。変更してよろしいですか?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('キャンセル'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('変更する'),
                ),
              ],
            ),
          );
          if (ok != true) return;
        }

        // 各所が変わったら是正指示事項は一旦リセット(新しい候補に合わせる)
        provider.updateItem(item.no, place: value, note: '');
      },
    );
  }
}

class _NoteDropdown extends StatefulWidget {
  final InspectionItem item;
  final ProjectProvider provider;
  const _NoteDropdown({required this.item, required this.provider});

  @override
  State<_NoteDropdown> createState() => _NoteDropdownState();
}

class _NoteDropdownState extends State<_NoteDropdown> {
  late TextEditingController _noteController;
  final FocusNode _noteFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.item.note);
    _noteFocusNode.addListener(_onFocusChange);
    // 「定型文に登録」ボタンの有効/無効(空欄かどうか)を即時反映するため監視する
    _noteController.addListener(_onTextChanged);
  }

  void _onTextChanged() => setState(() {});

  @override
  void didUpdateWidget(covariant _NoteDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.note != widget.item.note &&
        _noteController.text != widget.item.note) {
      _noteController.text = widget.item.note;
    }
  }

  @override
  void dispose() {
    _noteFocusNode.removeListener(_onFocusChange);
    _noteFocusNode.dispose();
    _noteController.removeListener(_onTextChanged);
    _noteController.dispose();
    super.dispose();
  }

  /// 入力欄のフォーカスが外れた(入力が確定した)タイミングで、
  /// 「最近使った文章」の使用日時だけを更新する。
  /// 定型文への自動登録は一切行わない(☆ボタンを押した時だけ登録される)。
  void _onFocusChange() {
    if (_noteFocusNode.hasFocus) return; // フォーカスが当たった時は無視
    final place = widget.item.place;
    if (place.isEmpty) return;
    final text = _noteController.text.trim();
    if (text.isEmpty) return;
    widget.provider.recordNoteUsed(place, text);
  }

  Future<void> _openTemplatePicker() async {
    final place = widget.item.place;
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => NoteTemplatePickerScreen(place: place)),
    );
    if (selected == null || !mounted) return;

    final existing = _noteController.text;
    String finalText = selected;

    // 入力済みの是正指示事項がある場合は、追記/置き換え/キャンセルを確認する
    if (existing.trim().isNotEmpty) {
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('定型文の挿入'),
          content: Text(
            '入力済みの是正指示事項があります。\n'
            '「$selected」\n'
            'をどのように反映しますか?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'append'),
              child: const Text('追記する'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, 'replace'),
              child: const Text('置き換える'),
            ),
          ],
        ),
      );
      if (action == null || action == 'cancel' || !mounted) return;
      if (action == 'append') {
        finalText = '$existing\n$selected';
      }
    }

    _noteController.text = finalText;
    _noteController.selection = TextSelection.collapsed(
      offset: finalText.length,
    );
    widget.provider.updateItem(widget.item.no, note: finalText);
    widget.provider.recordNoteUsed(place, finalText);
  }

  Future<void> _registerAsTemplate() async {
    final place = widget.item.place;
    final text = _noteController.text.trim();
    if (text.isEmpty) return;
    final added = await widget.provider.starNote(place, text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(added ? '定型文に登録しました' : 'この文章は既に「$place」の定型文に登録されています'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final hasPlace = item.place.isNotEmpty;

    if (!hasPlace) {
      return Opacity(
        opacity: 0.5,
        child: TextField(
          enabled: false,
          decoration: InputDecoration(
            labelText: '是正指示事項',
            isDense: true,
            hintText: '先に各所を選択してください',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _noteController,
          focusNode: _noteFocusNode,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: '是正指示事項',
            isDense: true,
            hintText: '内容を入力(自由記述)',
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onChanged: (v) {
            widget.provider.updateItem(item.no, note: v);
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: _openTemplatePicker,
              icon: const Icon(Icons.list_alt, size: 18),
              label: const Text('定型文から選ぶ'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            OutlinedButton.icon(
              onPressed: _noteController.text.trim().isEmpty
                  ? null
                  : _registerAsTemplate,
              icon: const Icon(
                Icons.star_border,
                size: 18,
                color: Color(0xFFB28704),
              ),
              label: const Text('定型文に登録'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB28704),
                disabledForegroundColor: Colors.grey.shade400,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            IconButton(
              tooltip: '候補を管理(定型文の編集・履歴の非表示など)',
              icon: const Icon(
                Icons.settings_outlined,
                size: 20,
                color: Color(0xFF1565C0),
              ),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => NoteListEditorScreen(place: item.place),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
