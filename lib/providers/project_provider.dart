import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/inspection_project.dart';
import '../models/inspection_item.dart';
import '../models/drawing_pdf.dart';
import '../models/pdf_marker.dart';
import '../models/place_notes.dart';
import '../services/storage_service.dart';
import '../services/pdf_service.dart';
import '../services/excel_template_service.dart';
import '../services/project_share_service.dart';

/// 現在編集中の点検案件(InspectionProject)を管理するProvider
class ProjectProvider extends ChangeNotifier {
  static const _uuid = Uuid();

  late InspectionProject _current;
  InspectionProject get current => _current;

  List<InspectionProject> get allProjects =>
      StorageService.projectsBox.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  ProjectProvider() {
    final list = StorageService.projectsBox.values.toList();
    if (list.isNotEmpty) {
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _current = list.first;
    } else {
      _current = InspectionProject.createEmpty(
        DateTime.now().millisecondsSinceEpoch.toString(),
      );
      StorageService.projectsBox.put(_current.id, _current);
    }
  }

  List<DrawingPdf> get currentPdfs {
    return _current.pdfIds
        .map((id) => StorageService.drawingsBox.get(id))
        .whereType<DrawingPdf>()
        .toList();
  }

  void selectProject(String id) {
    final p = StorageService.projectsBox.get(id);
    if (p != null) {
      _current = p;
      notifyListeners();
    }
  }

  Future<InspectionProject> createNewProject() async {
    final project = InspectionProject.createEmpty(_uuid.v4());
    await StorageService.projectsBox.put(project.id, project);
    _current = project;
    notifyListeners();
    return project;
  }

  /// 指定した案件を複製する。表紙情報・添付図面・写真・マーカーはそのまま
  /// 引き継ぎ、点検リストの「各所」「是正指示事項」の入力内容だけをクリア
  /// した新しい案件を作成して、それを現在の案件に切り替える。
  ///
  /// 図面(DrawingPdf)・マーカー(PdfMarker)は元の案件と実体を共有せず、
  /// 新しいIDで複製する(複製側で図面を削除しても元の案件に影響しないように
  /// するため)。
  Future<InspectionProject> duplicateProject(String sourceId) async {
    final source = StorageService.projectsBox.get(sourceId);
    if (source == null) return _current;

    // 図面(DrawingPdf)を実体ごと複製し、旧ID→新IDの対応表を作る
    final Map<String, String> pdfIdMap = {};
    final newPdfIds = <String>[];
    for (final oldPdfId in source.pdfIds) {
      final oldDrawing = StorageService.drawingsBox.get(oldPdfId);
      if (oldDrawing == null) continue;
      final newPdfId = _uuid.v4();
      pdfIdMap[oldPdfId] = newPdfId;
      newPdfIds.add(newPdfId);
      final newDrawing = DrawingPdf(
        id: newPdfId,
        fileName: oldDrawing.fileName,
        bytes: Uint8List.fromList(oldDrawing.bytes),
        addedAt: oldDrawing.addedAt,
        mimeType: oldDrawing.mimeType,
        meterInfoPage: oldDrawing.meterInfoPage,
        meterInfoDx: oldDrawing.meterInfoDx,
        meterInfoDy: oldDrawing.meterInfoDy,
        role: oldDrawing.role,
        cropPage: oldDrawing.cropPage,
        cropLeft: oldDrawing.cropLeft,
        cropTop: oldDrawing.cropTop,
        cropRight: oldDrawing.cropRight,
        cropBottom: oldDrawing.cropBottom,
      );
      await StorageService.drawingsBox.put(newPdfId, newDrawing);
    }

    // マーカー(PdfMarker)も実体ごと複製し、pdfIdを新しいものに付け替える
    for (final entry in pdfIdMap.entries) {
      final oldPdfId = entry.key;
      final newPdfId = entry.value;
      final oldMarkers = StorageService.markersBox.values
          .where((m) => m.pdfId == oldPdfId)
          .toList();
      for (final m in oldMarkers) {
        final newMarker = PdfMarker(
          id: _uuid.v4(),
          pdfId: newPdfId,
          pageNumber: m.pageNumber,
          dx: m.dx,
          dy: m.dy,
          number: m.number,
          note: m.note,
          createdAt: m.createdAt,
          colorValue: m.colorValue,
          size: m.size,
          markerType: m.markerType,
          shape: m.shape,
          labelDx: m.labelDx,
          labelDy: m.labelDy,
          freehandPoints: m.freehandPoints,
        );
        await StorageService.markersBox.put(newMarker.id, newMarker);
      }
    }

    final newProject = source.duplicateClearingItems(
      _uuid.v4(),
      newPdfIds: newPdfIds,
    );
    await StorageService.projectsBox.put(newProject.id, newProject);
    _current = newProject;
    notifyListeners();
    return newProject;
  }

