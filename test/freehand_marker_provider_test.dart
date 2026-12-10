// ProjectProvider.addFreehandMarker / updateMarkerFreehandPoints の動作確認テスト
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:site_inspector/models/pdf_marker.dart';
import 'package:site_inspector/providers/project_provider.dart';
import 'package:site_inspector/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp('freehand_marker_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
    await StorageService.init();
  });

  tearDown(() async {
    await StorageService.placeNotesBox.deleteFromDisk();
    await StorageService.projectsBox.deleteFromDisk();
    await StorageService.drawingsBox.deleteFromDisk();
    await StorageService.markersBox.deleteFromDisk();
    await StorageService.settingsBox.deleteFromDisk();
  });

  test('addFreehandMarkerで軌跡付きのフリーハンドマーカーが作成される', () async {
    final provider = ProjectProvider();
    final points = [0.1, 0.1, 0.2, 0.2, 0.3, 0.1];

    final marker = await provider.addFreehandMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      points: points,
      colorValue: 0xFFE53935,
      size: 20.0,
    );

    expect(marker, isNotNull);
    expect(marker!.markerType, PdfMarker.typeFreehand);
    expect(marker.freehandPoints, points);
    // アンカー(dx, dy)は軌跡の先頭の点になる
    expect(marker.dx, points[0]);
    expect(marker.dy, points[1]);

    final saved = StorageService.markersBox.get(marker.id);
    expect(saved, isNotNull);
    expect(saved!.freehandPoints, points);
  });

  test('addFreehandMarkerは点が2点未満(4要素未満)の場合は作成せずnullを返す', () async {
    final provider = ProjectProvider();

    final marker = await provider.addFreehandMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      points: [0.1, 0.1],
    );

    expect(marker, isNull);
    expect(StorageService.markersBox.values, isEmpty);
  });

  test('フリーハンドマーカーも案件全体の通し番号に含まれる', () async {
    final provider = ProjectProvider();
    final project = provider.current;
    project.pdfIds.add('pdf-1');
    await project.save();

    final numberMarker = await provider.addMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.5,
      dy: 0.5,
    );
    expect(numberMarker.number, 1);

    final freehand = await provider.addFreehandMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      points: [0.1, 0.1, 0.2, 0.2],
    );
    expect(freehand!.number, 2);

    final nextNumberMarker = await provider.addMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      dx: 0.6,
      dy: 0.6,
    );
    expect(nextNumberMarker.number, 3);
  });

  test('updateMarkerFreehandPointsで軌跡全体を移動でき、アンカー位置も追従する', () async {
    final provider = ProjectProvider();
    final marker = await provider.addFreehandMarker(
      pdfId: 'pdf-1',
      pageNumber: 1,
      points: [0.1, 0.1, 0.2, 0.2],
    );

    final newPoints = [0.2, 0.3, 0.3, 0.4];
    await provider.updateMarkerFreehandPoints(marker!.id, newPoints);

    final updated = StorageService.markersBox.get(marker.id);
    expect(updated, isNotNull);
    expect(updated!.freehandPoints, newPoints);
    expect(updated.dx, newPoints[0]);
    expect(updated.dy, newPoints[1]);
  });
}
