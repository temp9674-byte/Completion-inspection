import 'package:hive_flutter/hive_flutter.dart';
import '../models/cover_info.dart';
import '../models/inspection_item.dart';
import '../models/drawing_pdf.dart';
import '../models/place_notes.dart';
import '../models/inspection_project.dart';
import '../models/pdf_marker.dart';

/// Hiveの初期化とBox管理を一元化するサービス
class StorageService {
  static const String projectsBoxName = 'projects';
  static const String placeNotesBoxName = 'place_notes';
  static const String drawingsBoxName = 'drawings';
  static const String markersBoxName = 'pdf_markers';
  static const String settingsBoxName = 'app_settings';
  static const String placeOptionsKey = 'place_options';

  static late Box<InspectionProject> projectsBox;
  static late Box<PlaceNotes> placeNotesBox;
  static late Box<DrawingPdf> drawingsBox;
  static late Box<PdfMarker> markersBox;
  static late Box settingsBox;

  static Future<void> init() async {
    await Hive.initFlutter();

    Hive.registerAdapter(CoverInfoAdapter());
    Hive.registerAdapter(InspectionItemAdapter());
    Hive.registerAdapter(DrawingPdfAdapter());
    Hive.registerAdapter(PlaceNotesAdapter());
    Hive.registerAdapter(InspectionProjectAdapter());
    Hive.registerAdapter(PdfMarkerAdapter());

    projectsBox = await Hive.openBox<InspectionProject>(projectsBoxName);
    placeNotesBox = await Hive.openBox<PlaceNotes>(placeNotesBoxName);
    drawingsBox = await Hive.openBox<DrawingPdf>(drawingsBoxName);
    markersBox = await Hive.openBox<PdfMarker>(markersBoxName);
    settingsBox = await Hive.openBox(settingsBoxName);

    // 初回起動時: 各所ごとのデフォルト是正指示事項候補を投入
    if (placeNotesBox.isEmpty) {
      for (final entry in kDefaultItemsByPlace.entries) {
        await placeNotesBox.put(
          entry.key,
          PlaceNotes(place: entry.key, notes: List<String>.from(entry.value)),
        );
      }
    }

    // 初回起動時: 「各所」選択肢リストのデフォルトを投入
    if (!settingsBox.containsKey(placeOptionsKey)) {
      await settingsBox.put(placeOptionsKey, List<String>.from(kPlaceOptions));
    }

    // 初回起動時: サンプル案件を1つ作成
    if (projectsBox.isEmpty) {
      final project = InspectionProject.createEmpty(
        DateTime.now().millisecondsSinceEpoch.toString(),
      );
      await projectsBox.put(project.id, project);
    }
  }

  /// 指定した各所の候補リストを取得(なければデフォルトから作成)
  static List<String> getNotesForPlace(String place) {
    final pn = placeNotesBox.get(place);
    if (pn != null) return pn.notes;
    return List<String>.from(kDefaultItemsByPlace[place] ?? const ['その他']);
  }

  static Future<void> saveNotesForPlace(String place, List<String> notes) async {
    await placeNotesBox.put(place, PlaceNotes(place: place, notes: notes));
  }

  /// 「各所」の選択肢一覧を取得(なければデフォルトを返す)
  static List<String> getPlaceOptions() {
    final raw = settingsBox.get(placeOptionsKey);
    if (raw is List) return raw.cast<String>();
    return List<String>.from(kPlaceOptions);
  }

  /// 「各所」の選択肢一覧を保存(追加・削除・並び替えを反映)
  static Future<void> savePlaceOptions(List<String> options) async {
    await settingsBox.put(placeOptionsKey, options);
  }
}