  /// 他の端末で書き出した共有ファイル(JSON文字列)を取り込み、新しい案件として
  /// 追加して現在の案件に切り替える。表紙情報・点検リストの中身だけを取り込み、
  /// 図面・写真は含まれない(送信側の「案件を共有」機能が中身だけを書き出すため)。
  ///
  /// 取り込まれた案件は [InspectionProject.isImported] が true になり、
  /// 案件一覧で「受信」ラベルが表示されて自分で作った案件と見分けられる。
  Future<InspectionProject> importSharedProject(String jsonStr) async {
    final project = ProjectShareService.parseShareJson(jsonStr, _uuid.v4());
    await StorageService.projectsBox.put(project.id, project);
    _current = project;
    notifyListeners();
    return project;
  }

  /// 指定した案件を削除する。表紙・点検項目だけでなく、その案件に紐づく
  /// 図面・写真(DrawingPdf)、図面に付けたマーカー(PdfMarker)もすべて
  /// あわせて削除する(画像データもDrawingPdf.bytesごと削除される)。
  Future<void> deleteProject(String id) async {
    final target = StorageService.projectsBox.get(id);
    if (target != null) {
      for (final pdfId in List<String>.from(target.pdfIds)) {
        final markerKeys = StorageService.markersBox.values
            .where((m) => m.pdfId == pdfId)
            .map((m) => m.id)
            .toList();
        for (final key in markerKeys) {
          await StorageService.markersBox.delete(key);
        }
        await StorageService.drawingsBox.delete(pdfId);
      }
    }
    await StorageService.projectsBox.delete(id);
    final list = StorageService.projectsBox.values.toList();
    if (list.isEmpty) {
      _current = InspectionProject.createEmpty(_uuid.v4());
      await StorageService.projectsBox.put(_current.id, _current);
    } else if (_current.id == id) {
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _current = list.first;
    }
    notifyListeners();
  }

  Future<void> _touchAndSave() async {
    _current.updatedAt = DateTime.now();
    await _current.save();
    notifyListeners();
  }

  // ---- 表紙情報更新 ----
  Future<void> updateCoverField(void Function() mutate) async {
    mutate();
    // 工事名を案件タイトルにも反映
    if (_current.cover.constructionName.trim().isNotEmpty) {
      _current.title = _current.cover.constructionName.trim();
    }
    await _touchAndSave();
  }

  // ---- 点検項目更新 ----
  Future<void> updateItem(int no, {String? place, String? note}) async {
    final idx = _current.items.indexWhere((e) => e.no == no);
    if (idx == -1) return;
    final item = _current.items[idx];
    if (place != null) item.place = place;
    if (note != null) item.note = note;
    await _touchAndSave();
  }

  InspectionItem itemAt(int no) {
    return _current.items.firstWhere((e) => e.no == no);
  }

  /// これ以上項目を追加できるか(Excelテンプレートの上限件数まで)
  bool get canAddItem =>
      _current.items.length < ExcelTemplateService.maxItemCount;

  /// 点検項目を末尾に1件追加する
  Future<void> addItem() async {
    if (!canAddItem) return;
    _current.addItem();
    await _touchAndSave();
  }

  /// 指定した項目を削除する(No.は自動的に詰め直される)
  Future<void> removeItem(int no) async {
    _current.removeItem(no);
    await _touchAndSave();
  }

  /// 指定したNo.の行の直後に空行を1件挿入する(No.は自動的に振り直される)。
  Future<void> insertItemAfter(int no) async {
    _current.insertItemAfter(no);
    await _touchAndSave();
  }

  /// No.が[noA]の行と[noB]の行を入れ替える(内容を丸ごと交換し、No.は
  /// 自動的に振り直される)。呼び出し側(一覧の表示順)で「1つ上/下」の
  /// 行のNo.を渡すことで、フィルター表示中でも画面上の隣の行と正しく
  /// 入れ替えられるようにする。
  Future<void> swapItems(int noA, int noB) async {
    _current.swapItems(noA, noB);
    await _touchAndSave();
  }

