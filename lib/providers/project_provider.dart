import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/inspection_project.dart';
import '../models/inspection_item.dart';
import '../models/drawing_pdf.dart';
import '../services/storage_service.dart';
import '../services/pdf_service.dart';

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
    final project = InspectionProject.createEmpty(
      _uuid.v4(),
    );
    await StorageService.projectsBox.put(project.id, project);
    _current = project;
    notifyListeners();
    return project;
  }

  Future<void> deleteProject(String id) async {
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

  // ---- PDF管理 ----
  Future<void> pickAndAddPdfs() async {
    final pdfs = await PdfService.pickAndSavePdfs();
    if (pdfs.isEmpty) return;
    for (final pdf in pdfs) {
      await StorageService.drawingsBox.put(pdf.id, pdf);
      _current.pdfIds.add(pdf.id);
    }
    await _touchAndSave();
  }

  Future<void> removePdf(String id) async {
    final pdf = StorageService.drawingsBox.get(id);
    if (pdf != null) {
      await PdfService.deleteFile(pdf.filePath);
      await StorageService.drawingsBox.delete(id);
    }
    _current.pdfIds.remove(id);
    await _touchAndSave();
  }

  // ---- 各所ごとの是正指示事項カスタムリスト ----
  List<String> notesForPlace(String place) {
    return StorageService.getNotesForPlace(place);
  }

  Future<void> saveNotesForPlace(String place, List<String> notes) async {
    await StorageService.saveNotesForPlace(place, notes);
    notifyListeners();
  }
}
