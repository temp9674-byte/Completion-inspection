import 'package:flutter/material.dart';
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

  final _screens = const [
    CoverScreen(),
    ChecklistScreen(),
    DrawingsScreen(),
    ExportScreen(),
  ];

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
