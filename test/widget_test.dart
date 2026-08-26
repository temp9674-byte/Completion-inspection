// Basic smoke test: ensure the app builds without throwing.

import 'package:flutter_test/flutter_test.dart';

import 'package:site_inspector/main.dart';

void main() {
  testWidgets('App launches without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const SiteInspectorApp());
    await tester.pump();
  });
}
