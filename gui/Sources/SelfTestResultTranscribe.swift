import Foundation

/// 録画完了直後のパネル (ContentView.resultView) に出す文字起こしアクションの
/// 判定規則のセルフテスト (KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1、issue #671)。
///
///     KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** (録画のスロットを占有しない —
/// SelfTestTranscriptionRetry と同じ «規則を合成入力で縛る» 方式)。
/// `RecordingResultTranscriptionAction.decide` の 3 つの入力 (サイドカー済み /
/// 実行中・待機中 / 環境非対応) の真理値をすべて網羅し、優先順位
/// (環境非対応 > サイドカー済み > 実行中・待機中) と «要約付き» の違いが
/// «文字起こしする» のときだけ現れることを確認する。環境の対応可否
/// (`Transcriber.isSupported`) は引数として渡すため、このテストは macOS 26 未満でも
/// 同じ結果になる。
///
/// 全ケースが通れば終了コード 0、1 件でも外れれば 1 (SelfTestMeeting と同じ合否)。
extension SelfTest {
    @MainActor
    static func reportRecordingResultTranscriptionRules() -> Never {
        typealias Action = RecordingResultTranscriptionAction
        struct RuleCase {
            let name: String
            let hasTranscript: Bool
            let queuedOrRunning: Bool
            let transcriptionAvailable: Bool
            let unsupportedReason: String?
            let withSummary: Bool
            let expected: Action
        }
        // 環境ごとの理由文の代表値 (RecordingSetup.transcriptionUnsupportedReason の
        // 2 通りのうち «macOS 26 以上なのに音声データが足りない» 側)。判定は理由の中身を
        // 見ずにそのまま運ぶので、どの文字列でも足りる
        let unsupported =
            "この環境では文字起こしを利用できません (macOS 26 以降で、対応言語の音声データが必要です)"
        // 理由が渡されなかったときの既定文。**ロケールごとの文言をテストに写さない** —
        // 実装と同じカタログのキーで解決した値と比べ、どの言語で起動しても同じ結果にする
        let legacyReason = String(localized: "文字起こしは macOS 26 以降で利用できます")
        let cases: [RuleCase] = [
            // 環境非対応 — サイドカー済み・実行中・要約付きのどれが揃っても理由の案内が勝つ
            RuleCase(name: "非対応ならボタンを出さず理由を案内する",
                     hasTranscript: false, queuedOrRunning: false,
                     transcriptionAvailable: false, unsupportedReason: unsupported,
                     withSummary: false, expected: .unavailable(reason: unsupported)),
            RuleCase(name: "環境非対応は実行中・待機中より優先する",
                     hasTranscript: false, queuedOrRunning: true,
                     transcriptionAvailable: false, unsupportedReason: unsupported,
                     withSummary: true, expected: .unavailable(reason: unsupported)),
            RuleCase(name: "環境非対応はサイドカー済みより優先する",
                     hasTranscript: true, queuedOrRunning: false,
                     transcriptionAvailable: false, unsupportedReason: unsupported,
                     withSummary: false, expected: .unavailable(reason: unsupported)),
            RuleCase(name: "環境非対応はサイドカー済み + 実行中より優先する",
                     hasTranscript: true, queuedOrRunning: true,
                     transcriptionAvailable: false, unsupportedReason: unsupported,
                     withSummary: true, expected: .unavailable(reason: unsupported)),
            RuleCase(name: "理由が渡されなければ旧 macOS 向けの固定文になる",
                     hasTranscript: false, queuedOrRunning: false,
                     transcriptionAvailable: false, unsupportedReason: nil,
                     withSummary: false, expected: .unavailable(reason: legacyReason)),
            // 対応環境 — サイドカー済みは実行中より優先して何も出さない
            RuleCase(name: "サイドカー済みなら何も出さない",
                     hasTranscript: true, queuedOrRunning: false,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: false, expected: .hidden),
            RuleCase(name: "サイドカー済みは実行中・待機中より優先する",
                     hasTranscript: true, queuedOrRunning: true,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: true, expected: .hidden),
            // 対応環境 — 実行中・待機中は進捗を transcriptionStatusView に譲って何も出さない
            RuleCase(name: "実行中・待機中なら何も出さない (要約なし)",
                     hasTranscript: false, queuedOrRunning: true,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: false, expected: .busy),
            RuleCase(name: "実行中・待機中なら何も出さない (要約付きでも同じ)",
                     hasTranscript: false, queuedOrRunning: true,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: true, expected: .busy),
            // 対応環境 — 未文字起こしの録画にボタンを出す
            RuleCase(name: "未文字起こしなら «文字起こしする» を出す",
                     hasTranscript: false, queuedOrRunning: false,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: false, expected: .start(withSummary: false)),
            RuleCase(name: "要約トグルがオンなら «文字起こしして要約も作る» を出す",
                     hasTranscript: false, queuedOrRunning: false,
                     transcriptionAvailable: true, unsupportedReason: nil,
                     withSummary: true, expected: .start(withSummary: true)),
            // 対応環境に理由を渡しても無視する (理由は非対応のときだけ意味を持つ)
            RuleCase(name: "対応環境では理由があってもボタンを出す",
                     hasTranscript: false, queuedOrRunning: false,
                     transcriptionAvailable: true, unsupportedReason: unsupported,
                     withSummary: false, expected: .start(withSummary: false)),
            RuleCase(name: "対応環境では理由があってもサイドカー済みは隠れる",
                     hasTranscript: true, queuedOrRunning: false,
                     transcriptionAvailable: true, unsupportedReason: unsupported,
                     withSummary: true, expected: .hidden),
        ]
        var failures = 0
        for ruleCase in cases {
            let actual = Action.decide(
                hasTranscript: ruleCase.hasTranscript,
                queuedOrRunning: ruleCase.queuedOrRunning,
                transcriptionAvailable: ruleCase.transcriptionAvailable,
                unsupportedReason: ruleCase.unsupportedReason,
                withSummary: ruleCase.withSummary)
            let mark = actual == ruleCase.expected ? "ok" : "FAIL"
            print("selftest: result-transcribe[\(mark)] \(ruleCase.name) → \(actual)")
            if actual != ruleCase.expected { failures += 1 }
        }
        print("selftest: result-transcribe failures=\(failures)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
