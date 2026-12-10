/// Web版用のスタブ実装。Web版はIndexedDBを使うためファイル操作という
/// 概念自体が存在せず、Box破損の隔離処理自体が発生しない想定のため、
/// 何もしない(呼び出し元のStorageServiceは、この関数がfalseを返した
/// 場合は何もできなかったものとして扱い、例外を投げずに処理を続ける)。
Future<bool> quarantineCorruptedBoxFiles(String name) async {
  return false;
}