  /// 「並び替えモード」でのドラッグ&ドロップによる移動。
  /// [oldIndex]/[newIndex]は画面上の表示順(一覧の配列インデックス)。
  Future<void> reorderItem(int oldIndex, int newIndex) async {
    _current.reorderItem(oldIndex, newIndex);
    await _touchAndSave();
  }

  // ---- PDF管理 ----

  /// 現在の案件に取り込み済みの図面の数を基準に、次に追加する図面へ
  /// 自動的に割り当てる役割タグを決める(1枚目=平面図1階、2枚目=平面図2階…)。
  /// [DrawingRole.autoAssignOrder] の範囲を超える場合は「その他」とする。
  /// 書き出し画面等で「次に取り込む図面の推奨役割」を表示する用途にも使えるよう
  /// 公開メソッドにしている。
  String autoRoleForNextDrawing() {
    final order = DrawingRole.autoAssignOrder;
    final index = _current.pdfIds.length;
    if (index < order.length) return order[index];
    return DrawingRole.other;
  }

  /// PDFを選択して追加する。選択結果(上限超え・読み込み失敗のファイル名を含む)を返す。
  Future<PdfPickResult> pickAndAddPdfs() async {
    final result = await PdfService.pickPdfs();
    if (result.pdfs.isEmpty) return result;
    for (final pdf in result.pdfs) {
      pdf.role ??= autoRoleForNextDrawing();
      await StorageService.drawingsBox.put(pdf.id, pdf);
      _current.pdfIds.add(pdf.id);
    }
    await _touchAndSave();
    return result;
  }

  /// カメラで写真を1枚撮影し、図面として追加する。サイズ上限を超えてスキップされた
  /// ファイル名を返す(通常は空)。撮影をキャンセルした場合は何も追加しない。
  Future<PdfPickResult> takePhotoAndAdd() async {
    final result = await PdfService.takePhoto();
    for (final pdf in result.pdfs) {
      pdf.role ??= autoRoleForNextDrawing();
      await StorageService.drawingsBox.put(pdf.id, pdf);
      _current.pdfIds.add(pdf.id);
    }
    if (result.pdfs.isNotEmpty) {
      await _touchAndSave();
    }
    return result;
  }

  /// 写真ライブラリから複数の写真を選択して図面として追加する。
  /// サイズ上限を超えてスキップされたファイル名を返す。
  Future<PdfPickResult> pickPhotosFromGalleryAndAdd() async {
    final result = await PdfService.pickPhotosFromGallery();
    for (final pdf in result.pdfs) {
      pdf.role ??= autoRoleForNextDrawing();
      await StorageService.drawingsBox.put(pdf.id, pdf);
      _current.pdfIds.add(pdf.id);
    }
    if (result.pdfs.isNotEmpty) {
      await _touchAndSave();
    }
    return result;
  }

  /// 元図面の一部を切り抜いた図面を新規追加する(切り抜きエディタ用)。
  ///
  /// bytes は元図面のバイト列をコピーして保持し、表示・書き出し時に
  /// 切り抜き範囲が適用される。ファイル名は「元名_役割名」(役割未設定
  /// の場合は「元名_切り抜き」)とし、一覧で見分けられるようにする。
  /// 4分割プリセットのように複数件を一括作成する場合は [specs] に
  /// 複数渡す。作成した図面と、役割が重なったため自動で未割り当てに
  /// 変更した既存図面のファイル名リストを返す。
  ///
  /// 切り抜きと同じ役割の既存図面(元図面を含む)が残っていると、Excel
  /// 書き出しでは先に追加された既存図面が優先され、切り抜きではなく
  /// 全体図が入ってしまうため、重なる既存図面の役割を自動で外す。
  Future<CropAddResult> addCroppedDrawings(
    DrawingPdf source,
    List<DrawingCropSpec> specs,
  ) async {
    final newRoles = specs.map((spec) => spec.role).whereType<String>().toSet();
    final unassignedNames = <String>[];
    if (newRoles.isNotEmpty) {
      for (final existing in currentPdfs) {
        if (existing.role != null && newRoles.contains(existing.role)) {
          existing.role = null;
          await existing.save();
          unassignedNames.add(existing.fileName);
        }
      }
    }
    final created = <DrawingPdf>[];
    for (final spec in specs) {
      final roleLabel =
          spec.role != null ? DrawingRole.labelOf(spec.role) : '切り抜き';
      final drawing = DrawingPdf(
        id: _uuid.v4(),
        fileName: _croppedFileName(source.fileName, roleLabel),
        bytes: Uint8List.fromList(source.bytes),
        addedAt: DateTime.now(),
        mimeType: source.mimeType,
        role: spec.role,
        cropPage: spec.page,
        cropLeft: spec.left.clamp(0.0, 1.0),
        cropTop: spec.top.clamp(0.0, 1.0),
        cropRight: spec.right.clamp(0.0, 1.0),
        cropBottom: spec.bottom.clamp(0.0, 1.0),
      );
      await StorageService.drawingsBox.put(drawing.id, drawing);
      _current.pdfIds.add(drawing.id);
      created.add(drawing);
    }
    if (created.isNotEmpty || unassignedNames.isNotEmpty) {
      await _touchAndSave();
    }
    return CropAddResult(created: created, unassignedNames: unassignedNames);
  }

