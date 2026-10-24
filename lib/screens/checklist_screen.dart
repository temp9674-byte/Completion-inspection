import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/inspection_item.dart';
import '../models/inspection_project.dart';
import '../providers/project_provider.dart';
import '../services/excel_template_service.dart';
import 'note_list_editor_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final items = provider.current.items;
    final filtered = _onlyFilled
        ? items.where((e) => e.place.isNotEmpty || e.note.isNotEmpty).toList()
        : items;

    final filledCount = items.where((e) => e.place.isNotEmpty).length;
    final canAdd = provider.canAddItem;

    return Scaffold(
      appBar: AppBar(
        title: const Text('点検リスト'),
        actions: [
          IconButton(
            tooltip: '入力中の最後の行へ移動',
            icon: const Icon(Icons.vertical_align_bottom),
            onPressed: _jumpToLastEntry,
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
            icon: Icon(_onlyFilled ? Icons.filter_alt : Icons.filter_alt_outlined),
            onPressed: () => setState(() => _onlyFilled = !_onlyFilled),
          ),
        ],
      ),
      floatingActionButton: canAdd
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
          Container(
            width: double.infinity,
            color: const Color(0xFFE3F0FF),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18, color: Color(0xFF1565C0)),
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
            child: ListView.builder(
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
                                label: Text('項目を追加(現在 ${items.length} 件)'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(double.infinity, 48),
                                ),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              '項目数の上限(${ExcelTemplateService.maxItemCount}件)に達しました',
                              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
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
    // 元のExcelフォーマットの標準50件は削除不可。追加した項目のみ削除できる。
    final isRemovable = item.no > kDefaultItemCount;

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
                      color: hasPlace ? _placeColor(item.place) : Colors.grey.shade600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PlaceDropdown(item: item),
                ),
                if (isRemovable)
                  IconButton(
                    tooltip: 'この項目を削除',
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('削除確認'),
                          content: Text('項目No.${item.no}を削除しますか?\n(以降の項目の番号が詰められます)'),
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
                      if (ok == true && context.mounted) {
                        await provider.removeItem(item.no);
                      }
                    },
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
  late TextEditingController _freeTextController;
  final FocusNode _freeTextFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _freeTextController = TextEditingController(text: widget.item.note);
    _freeTextFocusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _NoteDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.note != widget.item.note &&
        _freeTextController.text != widget.item.note) {
      _freeTextController.text = widget.item.note;
    }
  }

  @override
  void dispose() {
    _freeTextFocusNode.removeListener(_onFocusChange);
    _freeTextFocusNode.dispose();
    _freeTextController.dispose();
    super.dispose();
  }

  /// 自由記述欄の入力が終わった(フォーカスが外れた)タイミングで、
  /// その文章を「各所」の候補リストに自動保存する。
  /// 既に同じ文言が候補に存在する場合や空文字の場合は何もしない。
  void _onFocusChange() {
    if (_freeTextFocusNode.hasFocus) return; // フォーカスが当たった時は無視
    final place = widget.item.place;
    if (place.isEmpty) return;
    final text = _freeTextController.text.trim();
    if (text.isEmpty) return;
    final candidates = widget.provider.notesForPlace(place);
    if (candidates.contains(text)) return;
    final updated = [...candidates, text];
    widget.provider.saveNotesForPlace(place, updated);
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
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      );
    }

    final candidates = widget.provider.notesForPlace(item.place);
    final isCustomValue = item.note.isNotEmpty && !candidates.contains(item.note);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: isCustomValue ? null : (item.note.isEmpty ? null : item.note),
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '是正指示事項',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                hint: const Text('候補から選択'),
                items: candidates
                    .map((n) => DropdownMenuItem(
                          value: n,
                          child: Text(n, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  _freeTextController.text = value;
                  widget.provider.updateItem(item.no, note: value);
                },
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '候補リストを編集',
              icon: const Icon(Icons.edit_note, color: Color(0xFF1565C0)),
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
        const SizedBox(height: 6),
        TextField(
          controller: _freeTextController,
          focusNode: _freeTextFocusNode,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '内容を直接編集(自由記述可・入力を終えると候補に自動保存されます)',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onChanged: (v) {
            widget.provider.updateItem(item.no, note: v);
          },
        ),
      ],
    );
  }
}
