import Foundation

/// 録画完了直後のパネル (ContentView.resultView) に出す文字起こしアクションの判定
/// (issue #671)。
///
/// 文字起こしトグル («録画後に文字起こし») をオフのまま録った利用者が、録画完了の
/// パネルから文字起こしに辿り着くには、スクロール領域の «最近の録画» の行末にある
/// **アイコンのみ** のボタン (tooltip でしか意味が分からない) を探すしかなかった。
/// «保存しました» のすぐ下にテキスト付きの導線を置き、「録画完了 → 1 アクションで
/// 文字起こし開始」に近づけるための規則。録画・保存まわりの契約には触らず、既存の
/// «後から文字起こし» (TranscriptionCoordinator.enqueue) と同じ経路に投入するだけ。
///
/// **純関数** (引数だけで決まり、環境にも UI の状態にも触らない) — どの状態で何を
/// 出すかの優先順位をセルフテスト (KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1) が機械的に
/// 縛れるように、判定をビューから切り出した。対応環境の判定 (`Transcriber.isSupported`)
/// は呼び出し側が `transcriptionAvailable` として渡す — ここで環境を見ると、規則の
/// テスト結果が実行環境 (macOS の版) に依存してしまうため。
enum RecordingResultTranscriptionAction: Equatable {
    /// サイドカー済みなど — 何も出さない。「開く」導線は transcriptionStatusView の
    /// «Finder で表示» と «最近の録画» が既に持っているので、ここで重ねない
    case hidden
    /// «文字起こしする» ボタン。要約付き («録画後に要約も作る» がオンかつ Apple
    /// Intelligence が使える) なら «文字起こしして要約も作る» になる
    case start(withSummary: Bool)
    /// 実行中・待機中 — 進捗と中止は transcriptionStatusView が出すので、ここでは
    /// 出さない (同じパネルに «文字起こし中» を二重に並べない)
    case busy
    /// 環境非対応の案内 (RecordingSetup.transcriptionUnsupportedReason の文言)。
    /// «押しても何も起きない» ボタンは出さず、理由を 1 行で伝える (録画完了通知の
    /// «文字起こし» アクションを非対応の Mac では登録しないのと同じ方針 — issue #392)
    case unavailable(reason: String)

    /// 優先順位は **環境非対応 > サイドカー済み > 実行中・待機中 > «文字起こしする»**。
    ///
    /// - 環境非対応を最優先にする理由: 非対応の Mac ではサイドカーの有無にかかわらず
    ///   ボタンは押せない。このパネルは録画直後しか出ないので、«文字起こしという
    ///   機能があること» と «この Mac では使えないこと» を伝える場所として使う
    ///   (フォームの文字起こしセクションがセクションごと隠さず理由を出すのと同じ考え方)
    /// - サイドカー済みを実行中より優先する理由: このセッションで文字起こしが完了した
    ///   直後は «完了» の表示と «最近の録画» の走査の両方が «済み» を指す。二重の導線や
    ///   «済んでいるのにボタンが出る» 状態を作らない
    ///
    /// - Parameters:
    ///   - hasTranscript: この録画の文字起こしサイドカーが既にある
    ///   - queuedOrRunning: この録画のジョブが実行中か待機中
    ///   - transcriptionAvailable: この環境で文字起こしが使える
    ///   - unsupportedReason: 使えないときの理由の案内文。`transcriptionAvailable` が
    ///     false のときだけ意味を持つ (true のときは無視する)
    ///   - withSummary: 要約付きで始める («録画後に要約も作る» がオンかつ使える)
    static func decide(
        hasTranscript: Bool,
        queuedOrRunning: Bool,
        transcriptionAvailable: Bool,
        unsupportedReason: String?,
        withSummary: Bool
    ) -> Self {
        // 理由の文言は呼び出し側 (RecordingSetup) が環境ごとに組み立てる。渡されなかった
        // ときは旧 macOS 向けの固定文 — 文言の正本を 2 か所に作らない
        guard transcriptionAvailable else {
            return .unavailable(
                reason: unsupportedReason
                    ?? RecordingSetup.legacyTranscriptionUnsupportedReason)
        }
        if hasTranscript { return .hidden }
        if queuedOrRunning { return .busy }
        return .start(withSummary: withSummary)
    }
}
