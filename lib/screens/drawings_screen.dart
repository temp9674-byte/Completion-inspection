import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdfx/pdfx.dart';
import '../providers/project_provider.dart';
import '../services/pdf_service.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import '../widgets/confirm_delete_dialog.dart';
import '../widgets/marker_annotated_image.dart';
import '../widgets/meter_info_overlay.dart';
import '../services/crop_service.dart';
import 'crop_editor_screen.dart';

/// 図面PDF・写真の複数読み込み・一覧・プレビュー画面
class DrawingsScreen extends StatelessWidget {
  const DrawingsScreen({super.key});

  /// 取り込めなかったファイルがあれば理由を表示する(無言で終わらせない)。
  void _showPickMessages(BuildContext context, PdfPickResult result) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (result.skippedTooLarge.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('容量が大きすぎるため取り込めませんでした(上限50MB): ${result.skippedTooLarge.join('、')}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
    if (result.failedToRead.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('ファイルを読み込めませんでした: ${result.failedToRead.join('、')}\nGoogle Drive等のファイルは、先に端末へダウンロードしてから追加してください。'),
          backgroundColor: Colors.redAccent,
          duration: Duration(seconds: 6),
        ),
      );
    }
  }

  Future<void> _addPdf(BuildContext context) async {
    final result = await context.read<ProjectProvider>().pickAndAddPdfs();
    if (context.mounted) _showPickMessages(context, result);
  }

  Future<void> _takePhoto(BuildContext context) async {
    try {
      final result = await context.read<ProjectProvider>().takePhotoAndAdd();
      if (context.mounted) _showPickMessages(context, result);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('カメラを起動できませんでした: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _pickPhotosFromGallery(BuildContext context) async {
    try {
      final result = await context.read<ProjectProvider>().pickPhotosFromGalleryAndAdd();
      if (context.mounted) _showPickMessages(context, result);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('写真を選択できませんでした: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showAddSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Colors.redAccent),
              title: const Text('PDFファイルを追加'),
              subtitle: const Text('図面のPDFファイルを選択します(複数選択可)'),
              onTap: () {
                Navigator.pop(sheetContext);
                _addPdf(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera, color: Color(0xFF1565C0)),
              title: const Text('カメラで撮影'),
              subtitle: const Text('現場の写真を撮影して図面として追加します'),
              onTap: () {
                Navigator.pop(sheetContext);
                _takePhoto(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF1565C0)),
              title: const Text('写真ライブラリから選択'),
              subtitle: const Text('端末に保存済みの写真を選択します(複数選択可)'),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickPhotosFromGallery(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final drawings = provider.currentPdfs;

    return Scaffold(
      appBar: AppBar(title: const Text('図面・写真')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('追加'),
      ),
      body: drawings.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.picture_as_pdf_outlined,
                      size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text('図面PDF・写真がまだありません',
                      style: TextStyle(color: Colors.grey.shade600)),
                  const SizedBox(height: 6),
                  Text('右下の「追加」からPDF・カメラ撮影・写真選択ができます',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: drawings.length,
              itemBuilder: (context, index) {
                final item = drawings[index];
                final markerCount = provider.markersForPdf(item.id).length;
                return Card(
                  child: ListTile(
                    leading: item.isImage
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              item.bytes,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            ),
                          )
                        : const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 32),
                    title: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '追加日: ${item.addedAt.year}/${item.addedAt.month}/${item.addedAt.day}'
                      '  ・${item.sizeLabel}'
                      '${item.hasCrop ? '  ・切り抜き' : ''}'
                      '${item.role != null ? '  ・${DrawingRole.labelOf(item.role)}' : ''}'
                      '${markerCount > 0 ? '  ・指摘 $markerCount件' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.crop, color: Color(0xFF1565C0)),
                          tooltip: '切り抜きを作成',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CropEditorScreen(source: item),
                              ),
                            );
                          },
                        ),
                        IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('削除確認'),
                              content: Text('「${item.fileName}」を削除しますか?\n(配置した指摘番号も削除されます)'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
                                ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
                              ],
                            ),
                          );
                          if (ok == true && context.mounted) {
                            await context.read<ProjectProvider>().removePdf(item.id);
                          }
                        },
                          ),
                      ],
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => item.isImage
                              ? _PhotoPreviewScreen(drawing: item)
                              : _PdfPreviewScreen(pdf: item),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}

