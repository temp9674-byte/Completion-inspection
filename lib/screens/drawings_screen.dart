import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdfx/pdfx.dart';
import '../providers/project_provider.dart';
import '../models/drawing_pdf.dart';

/// 図面PDFの複数読み込み・一覧・プレビュー画面
class DrawingsScreen extends StatelessWidget {
  const DrawingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final pdfs = provider.currentPdfs;

    return Scaffold(
      appBar: AppBar(title: const Text('図面PDF')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.read<ProjectProvider>().pickAndAddPdfs();
        },
        icon: const Icon(Icons.add),
        label: const Text('PDFを追加'),
      ),
      body: pdfs.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.picture_as_pdf_outlined,
                      size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text('図面PDFがまだありません',
                      style: TextStyle(color: Colors.grey.shade600)),
                  const SizedBox(height: 6),
                  Text('右下の「PDFを追加」から複数選択できます',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: pdfs.length,
              itemBuilder: (context, index) {
                final pdf = pdfs[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 32),
                    title: Text(pdf.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '追加日: ${pdf.addedAt.year}/${pdf.addedAt.month}/${pdf.addedAt.day}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('削除確認'),
                            content: Text('「${pdf.fileName}」を削除しますか?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
                              ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('削除')),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          await context.read<ProjectProvider>().removePdf(pdf.id);
                        }
                      },
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => _PdfPreviewScreen(pdf: pdf)),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}

class _PdfPreviewScreen extends StatefulWidget {
  final DrawingPdf pdf;
  const _PdfPreviewScreen({required this.pdf});

  @override
  State<_PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<_PdfPreviewScreen> {
  late PdfControllerPinch _controller;

  @override
  void initState() {
    super.initState();
    _controller = PdfControllerPinch(
      document: PdfDocument.openFile(widget.pdf.filePath),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.pdf.fileName)),
      body: PdfViewPinch(controller: _controller),
    );
  }
}
