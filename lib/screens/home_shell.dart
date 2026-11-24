import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/project_provider.dart';
import '../services/project_handover_service.dart';
import '../services/project_share_service.dart';
import '../services/web_url.dart';
import '../widgets/import_confirm_dialog.dart';
import 'cover_screen.dart';
import 'checklist_screen.dart';
import 'drawings_screen.dart';
import 'export_screen.dart';
import 'projects_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  bool _handledInitialLink = false;

  final _screens = const [
    CoverScreen(),
    ChecklistScreen(),
    DrawingsScreen(),
    ExportScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // アプリ起動直後(コールドスタート)に引き継ぎリンクで開かれていないかを確認する。
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkInitialLink());
    // アプリ起動中にリンクを開いた場合(Androidのバックグラウンド復帰など)も検知する。
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleIncomingUri,
      onError: (Object e) {
        if (kDebugMode) debugPrint('app_links error: $e');
      },
    );
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _checkInitialLink() async {
    if (_handledInitialLink) return;
    _handledInitialLink = true;
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) {
        await _handleIncomingUri(uri);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getInitialLink error: $e');
    }
  }

  Future<void> _handleIncomingUri(Uri uri) async {
    final encoded = ProjectHandoverService.extractEncodedData(uri);
    if (encoded == null) return;

    final jsonStr = ProjectHandoverService.decodeToJsonString(encoded);
    if (jsonStr == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('引き継ぎリンクの読み込みに失敗しました')),
      );
      clearHandoverQueryParam();
      return;
    }

    try {
      // 取り込み前に中身(案件名・入力済み件数)だけ確認するため、一時的に
      // パースする(このオブジェクトはまだ保存しない)。
      final preview = ProjectShareService.parseShareJson(
        jsonStr,
        '__preview__',
      );
      final projectName = preview.cover.constructionName.isNotEmpty
          ? preview.cover.constructionName
          : preview.title;
      final filledCount = ProjectHandoverService.countFilledItems(preview);

      if (!mounted) return;
      final confirmed = await showImportConfirmDialog(
        context,
        projectName: projectName,
        filledCount: filledCount,
        totalCount: preview.items.length,
      );

      clearHandoverQueryParam();

      if (!confirmed || !mounted) return;

      final provider = context.read<ProjectProvider>();
      final imported = await provider.importSharedProject(jsonStr);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('「${imported.title}」を取り込みました')),
      );
    } catch (e) {
      clearHandoverQueryParam();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('引き継ぎデータの取り込みに失敗しました: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: _screens,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.description_outlined),
            activeIcon: Icon(Icons.description),
            label: '表紙',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.checklist_outlined),
            activeIcon: Icon(Icons.checklist),
            label: '点検リスト',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.picture_as_pdf_outlined),
            activeIcon: Icon(Icons.picture_as_pdf),
            label: '図面',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.ios_share_outlined),
            activeIcon: Icon(Icons.ios_share),
            label: '書き出し',
          ),
        ],
      ),
    );
  }
}

/// 案件一覧画面への遷移ヘルパー(表紙画面のAppBarから呼び出す)
void openProjectsScreen(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const ProjectsScreen()),
  );
}