  /// 切り抜き図面のファイル名を作る(例: 平面図.pdf → 平面図_平面図1階.pdf)。
  static String _croppedFileName(String sourceName, String suffix) {
    final dotIndex = sourceName.lastIndexOf('.');
    if (dotIndex <= 0) return '${sourceName}_$suffix';
    final base = sourceName.substring(0, dotIndex);
    final ext = sourceName.substring(dotIndex);
    return '${base}_$suffix$ext';
  }

  /// 図面の役割タグを手動で変更する(書き出し画面での手動割り当て修正用)。
  Future<void> setDrawingRole(String pdfId, String? role) async {
    final drawing = StorageService.drawingsBox.get(pdfId);
    if (drawing == null) return;
    drawing.role = role;
    await drawing.save();
    notifyListeners();
  }

  /// 指定した図面の「メーター情報(水道№・電気№)」自動表示位置を設定する
  /// (相対座標 0.0〜1.0)。表紙情報で入力した値が、このページ・位置に
  /// 「水道メーター№」(上段)「電気メーター№」(下段)として自動表示される。
  Future<void> setMeterInfoPosition(
    String pdfId, {
    required int pageNumber,
    required double dx,
    required double dy,
  }) async {
    final drawing = StorageService.drawingsBox.get(pdfId);
    if (drawing == null) return;
    drawing.meterInfoPage = pageNumber;
    drawing.meterInfoDx = dx.clamp(0.0, 1.0);
    drawing.meterInfoDy = dy.clamp(0.0, 1.0);
    await drawing.save();
    notifyListeners();
  }

  /// メーター情報の表示位置設定を解除する
  Future<void> clearMeterInfoPosition(String pdfId) async {
    final drawing = StorageService.drawingsBox.get(pdfId);
    if (drawing == null) return;
    drawing.meterInfoPage = null;
    drawing.meterInfoDx = null;
    drawing.meterInfoDy = null;
    await drawing.save();
    notifyListeners();
  }

  Future<void> removePdf(String id) async {
    // バイト列はHiveボックス内に保存されているため、ファイル削除操作は不要。
    // ボックスからエントリを削除するだけでよい。
    await StorageService.drawingsBox.delete(id);
    // このPDFに紐づくマーカーも削除
    final markerKeys = StorageService.markersBox.values
        .where((m) => m.pdfId == id)
        .map((m) => m.id)
        .toList();
    for (final key in markerKeys) {
      await StorageService.markersBox.delete(key);
    }
    _current.pdfIds.remove(id);
    await _touchAndSave();
  }

  // ---- 図面マーカー(指摘箇所番号ピン)管理 ----
  List<PdfMarker> markersForPdf(String pdfId) {
    final list = StorageService.markersBox.values
        .where((m) => m.pdfId == pdfId)
        .toList();
    list.sort((a, b) => a.number.compareTo(b.number));
    return list;
  }

  /// 現在の案件に含まれる全図面のマーカーを集めたリスト(案件全体の
  /// マーカー一覧。重複チェックや通し番号の算出に使う)。
  List<PdfMarker> markersForCurrentProject() {
    final pdfIdSet = _current.pdfIds.toSet();
    return StorageService.markersBox.values
        .where((m) => pdfIdSet.contains(m.pdfId))
        .toList();
  }

  /// 案件全体で次に振るべき番号(案件内の全図面を通した既存マーカーの
  /// 最大値+1)。[pdfId] は今後の拡張(図面ごとの特別扱い)のため引数と
  /// して残しているが、現在の実装では使用しない(常に案件全体で算出する)。
  int nextMarkerNumber([String? pdfId]) {
    final list = markersForCurrentProject();
    if (list.isEmpty) return 1;
    return list.map((m) => m.number).reduce((a, b) => a > b ? a : b) + 1;
  }

