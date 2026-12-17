import Foundation

/// 文字起こし完了直後のパネル (ContentView の完了行) から、ライブラリの
/// «コピー・書き出し» へ渡すための規則 (issue #706)。UI を持たない純粋な判定と
/// 文言だけにする — セルフテスト (SelfTestTranscriptHandoff) が合成入力で縛れるように。
///
/// «全文をコピー» と書き出し (.txt / .srt / .vtt) の本体はライブラリの詳細
/// (LibraryWindow — LibraryTranscriptExport) にだけ置く。完了行に同じ UI を複製すると
/// 2 箇所の挙動と計測 (transcript_copy / transcript_export) を揃え続ける手間が生じる
/// ため、完了行からは «この録画を選んだ状態でライブラリを開く» 導線だけを出す
@MainActor
enum TranscriptHandoff {

    /// «この録画を選んだ状態でライブラリを開ける» とき、開くべき録画の URL。
    /// 開けない (リンクが空振りする) ときは nil — 完了行の «コピー・書き出し» を出さない。
    ///
    /// ライブラリは **今の保存先の直下** だけを走査する (LibraryStore.scan)。別フォルダの
    /// 録画 (保存先を変えたあと、パネルからの取り込みなど) を reveal しても一覧にその
    /// 録画が無く、«何も選ばれていない» 状態で開くだけになるため、着地できないリンクは
    /// 出さない。判定と正規化 (末尾 «/»・symlink) はライブラリ自身の静的関数に任せて
    /// 複製しない — 判定がずれると «リンクはあるのに選ばれない» が生まれる
    static func revealTarget(recordingURL: URL, outputDirectory: URL) -> URL? {
        // 完了後に改名・ゴミ箱へ移動された録画は存在しない URL になり、開いても
        // 何も選ばれないため出さない。返す URL の表記は一覧の entry.id と
        // 揃っていなくてよい — ライブラリ側が走査結果の表記に寄せてから選ぶ
        // (LibraryView.revealedEntryID — issue #708。resolvingSymlinksInPath は
        // «/private» を落とすため、ここでの解決だけでは /tmp・/var 配下で一致しない)
        guard FileManager.default.fileExists(atPath: recordingURL.path),
              LibraryView.recordingBelongsToDirectory(recordingURL, outputDirectory)
        else { return nil }
        return recordingURL.resolvingSymlinksInPath().standardizedFileURL
    }

    /// 完了行の «コピー・書き出し» が何をしてくれるかの 1 行。ライブラリが提供する
    /// 持ち出し方 (全文コピー / txt・srt・vtt の書き出し) を並びも含めて同じにする。
    /// 並びは LibraryTranscriptExport.supportedFormats (txt, srt, vtt) と固定で揃える —
    /// メニューから動的に組み立てる代わりに固定文言にして、文言とメニューの一致は
    /// セルフテスト (supportedFormats == [.txt, .srt, .vtt]) で縛る。形式が変わったら
    /// この文言も直す
    static var formatsSummary: String {
        String(localized: "全文コピー、または .txt (テキスト)・.srt / .vtt (字幕) に保存")
    }
}