/// 図面・写真上に配置したマーカー一覧をボトムシートで表示する。
/// 各マーカーに「✕」の削除ボタンを置き、確認ダイアログを経て削除する。
/// 削除しても残りのマーカーの番号は振り直さず欠番のままとし、
/// 次に追加するマーカーは最大番号+1になる(ProjectProvider.nextMarkerNumber参照)。
void showMarkerListSheet(BuildContext context, ProjectProvider provider, String pdfId) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) {
          return Consumer<ProjectProvider>(
            builder: (context, p, _) {
              final markers = p.markersForPdf(pdfId);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'マーカー一覧(${markers.length}件)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: markers.isEmpty
                        ? const Center(child: Text('マーカーがありません'))
                        : ListView.builder(
                            controller: scrollController,
                            itemCount: markers.length,
                            itemBuilder: (context, index) {
                              final m = markers[index];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: Color(m.colorValue),
                                  child: m.markerType == PdfMarker.typeNumber
                                      ? Text(
                                          '${m.number}',
                                          style: const TextStyle(color: Colors.white, fontSize: 12),
                                        )
                                      : m.markerType == PdfMarker.typeFreehand
                                          ? const Icon(Icons.edit, color: Colors.white, size: 16)
                                          : const Icon(Icons.push_pin, color: Colors.white, size: 16),
                                ),
                                title: Text('${m.pageNumber}ページ目'),
                                trailing: IconButton(
                                  icon: const Icon(Icons.close, color: Colors.redAccent),
                                  tooltip: '削除',
                                  onPressed: () async {
                                    final ok = await showDeleteConfirmDialog(
                                      context,
                                      title: '削除確認',
                                      content: 'このマーカーを削除しますか?',
                                    );
                                    if (!ok || !context.mounted) return;
                                    await runDeleteWithFeedback(
                                      context,
                                      action: () => p.removeMarker(m.id),
                                      successMessage: 'マーカーを削除しました',
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

/// AppBarに表示する「水道・電気メーター№の表示位置」設定ボタン。
/// - 未設定: タップで配置モードに入る(タップ地点に以後メーター情報を自動表示)
/// - 設定済み: アイコンの見た目を変え、タップで配置モードのON/OFF、
///   長押しで設定解除ができる。
class MeterPositionMenuButton extends StatelessWidget {
  final bool hasPosition;
  final bool placementMode;
  final VoidCallback onTogglePlacement;
  final VoidCallback onClear;

  const MeterPositionMenuButton({
    super.key,
    required this.hasPosition,
    required this.placementMode,
    required this.onTogglePlacement,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(
        hasPosition ? Icons.speed : Icons.speed_outlined,
        color: placementMode ? const Color(0xFFE53935) : null,
      ),
      tooltip: '水道・電気メーター№の表示位置',
      onSelected: (value) {
        if (value == 'toggle') onTogglePlacement();
        if (value == 'clear') onClear();
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'toggle',
          child: Row(
            children: [
              Icon(
                placementMode ? Icons.close : Icons.push_pin_outlined,
                size: 18,
                color: const Color(0xFF1565C0),
              ),
              const SizedBox(width: 10),
              Text(
                placementMode
                    ? '配置モードを終了'
                    : hasPosition
                        ? 'メーター№の位置を変更'
                        : 'メーター№の表示位置を設定',
              ),
            ],
          ),
        ),
        if (hasPosition)
          const PopupMenuItem(
            value: 'clear',
            child: Row(
              children: [
                Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                SizedBox(width: 10),
                Text('表示設定を解除'),
              ],
            ),
          ),
      ],
    );
  }
}

/// メーター位置配置モード中に表示する案内バー(MarkerModeBarの代わりに表示)
class MeterPlacementHintBar extends StatelessWidget {
  const MeterPlacementHintBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFEBEE),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.push_pin, color: Color(0xFFE53935), size: 18),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '図面をタップした位置に、水道メーター№・電気メーター№を表示します',
              style: TextStyle(fontSize: 12, color: Color(0xFFB71C1C)),
            ),
          ),
        ],
      ),
    );
  }
}