  /// 指定した番号が、案件内の他のマーカー(自分自身を除く)ですでに
  /// 使われているかどうかを調べる。手動で番号を編集する際の重複警告に使う。
  bool isMarkerNumberTaken(int number, {String? excludeMarkerId}) {
    return markersForCurrentProject().any(
      (m) => m.number == number && m.id != excludeMarkerId,
    );
  }

  Future<PdfMarker> addMarker({
    required String pdfId,
    required int pageNumber,
    required double dx,
    required double dy,
    int? number,
    int markerType = PdfMarker.typeNumber,
    int shape = PdfMarker.shapeCircle,
    int? colorValue,
    double? size,
    String note = '',
  }) async {
    final marker = PdfMarker(
      id: _uuid.v4(),
      pdfId: pdfId,
      pageNumber: pageNumber,
      dx: dx,
      dy: dy,
      number: number ?? nextMarkerNumber(pdfId),
      note: note,
      createdAt: DateTime.now(),
      markerType: markerType,
      shape: shape,
      colorValue: colorValue ?? PdfMarker.defaultColorValue,
      size: size ?? PdfMarker.defaultSize,
    );
    await StorageService.markersBox.put(marker.id, marker);
    notifyListeners();
    return marker;
  }

  /// フリーハンド(自由描画)のマーカーを追加する。
  /// [points] はページ幅・高さに対する相対座標(0.0〜1.0)の dx, dy を
  /// 交互に並べた配列([dx0, dy0, dx1, dy1, ...])。少なくとも2点(4要素)
  /// 必要で、満たさない場合は何も作成せず null を返す(タップのみ等の
  /// 誤操作を無視するため)。
  Future<PdfMarker?> addFreehandMarker({
    required String pdfId,
    required int pageNumber,
    required List<double> points,
    int? colorValue,
    double? size,
  }) async {
    if (points.length < 4) return null;
    final marker = PdfMarker(
      id: _uuid.v4(),
      pdfId: pdfId,
      pageNumber: pageNumber,
      dx: points[0],
      dy: points[1],
      number: nextMarkerNumber(pdfId),
      createdAt: DateTime.now(),
      markerType: PdfMarker.typeFreehand,
      shape: PdfMarker.shapeCircle,
      colorValue: colorValue ?? PdfMarker.defaultColorValue,
      size: size ?? PdfMarker.defaultSize,
      freehandPoints: points,
    );
    await StorageService.markersBox.put(marker.id, marker);
    notifyListeners();
    return marker;
  }

