import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// かんたん操作マニュアル画面
///
/// アプリの基本的な使い方、Excelへの変換方法、Excelファイルの共有方法、
/// 図面・写真へのマーカー付け、メーター№自動表示機能などをまとめた
/// ヘルプドキュメント。
class ManualScreen extends StatelessWidget {
  const ManualScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('使い方マニュアル')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
        children: [
          const _IntroCard(),
          const SizedBox(height: 16),
          _ManualSection(
            icon: Icons.format_list_numbered,
            iconColor: const Color(0xFF1565C0),
            title: '① 基本的な使い方の流れ',
            initiallyExpanded: true,
            children: const [
              _StepTile(
                number: '1',
                title: '「表紙」タブで工事情報を入力',
                body: '工事名・工事№・検査日・水道メーター№・電気メーター№など、'
                    '点検票の表紙に記載する情報を入力します。',
              ),
              _StepTile(
                number: '2',
                title: '「点検リスト」タブで点検項目を入力',
                body: '各項目の点検箇所・判定・是正指示事項などを入力します。',
              ),
              _StepTile(
                number: '3',
                title: '「図面」タブで図面・写真を取り込み、マーカーを配置',
                body: '図面PDFや現場写真を追加し、番号・線・チェックなどの'
                    'マーカーを書き込みます。',
              ),
              _StepTile(
                number: '4',
                title: '「書き出し」タブでExcelに変換・共有',
                body: '入力した内容をExcel(.xlsx)ファイルに変換し、'
                    '他の人に共有したりパソコンで確認したりできます。',
              ),
            ],
          ),
          _ManualSection(
            icon: Icons.table_chart,
            iconColor: const Color(0xFF2E7D32),
            title: '② Excel(.xlsx)への変換方法',
            children: [
              const _StepTile(
                number: '1',
                title: '下部メニューの「書き出し」タブを開く',
                body: '画面下部のナビゲーションバーから「書き出し」アイコンをタップします。',
              ),
              const _StepTile(
                number: '2',
                title: '内容を確認する',
                body: '工事名・工事№・検査日・点検項目の入力状況・添付図面の件数が'
                    '表示されるので、間違いがないか確認します。',
              ),
              const _StepTile(
                number: '3',
                title: 'ボタンをタップして変換する',
                body: '目的に合わせて次の3つのボタンから選びます。',
              ),
              const _ButtonExplainCard(
                icon: Icons.table_chart,
                title: 'Excel(.xlsx)として書き出す・共有',
                body: '点検リストの内容だけをExcelファイルに変換します。\n'
                    'いちばんシンプルな方法で、Excelファイル1つだけが作成されます。',
              ),
              const _ButtonExplainCard(
                icon: Icons.folder_zip_outlined,
                title: 'Excel + 図面・写真をまとめて共有(ZIP)',
                body: 'Excelファイルと、添付した図面・写真(マーカー書き込み済み)を'
                    '1つのZIPファイルにまとめて書き出します。\n'
                    '資料一式をまとめて相手に送りたいときに便利です。',
              ),
              const _ButtonExplainCard(
                icon: Icons.picture_as_pdf_outlined,
                title: '図面・写真だけを書き出す',
                body: 'Excelを含めず、マーカーを書き込んだ図面・写真だけを'
                    '書き出します(複数ある場合はZIPにまとまります)。',
              ),
              const SizedBox(height: 4),
              const _NoteCard(
                text: '図面・写真に配置した番号・線・チェック・メーター№などの'
                    'マーカーは、書き出し時に画像へ「焼き込み」されます。'
                    'そのため、Excelや画像を開いた相手の端末にこのアプリが'
                    '入っていなくても、そのまま内容を確認できます。',
              ),
            ],
          ),
          _ManualSection(
            icon: Icons.ios_share,
            iconColor: const Color(0xFFE65100),
            title: '③ Excelファイルを他の人へ共有する方法',
            children: [
              _PlatformExplainCard(
                icon: Icons.language,
                platform: 'Webブラウザで使っている場合',
                color: const Color(0xFF1565C0),
                steps: const [
                  'ボタンをタップすると、ブラウザの「ダウンロード」機能で'
                      'Excel(またはZIP)ファイルがパソコン・スマホ内に保存されます。',
                  '保存先は端末の「ダウンロード」フォルダが一般的です'
                      '(ブラウザの設定により異なります)。',
                  'ダウンロードしたファイルを、メールに添付したり、'
                      'チャットツール(LINE・Teams・Slackなど)やクラウドストレージ'
                      '(Google Drive・OneDriveなど)にアップロードして共有します。',
                ],
              ),
              const SizedBox(height: 10),
              _PlatformExplainCard(
                icon: Icons.phone_android,
                platform: 'Androidアプリで使っている場合',
                color: const Color(0xFF2E7D32),
                steps: const [
                  'ボタンをタップすると、Android標準の「共有」メニューが'
                      '自動で開きます。',
                  '共有メニューの中から、送りたい相手やアプリ'
                      '(メール・LINE・Google Drive・Teamsなど)を選びます。',
                  '選んだアプリにExcelファイルがそのまま添付されるので、'
                      '宛先を指定して送信します。',
                ],
              ),
              const SizedBox(height: 4),
              const _NoteCard(
                text: '共有先に迷ったときは、まず「Google Drive」や「OneDrive」'
                    'などのクラウドストレージにファイルを保存し、'
                    'そのファイルの共有リンクを相手に送る方法もおすすめです。',
              ),
            ],
          ),
          _ManualSection(
            icon: Icons.edit_location_alt_outlined,
            iconColor: const Color(0xFF6A1B9A),
            title: '④ 図面・写真へのマーカーの付け方',
            children: const [
              _StepTile(
                number: '1',
                title: '「図面」タブで対象の図面・写真を開く',
                body: '一覧から確認したい図面または写真をタップします。',
              ),
              _StepTile(
                number: '2',
                title: '右上のマーカーアイコンでマーカーモードに切り替える',
                body: '番号・直線・チェックマークなど、使いたいマーカーの'
                    '種類を選びます。',
              ),
              _StepTile(
                number: '3',
                title: '図面上をタップしてマーカーを配置',
                body: '配置したマーカーは指でドラッグして位置を調整できます。'
                    '不要なマーカーは長押しなどで削除できます。',
              ),
            ],
          ),
          _ManualSection(
            icon: Icons.speed,
            iconColor: const Color(0xFFE53935),
            title: '⑤ 水道・電気メーター№の自動表示機能',
            children: [
              const _StepTile(
                number: '1',
                title: 'あらかじめ「表紙」タブでメーター№を入力',
                body: '「表紙」タブの水道メーター№・電気メーター№の欄に'
                    '番号を入力しておきます。',
              ),
              const _StepTile(
                number: '2',
                title: '図面・写真の画面でメーターアイコン(速度計マーク)をタップ',
                body: '右上のメーターアイコンのメニューから「配置する/位置を変更する」'
                    'を選びます。',
              ),
              const _StepTile(
                number: '3',
                title: 'メーターが写っている位置をタップ',
                body: '図面・写真の中でメーターが写っている(赤丸で示したい)'
                    '位置をタップすると、水道メーター№(上段)・電気メーター№'
                    '(下段)がまとめて表示されます。',
              ),
              const _StepTile(
                number: '4',
                title: '位置の微調整・削除',
                body: '表示されたボックスは指でドラッグして位置を調整できます。'
                    '表示を消したいときは、メーターアイコンのメニューから'
                    '「削除する」を選びます。',
              ),
              const SizedBox(height: 4),
              const _NoteCard(
                text: 'この水道・電気メーター№の表示も、Excel書き出し時には'
                    '画像に焼き込まれるので、そのまま相手に共有できます。',
              ),
            ],
          ),
          _ManualSection(
            icon: Icons.help_outline,
            iconColor: Colors.grey.shade700,
            title: '⑥ よくある質問・困ったときは',
            children: const [
              _FaqTile(
                q: 'Excelファイルを開くとドロップダウン(選択式の項目)が使えますか?',
                a: 'はい。出力されるExcelファイルは元の点検票フォーマットを'
                    'そのまま引き継いでいるため、パソコンのExcelで開くと'
                    '判定・是正指示事項などのドロップダウンもそのまま利用できます。',
              ),
              _FaqTile(
                q: '書き出しボタンを押しても反応がありません。',
                a: '図面の枚数や写真のサイズによっては、マーカーの焼き込み処理に'
                    '数秒〜数十秒かかることがあります。画面下部に'
                    '「書き出し処理中です」と表示されている間はそのままお待ちください。',
              ),
              _FaqTile(
                q: 'ダウンロードしたファイルがどこに保存されたか分かりません(Web版)。',
                a: 'お使いのブラウザの「ダウンロード」フォルダ、または'
                    'ブラウザの設定画面にある「ダウンロード履歴」から確認できます。',
              ),
              _FaqTile(
                q: '入力した内容は自動で保存されますか?',
                a: 'はい。入力した内容は端末内に自動的に保存されます。'
                    'アプリを閉じても、次回開いたときに続きから編集できます。',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFFEFF5FF),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.menu_book, color: Color(0xFF1565C0)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '気になる項目をタップすると詳しい説明が開きます。\n'
                '現在このアプリは ${kIsWeb ? "Webブラウザ" : "Androidアプリ"} で'
                '動作しています。',
                style: TextStyle(color: Colors.grey.shade800, fontSize: 13.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManualSection extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;

  const _ManualSection({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.children,
    this.initiallyExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          leading: Icon(icon, color: iconColor),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  final String number;
  final String title;
  final String body;
  const _StepTile({required this.number, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(top: 1),
            decoration: const BoxDecoration(
              color: Color(0xFF1565C0),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              number,
              style: const TextStyle(
                  color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 3),
                Text(body,
                    style: TextStyle(
                        color: Colors.grey.shade700, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ButtonExplainCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _ButtonExplainCard({required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: Colors.grey.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 4),
                Text(body,
                    style: TextStyle(
                        color: Colors.grey.shade700, fontSize: 12.5, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformExplainCard extends StatelessWidget {
  final IconData icon;
  final String platform;
  final Color color;
  final List<String> steps;
  const _PlatformExplainCard({
    required this.icon,
    required this.platform,
    required this.color,
    required this.steps,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Text(platform,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13.5, color: color)),
            ],
          ),
          const SizedBox(height: 8),
          ...steps.asMap().entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${e.key + 1}. ',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5, color: color)),
                    Expanded(
                      child: Text(e.value,
                          style: TextStyle(
                              color: Colors.grey.shade800, fontSize: 12.5, height: 1.4)),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  final String text;
  const _NoteCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFFE082)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline, size: 18, color: Color(0xFFF9A825)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    color: Colors.grey.shade800, fontSize: 12.5, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class _FaqTile extends StatelessWidget {
  final String q;
  final String a;
  const _FaqTile({required this.q, required this.a});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Q. ',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1565C0))),
              Expanded(
                child: Text(q,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('A. ',
                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey.shade600)),
                Expanded(
                  child: Text(a,
                      style: TextStyle(
                          color: Colors.grey.shade700, fontSize: 13, height: 1.4)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