/// マーカー配置の「現在のモード」(種別・色・大きさ・形)を保持する軽量クラス
class MarkerDraftSettings {
  int markerType;
  int colorValue;
  double size;
  int shape;
  MarkerDraftSettings({
    this.markerType = PdfMarker.typeNumber,
    this.colorValue = PdfMarker.defaultColorValue,
    this.size = PdfMarker.defaultSize,
    this.shape = PdfMarker.shapeCircle,
  });
}

/// 枠外に配置する「モード選択パネル」。
/// タップで配置するマーカーの種別(番号/線のみ/レ点/○チェック)・色・大きさを
/// あらかじめ選んでおき、以降のタップはこの設定が使われる。
class MarkerModeBar extends StatefulWidget {
  final MarkerDraftSettings settings;
  final bool markerMode;
  final VoidCallback onToggleMarkerMode;
  final VoidCallback onChanged;
  const MarkerModeBar({
    super.key,
    required this.settings,
    required this.markerMode,
    required this.onToggleMarkerMode,
    required this.onChanged,
  });

  @override
  State<MarkerModeBar> createState() => _MarkerModeBarState();
}

class _MarkerModeBarState extends State<MarkerModeBar> {
  bool _expanded = false;

  static const _typeOptions = [
    (PdfMarker.typeNumber, Icons.looks_one_outlined, '番号'),
    (PdfMarker.typeLine, Icons.horizontal_rule, '線のみ'),
    (PdfMarker.typeCheckV, Icons.check, 'レ点'),
    (PdfMarker.typeHollowCircle, Icons.radio_button_unchecked, '○チェック'),
    (PdfMarker.typeFreehand, Icons.edit, 'フリーハンド'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    return Container(
      width: double.infinity,
      color: const Color(0xFFE3F0FF),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                IconButton(
                  tooltip: widget.markerMode ? '配置モード:ON' : '配置モード:OFF(表示のみ)',
                  icon: Icon(
                    widget.markerMode ? Icons.touch_app : Icons.pan_tool_alt_outlined,
                    color: const Color(0xFF1565C0),
                  ),
                  onPressed: widget.onToggleMarkerMode,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _typeOptions.map((t) {
                        final isSelected = s.markerType == t.$1;
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(t.$2, size: 15, color: isSelected ? Colors.white : const Color(0xFF1565C0)),
                                const SizedBox(width: 3),
                                Text(t.$3, style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFF1565C0),
                            onSelected: (_) {
                              setState(() => s.markerType = t.$1);
                              widget.onChanged();
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '色・大きさを調整',
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.tune,
                    color: const Color(0xFF1565C0),
                  ),
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ],
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('色', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: markerColorPalette.map((c) {
                      final isSelected = c == s.colorValue;
                      return GestureDetector(
                        onTap: () {
                          setState(() => s.colorValue = c);
                          widget.onChanged();
                        },
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? Colors.black : Colors.white,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('大きさ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 8),
                      Text('${s.size.toInt()}px', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  Slider(
                    value: s.size.clamp(PdfMarker.minSize, PdfMarker.maxSize),
                    min: PdfMarker.minSize,
                    max: PdfMarker.maxSize,
                    divisions: ((PdfMarker.maxSize - PdfMarker.minSize) / 2).round(),
                    label: '${s.size.toInt()}',
                    onChanged: (v) {
                      setState(() => s.size = v);
                      widget.onChanged();
                    },
                  ),
                  if (s.markerType == PdfMarker.typeNumber) ...[
                    const SizedBox(height: 4),
                    const Text('形', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('丸', style: TextStyle(fontSize: 12)),
                          selected: s.shape == PdfMarker.shapeCircle,
                          onSelected: (_) {
                            setState(() => s.shape = PdfMarker.shapeCircle);
                            widget.onChanged();
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('四角', style: TextStyle(fontSize: 12)),
                          selected: s.shape == PdfMarker.shapeSquare,
                          onSelected: (_) {
                            setState(() => s.shape = PdfMarker.shapeSquare);
                            widget.onChanged();
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.markerMode
                  ? (s.markerType == PdfMarker.typeFreehand
                      ? '図面・写真を指でなぞると赤ペンのように自由に描けます(なぞった線をタップで編集・削除)'
                      : '図面・写真をタップすると選択中のマーカーを配置します(ドラッグで移動できます)')
                  : 'タップアイコンで配置モードに戻ります(今はピンチで拡大縮小のみ)',
              style: const TextStyle(fontSize: 11, color: Color(0xFF1565C0)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 番号マーカーの番号を手動変更する際、案件内の他のマーカーと重複していないか
/// 確認し、重複する場合は警告ダイアログを出してから確定するかどうかを尋ねる。
Future<void> _applyMarkerNumberChange(
  BuildContext context,
  ProjectProvider provider,
  PdfMarker marker,
  int newNumber,
) async {
  if (newNumber == marker.number) return;
  if (provider.isMarkerNumberTaken(newNumber, excludeMarkerId: marker.id)) {
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('番号の重複'),
        content: Text(
          '番号「$newNumber」はこの案件内の他のマーカーですでに使われています。\n'
          'このまま重複させて変更しますか?',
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
  await provider.updateMarkerNumber(marker.id, newNumber);
}

/// PDFプレビュー画面。ページをタップすると選択中のマーカーを配置できる。
class _PdfPreviewScreen extends StatefulWidget {
  final DrawingPdf pdf;
  const _PdfPreviewScreen({required this.pdf});

  @override
  State<_PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<_PdfPreviewScreen> {
  PdfDocument? _document;
  // 切り抜き図面の場合は切り抜き対象ページに固定する
  late int _pageIndex = widget.pdf.hasCrop ? widget.pdf.cropPage! : 1; // 1始まり
  bool _loading = true;
  String? _error;
  bool _markerMode = true; // true: タップでマーカー追加 / false: 表示のみ(拡大縮小優先)
  bool _meterPlacementMode = false; // true: タップで水道・電気メーター情報の位置を指定する
  final MarkerDraftSettings _draft = MarkerDraftSettings();

  final Map<int, PdfPageImage> _renderedPages = {};

  // 切り抜き図面の場合の、切り抜き後画像とそのアスペクト比。
  // マーカー座標は切り抜き後の画像に対する相対座標として扱う。
  Uint8List? _croppedBytes;
  double? _croppedAspect;

  @override
  void initState() {
    super.initState();
    _openDocument();
  }

  Future<void> _openDocument() async {
    try {
      if (widget.pdf.bytes.isEmpty) {
        throw Exception('PDFデータが空です');
      }
      // 重要: Web版ではpdf.jsがArrayBufferの所有権を移動(transfer)させ、
      // 渡した元データを空にしてしまう仕様がある。保存されているバイト列
      // (widget.pdf.bytes)をそのまま渡すと、1回目は開けても元データが
      // 空になってしまい、2回目以降に同じPDFを開くと「PDFデータが空です」
      // エラーになる。これを防ぐため、毎回コピーを渡して元データを保護する。
      final doc = await PdfDocument.openData(Uint8List.fromList(widget.pdf.bytes));
      if (!mounted) return;
      setState(() {
        _document = doc;
        _loading = false;
      });
      await _renderPage(_pageIndex);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'PDFの読み込みに失敗しました: $e';
        _loading = false;
      });
    }
  }

  Future<void> _renderPage(int pageNumber) async {
    if (_renderedPages.containsKey(pageNumber)) return;
    final doc = _document;
    if (doc == null) return;
    final page = await doc.getPage(pageNumber);
    // 画面表示に十分な解像度でレンダリング(過大なメモリ使用を避けつつ精細に表示)
    const targetLongSide = 1600.0;
    final scale = targetLongSide / (page.width > page.height ? page.width : page.height);
    final renderWidth = page.width * scale;
    final renderHeight = page.height * scale;
    final image = await page.render(
      width: renderWidth,
      height: renderHeight,
      format: PdfPageImageFormat.png,
    );
    await page.close();
    if (image == null) return;

    // 切り抜き図面は対象ページを切り抜いた画像を表示する
    Uint8List? croppedBytes;
    double? croppedAspect;
    if (widget.pdf.hasCrop && pageNumber == widget.pdf.cropPage) {
      croppedBytes = await CropService.cropImageBytes(
        imageBytes: image.bytes,
        left: widget.pdf.cropLeft!,
        top: widget.pdf.cropTop!,
        right: widget.pdf.cropRight!,
        bottom: widget.pdf.cropBottom!,
      );
      final codec = await ui.instantiateImageCodec(croppedBytes);
      final frame = await codec.getNextFrame();
      croppedAspect = frame.image.width / frame.image.height;
      frame.image.dispose();
    }

    if (!mounted) return;
    setState(() {
      _renderedPages[pageNumber] = image;
      if (croppedBytes != null) {
        _croppedBytes = croppedBytes;
        _croppedAspect = croppedAspect;
      }
    });
  }

  @override
  void dispose() {
    _document?.close();
    super.dispose();
  }

  Future<void> _goToPage(int newPage) async {
    final doc = _document;
    if (doc == null) return;
    if (newPage < 1 || newPage > doc.pagesCount) return;
    setState(() => _pageIndex = newPage);
    await _renderPage(newPage);
  }

  Future<void> _onTapAddMarker(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    // 番号は案件全体の通し番号で自動採番し、タップで即配置する。
    // 番号を変更したい場合はマーカーをタップして編集ダイアログから行う。
    await provider.addMarker(
      pdfId: widget.pdf.id,
      pageNumber: _pageIndex,
      dx: dx,
      dy: dy,
      markerType: _draft.markerType,
      shape: _draft.shape,
      colorValue: _draft.colorValue,
      size: _draft.size,
    );
  }

  Future<void> _onTapMarker(PdfMarker marker) async {
    final provider = context.read<ProjectProvider>();

    final result = await showMarkerEditDialog(context, marker: marker);

    if (!mounted || result == null) return;
    if (result.action == 'save') {
      await provider.updateMarkerStyle(
        marker.id,
        colorValue: result.color,
        size: result.size,
        markerType: result.markerType,
        shape: result.shape,
      );
      if (result.markerType == PdfMarker.typeNumber) {
        await _applyMarkerNumberChange(context, provider, marker, result.number);
      }
    } else if (result.action == 'reset_label') {
      await provider.updateMarkerStyle(
        marker.id,
        colorValue: result.color,
        size: result.size,
        markerType: result.markerType,
        shape: result.shape,
      );
      if (result.markerType == PdfMarker.typeNumber) {
        await _applyMarkerNumberChange(context, provider, marker, result.number);
      }
      await provider.resetMarkerLabelOffset(marker.id);
    } else if (result.action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('削除確認'),
          content: const Text('このマーカーを削除しますか?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
          ],
        ),
      );
      if (ok == true && mounted) {
        await provider.removeMarker(marker.id);
      }
    }
  }

  Future<void> _onSetMeterInfoPosition(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    await provider.setMeterInfoPosition(
      widget.pdf.id,
      pageNumber: _pageIndex,
      dx: dx,
      dy: dy,
    );
    if (_meterPlacementMode && mounted) {
      setState(() => _meterPlacementMode = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('水道・電気メーター№の表示位置を設定しました')),
      );
    }
  }

  Future<void> _onAddFreehandMarker(List<double> points) async {
    final provider = context.read<ProjectProvider>();
    await provider.addFreehandMarker(
      pdfId: widget.pdf.id,
      pageNumber: _pageIndex,
      points: points,
      colorValue: _draft.colorValue,
      size: _draft.size,
    );
  }

  Future<void> _deleteThisDrawing(ProjectProvider provider) async {
    final ok = await showDeleteConfirmDialog(
      context,
      title: 'この図面・写真を削除',
      content: 'この図面・写真を削除しますか?付けたマーカーも一緒に削除されます。',
    );
    if (!ok || !mounted) return;
    final navigator = Navigator.of(context);
    await runDeleteWithFeedback(
      context,
      action: () => provider.removePdf(widget.pdf.id),
      successMessage: '図面・写真を削除しました',
    );
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final doc = _document;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pdf.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'マーカー一覧',
            icon: const Icon(Icons.list_alt),
            onPressed: () => showMarkerListSheet(context, provider, widget.pdf.id),
          ),
          MeterPositionMenuButton(
            hasPosition: widget.pdf.hasMeterInfoPosition,
            placementMode: _meterPlacementMode,
            onTogglePlacement: () {
              setState(() {
                _meterPlacementMode = !_meterPlacementMode;
                if (_meterPlacementMode) _markerMode = false;
              });
            },
            onClear: () async {
              await provider.clearMeterInfoPosition(widget.pdf.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('メーター№の表示設定を解除しました')),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'この図面・写真を削除',
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            onPressed: () => _deleteThisDrawing(provider),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : Column(
                  children: [
                    if (_meterPlacementMode)
                      const MeterPlacementHintBar()
                    else
                      MarkerModeBar(
                        settings: _draft,
                        markerMode: _markerMode,
                        onToggleMarkerMode: () => setState(() => _markerMode = !_markerMode),
                        onChanged: () => setState(() {}),
                      ),
                    Expanded(
                      child: _buildPageView(provider),
                    ),
                    if (doc != null && doc.pagesCount > 1 && !widget.pdf.hasCrop)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        color: Colors.white,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: _pageIndex > 1 ? () => _goToPage(_pageIndex - 1) : null,
                            ),
                            Text('$_pageIndex / ${doc.pagesCount} ページ'),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: _pageIndex < doc.pagesCount ? () => _goToPage(_pageIndex + 1) : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _buildPageView(ProjectProvider provider) {
    final pageImage = _renderedPages[_pageIndex];
    if (pageImage == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final markers = provider
        .markersForPdf(widget.pdf.id)
        .where((m) => m.pageNumber == _pageIndex)
        .toList();

    // 切り抜き図面は切り抜き後画像を表示する(マーカー座標も切り抜き後基準)
    if (widget.pdf.hasCrop && _croppedBytes == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final displayBytes = widget.pdf.hasCrop ? _croppedBytes! : pageImage.bytes;
    final imgW = (pageImage.width ?? 1).toDouble();
    final imgH = (pageImage.height ?? 1).toDouble();
    final aspect = widget.pdf.hasCrop ? (_croppedAspect ?? imgW / imgH) : imgW / imgH;

    final cover = provider.current.cover;
    final showMeterInfoHere =
        widget.pdf.hasMeterInfoPosition && widget.pdf.meterInfoPage == _pageIndex;

    return MarkerAnnotatedImage(
      imageBytes: displayBytes,
      aspectRatio: aspect,
      markers: markers,
      markerMode: _markerMode,
      onTapAddMarker: _onTapAddMarker,
      onTapMarker: _onTapMarker,
      onUpdateAnchor: (m, dx, dy) => provider.updateMarkerAnchorPosition(m.id, dx, dy),
      onUpdateLabelOffset: (m, dx, dy) => provider.updateMarkerLabelOffset(m.id, dx, dy),
      freehandMode: _draft.markerType == PdfMarker.typeFreehand,
      freehandColorValue: _draft.colorValue,
      freehandSize: _draft.size,
      onAddFreehandMarker: _onAddFreehandMarker,
      onUpdateFreehandPoints: (m, points) => provider.updateMarkerFreehandPoints(m.id, points),
      meterInfoPlacementMode: _meterPlacementMode,
      onSetMeterInfoPosition: _onSetMeterInfoPosition,
      meterInfoBuilder: showMeterInfoHere
          ? () => MeterInfoBox(
                waterMeterNo: cover.waterMeterNo,
                electricMeterNo: cover.electricMeterNo,
              )
          : null,
      meterInfoDx: showMeterInfoHere ? widget.pdf.meterInfoDx : null,
      meterInfoDy: showMeterInfoHere ? widget.pdf.meterInfoDy : null,
    );
  }
}

/// 写真プレビュー画面。PDFと同様にタップして選択中のマーカーを配置できる。
/// 写真は単一ページとして扱う(pageNumberは常に1)。
class _PhotoPreviewScreen extends StatefulWidget {
  final DrawingPdf drawing;
  const _PhotoPreviewScreen({required this.drawing});

  @override
  State<_PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<_PhotoPreviewScreen> {
  bool _markerMode = true;
  double _aspectRatio = 1.0;
  bool _sizeResolved = false;
  // 切り抜き図面の場合の表示用画像(切り抜き後)。null の場合は元画像。
  Uint8List? _displayBytes;
  bool _meterPlacementMode = false;
  final MarkerDraftSettings _draft = MarkerDraftSettings();

  @override
  void initState() {
    super.initState();
    _resolveImageSize();
  }

  Future<void> _resolveImageSize() async {
    try {
      // 切り抜き図面は切り抜き後画像を表示する
      // (マーカー座標も切り抜き後の画像に対する相対座標)。
      var displayBytes = widget.drawing.bytes;
      if (widget.drawing.hasCrop) {
        displayBytes = await CropService.cropImageBytes(
          imageBytes: widget.drawing.bytes,
          left: widget.drawing.cropLeft!,
          top: widget.drawing.cropTop!,
          right: widget.drawing.cropRight!,
          bottom: widget.drawing.cropBottom!,
        );
      }
      final codec = await ui.instantiateImageCodec(displayBytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();
      if (!mounted) return;
      setState(() {
        _displayBytes = displayBytes;
        _aspectRatio = width / height;
        _sizeResolved = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _sizeResolved = true); // フォールバック(正方形扱い)
    }
  }

  Future<void> _onTapAddMarker(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    // 番号は案件全体の通し番号で自動採番し、タップで即配置する。
    // 番号を変更したい場合はマーカーをタップして編集ダイアログから行う。
    await provider.addMarker(
      pdfId: widget.drawing.id,
      pageNumber: 1,
      dx: dx,
      dy: dy,
      markerType: _draft.markerType,
      shape: _draft.shape,
      colorValue: _draft.colorValue,
      size: _draft.size,
    );
  }

  Future<void> _onTapMarker(PdfMarker marker) async {
    final provider = context.read<ProjectProvider>();

    final result = await showMarkerEditDialog(context, marker: marker);

    if (!mounted || result == null) return;
    if (result.action == 'save') {
      await provider.updateMarkerStyle(
        marker.id,
        colorValue: result.color,
        size: result.size,
        markerType: result.markerType,
        shape: result.shape,
      );
      if (result.markerType == PdfMarker.typeNumber) {
        await _applyMarkerNumberChange(context, provider, marker, result.number);
      }
    } else if (result.action == 'reset_label') {
      await provider.updateMarkerStyle(
        marker.id,
        colorValue: result.color,
        size: result.size,
        markerType: result.markerType,
        shape: result.shape,
      );
      if (result.markerType == PdfMarker.typeNumber) {
        await _applyMarkerNumberChange(context, provider, marker, result.number);
      }
      await provider.resetMarkerLabelOffset(marker.id);
    } else if (result.action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('削除確認'),
          content: const Text('このマーカーを削除しますか?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
          ],
        ),
      );
      if (ok == true && mounted) {
        await provider.removeMarker(marker.id);
      }
    }
  }

  Future<void> _onSetMeterInfoPosition(double dx, double dy) async {
    final provider = context.read<ProjectProvider>();
    await provider.setMeterInfoPosition(
      widget.drawing.id,
      pageNumber: 1,
      dx: dx,
      dy: dy,
    );
    if (_meterPlacementMode && mounted) {
      setState(() => _meterPlacementMode = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('水道・電気メーター№の表示位置を設定しました')),
      );
    }
  }

  Future<void> _onAddFreehandMarker(List<double> points) async {
    final provider = context.read<ProjectProvider>();
    await provider.addFreehandMarker(
      pdfId: widget.drawing.id,
      pageNumber: 1,
      points: points,
      colorValue: _draft.colorValue,
      size: _draft.size,
    );
  }

  Future<void> _deleteThisDrawing(ProjectProvider provider) async {
    final ok = await showDeleteConfirmDialog(
      context,
      title: 'この図面・写真を削除',
      content: 'この図面・写真を削除しますか?付けたマーカーも一緒に削除されます。',
    );
    if (!ok || !mounted) return;
    final navigator = Navigator.of(context);
    await runDeleteWithFeedback(
      context,
      action: () => provider.removePdf(widget.drawing.id),
      successMessage: '図面・写真を削除しました',
    );
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final markers = provider
        .markersForPdf(widget.drawing.id)
        .where((m) => m.pageNumber == 1)
        .toList();
    final cover = provider.current.cover;
    final showMeterInfoHere = widget.drawing.hasMeterInfoPosition;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.drawing.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'マーカー一覧',
            icon: const Icon(Icons.list_alt),
            onPressed: () => showMarkerListSheet(context, provider, widget.drawing.id),
          ),
          MeterPositionMenuButton(
            hasPosition: widget.drawing.hasMeterInfoPosition,
            placementMode: _meterPlacementMode,
            onTogglePlacement: () {
              setState(() {
                _meterPlacementMode = !_meterPlacementMode;
                if (_meterPlacementMode) _markerMode = false;
              });
            },
            onClear: () async {
              await provider.clearMeterInfoPosition(widget.drawing.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('メーター№の表示設定を解除しました')),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'この図面・写真を削除',
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            onPressed: () => _deleteThisDrawing(provider),
          ),
        ],
      ),
      body: !_sizeResolved
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_meterPlacementMode)
                  const MeterPlacementHintBar()
                else
                  MarkerModeBar(
                    settings: _draft,
                    markerMode: _markerMode,
                    onToggleMarkerMode: () => setState(() => _markerMode = !_markerMode),
                    onChanged: () => setState(() {}),
                  ),
                Expanded(
                  child: MarkerAnnotatedImage(
                    imageBytes: _displayBytes ?? widget.drawing.bytes,
                    aspectRatio: _aspectRatio,
                    markers: markers,
                    markerMode: _markerMode,
                    onTapAddMarker: _onTapAddMarker,
                    onTapMarker: _onTapMarker,
                    onUpdateAnchor: (m, dx, dy) =>
                        provider.updateMarkerAnchorPosition(m.id, dx, dy),
                    onUpdateLabelOffset: (m, dx, dy) =>
                        provider.updateMarkerLabelOffset(m.id, dx, dy),
                    freehandMode: _draft.markerType == PdfMarker.typeFreehand,
                    freehandColorValue: _draft.colorValue,
                    freehandSize: _draft.size,
                    onAddFreehandMarker: _onAddFreehandMarker,
                    onUpdateFreehandPoints: (m, points) =>
                        provider.updateMarkerFreehandPoints(m.id, points),
                    meterInfoPlacementMode: _meterPlacementMode,
                    onSetMeterInfoPosition: _onSetMeterInfoPosition,
                    meterInfoBuilder: showMeterInfoHere
                        ? () => MeterInfoBox(
                              waterMeterNo: cover.waterMeterNo,
                              electricMeterNo: cover.electricMeterNo,
                            )
                        : null,
                    meterInfoDx: showMeterInfoHere ? widget.drawing.meterInfoDx : null,
                    meterInfoDy: showMeterInfoHere ? widget.drawing.meterInfoDy : null,
                  ),
                ),
              ],
            ),
    );
  }
}