  Future<void> updateMarkerNote(String markerId, String note) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    marker.note = note;
    await marker.save();
    notifyListeners();
  }

  /// 番号を変更する(手動で番号を指定できるようにするため)
  Future<void> updateMarkerNumber(String markerId, int number) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    marker.number = number;
    await marker.save();
    notifyListeners();
  }

  /// マーカーの色・大きさ・種別・形状を変更する
  Future<void> updateMarkerStyle(
    String markerId, {
    int? colorValue,
    double? size,
    int? markerType,
    int? shape,
  }) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    if (colorValue != null) marker.colorValue = colorValue;
    if (size != null) marker.size = size;
    if (markerType != null) marker.markerType = markerType;
    if (shape != null) marker.shape = shape;
    await marker.save();
    notifyListeners();
  }

  /// タップした位置(アンカー)自体を微調整する。相対座標(0.0〜1.0)で指定。
  Future<void> updateMarkerAnchorPosition(
    String markerId,
    double dx,
    double dy,
  ) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    marker.dx = dx.clamp(0.0, 1.0);
    marker.dy = dy.clamp(0.0, 1.0);
    await marker.save();
    notifyListeners();
  }

  /// 番号ラベルの表示位置をアンカーからの相対オフセットで移動する。
  /// アンカー(タップした位置)自体は変更しない。
  Future<void> updateMarkerLabelOffset(
    String markerId,
    double labelDx,
    double labelDy,
  ) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    marker.labelDx = labelDx;
    marker.labelDy = labelDy;
    await marker.save();
    notifyListeners();
  }

  /// 番号ラベルの位置をアンカーに戻す(オフセットをリセット)
  Future<void> resetMarkerLabelOffset(String markerId) async {
    await updateMarkerLabelOffset(markerId, 0.0, 0.0);
  }

  /// フリーハンド(自由描画)マーカーの軌跡全体をドラッグで移動した際に、
  /// 新しい軌跡(相対座標のリスト)を保存する。先頭の点をアンカー(dx, dy)
  /// としても更新しておく(マーカー一覧表示等での位置参照に使うため)。
  Future<void> updateMarkerFreehandPoints(String markerId, List<double> points) async {
    final marker = StorageService.markersBox.get(markerId);
    if (marker == null) return;
    marker.freehandPoints = points;
    if (points.length >= 2) {
      marker.dx = points[0].clamp(0.0, 1.0);
      marker.dy = points[1].clamp(0.0, 1.0);
    }
    await marker.save();
    notifyListeners();
  }

  Future<void> removeMarker(String markerId) async {
    await StorageService.markersBox.delete(markerId);
    notifyListeners();
  }

  // ---- 各所ごとの是正指示事項カスタムリスト(旧API・後方互換用) ----
  List<String> notesForPlace(String place) {
    return StorageService.getNotesForPlace(place);
  }

  Future<void> saveNotesForPlace(String place, List<String> notes) async {
    await StorageService.saveNotesForPlace(place, notes);
    notifyListeners();
  }

  // ---- 各所ごとの是正指示事項候補(新API: 定型文・履歴・非表示) ----

  /// 「定型文」一覧(☆登録済みの候補)を取得する。
  List<PlaceNoteEntry> starredNotesForPlace(String place) {
    return StorageService.getStarredEntriesForPlace(place);
  }

  /// 「最近使った文章」一覧(確定済み・非表示でないもの、新しい順)を取得する。
  List<PlaceNoteEntry> recentNotesForPlace(String place) {
    return StorageService.getRecentEntriesForPlace(place);
  }

  /// 指定した各所の全エントリ(定型文・履歴・非表示すべて含む)を取得する。
  /// 候補管理画面で「過去の入力履歴」をすべて見せるために使う。
  /// 既存データは一切削除されないため、ここには古いデータ(移行済みの
  /// 旧形式データなど)もすべて含まれる。
  List<PlaceNoteEntry> allNotesForPlace(String place) {
    return StorageService.getNoteEntriesForPlace(place);
  }

  /// 点検リストの入力欄で文章が確定された(フォーカスが外れた等)タイミングで
  /// 呼び出す。定型文への自動登録は行わず、「最近使った文章」の使用日時のみ
  /// 更新する。
  Future<void> recordNoteUsed(String place, String text) async {
    await StorageService.recordNoteUsed(place, text);
    notifyListeners();
  }

  /// 文章を「定型文」として登録する(☆を付ける。同じ文章は重複登録しない)。
  /// 戻り値: 新規登録ならtrue、既に登録済み(重複)ならfalse。
  Future<bool> starNote(String place, String text) async {
    final added = await StorageService.starNote(place, text);
    notifyListeners();
    return added;
  }

  /// 定型文の並び順を1つ上下に入れ替える。
  Future<void> reorderStarredNote(
    String place,
    String text, {
    required bool moveUp,
  }) async {
    await StorageService.reorderStarredNote(place, text, moveUp: moveUp);
    notifyListeners();
  }

  /// 定型文の登録を解除する(☆を外す。文章自体は履歴に残る)。
  Future<void> unstarNote(String place, String text) async {
    await StorageService.unstarNote(place, text);
    notifyListeners();
  }

  /// 定型文の文章そのものを編集する。
  Future<void> editStarredNoteText(
    String place,
    String oldText,
    String newText,
  ) async {
    await StorageService.editStarredNoteText(place, oldText, newText);
    notifyListeners();
  }

  /// 履歴(最近使った文章)から複数の候補をまとめて非表示にする。
  Future<void> hideNotes(String place, List<String> texts) async {
    await StorageService.hideNotes(place, texts);
    notifyListeners();
  }

  // ---- 「各所」選択肢リスト管理(追加・削除・並び替え) ----
  List<String> get placeOptions => StorageService.getPlaceOptions();

  Future<void> savePlaceOptions(List<String> options) async {
    await StorageService.savePlaceOptions(options);
    notifyListeners();
  }
}

/// 切り抜き図面の追加結果。
class CropAddResult {
  /// 作成した切り抜き図面。
  final List<DrawingPdf> created;

  /// 役割が重なったため自動で未割り当てに変更した既存図面のファイル名。
  final List<String> unassignedNames;

  const CropAddResult({required this.created, required this.unassignedNames});
}
