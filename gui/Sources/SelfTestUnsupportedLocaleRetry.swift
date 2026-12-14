import Foundation
import KildeCore

/// 非対応端末言語の失敗から «対応言語を選んで再試行» する規則のセルフテスト
/// (KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY=1、issue #697)。
///
///     KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** (録画のスロットを占有しない —
/// SelfTestTranscriptionRetry と同じ «規則を合成入力で縛る» 方式)。
/// «端末の言語設定» が非対応で録音からの言語判定もできなかった失敗は、同じジョブを
/// そのまま再実行すると決定論的に再失敗するため、失敗表示から言語を選んでやり直す。
/// その規則を 3 つで確かめる:
/// 1. Failure の種別の伝搬 — UnsupportedDeviceLocaleError から作った Failure は
///    `unsupportedDeviceLocaleID` が対象ロケール ID に一致し `offersLanguageChoice` が
///    true。NSError / TranscriptionError から作った Failure は nil / false。種別は
///    **エラーの型** から導き、案内文を見ないことも縛る
/// 2. retryJob — 言語指定つきは localeID だけが差し替わり、他のフィールドは元のジョブの
///    まま。指定なし、または言語選択を offered しない失敗への指定は元のジョブが返る
/// 3. 導線の判定 (UnsupportedLocaleRetryView) — 言語選択を出すかの真理値表と、
///    既定で選ぶ言語 («モデル取得済みの最初の項目、無ければ先頭項目»)
///
/// 全ケースが通れば終了コード 0、1 件でも外れれば 1 (SelfTestMeeting と同じ合否)。
extension SelfTest {
    @MainActor
    static func reportUnsupportedLocaleRetryRules() -> Never {
        typealias Coordinator = TranscriptionCoordinator
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            let mark = condition ? "ok" : "FAIL"
            print("selftest: unsupported-locale-retry[\(mark)] \(label)")
            if !condition { failures += 1 }
        }

        // 合成入力のジョブ。全フィールドに «差し替わっていないか» を区別できる値を盛る
        let recordingURL = URL(fileURLWithPath: "/tmp/selftest-unsupported-locale/kilde-test.mov")
        let job = Coordinator.Job(
            recordingURL: recordingURL, format: .markdown, summaryTemplate: .standard,
            summaryInstructions: ComposerInstructions(tone: "丁寧に", freeform: "決定事項を優先"),
            localeID: nil, recordingDuration: 42, directoryBookmark: Data([0x01, 0x02, 0x03]))
        let deviceLocale = "th-TH"
        let offered = Coordinator.Failure(
            job: job, message: "案内", detail: nil,
            error: UnsupportedDeviceLocaleError(localeIdentifier: deviceLocale))
        // 通常の失敗の代表 2 つ (生の NSError とエンジンの TranscriptionError —
        // SelfTestTranscriptionRetry と同じ使い分け)
        let nsError = NSError(domain: NSOSStatusErrorDomain, code: -12203)
        let failureFromNSError = Coordinator.Failure(
            job: job, message: "操作を完了できませんでした。", detail: "domain=…", error: nsError)
        let failureFromEngine = Coordinator.Failure(
            job: job, message: "エンジンの失敗", detail: nil,
            error: TranscriptionError.failed("テスト用のエンジン失敗"))
        // 案内文が UnsupportedDeviceLocaleError と同じでも、エラーの型が違えば通常の失敗 —
        // 種別の判定を文字列マッチに戻したときに落ちる
        let sameTextDifferentType = Coordinator.Failure(
            job: job,
            message: UnsupportedDeviceLocaleError(localeIdentifier: deviceLocale).description,
            detail: nil, error: nsError)

        // 1) 種別の伝搬
        check(offered.unsupportedDeviceLocaleID == deviceLocale,
              "UnsupportedDeviceLocaleError の Failure は unsupportedDeviceLocaleID が対象ロケール ID に一致する")
        check(offered.offersLanguageChoice,
              "UnsupportedDeviceLocaleError の Failure は言語選択を offered する")
        for plain in [("NSError", failureFromNSError), ("TranscriptionError", failureFromEngine)] {
            check(plain.1.unsupportedDeviceLocaleID == nil,
                  "\(plain.0) の Failure は unsupportedDeviceLocaleID が nil")
            check(!plain.1.offersLanguageChoice,
                  "\(plain.0) の Failure は言語選択を offered しない")
        }
        check(!sameTextDifferentType.offersLanguageChoice,
              "案内文が同じでもエラーの型が違えば言語選択を offered しない (文字列マッチではない)")

        // 2) retryJob
        let chosen = "ko-KR"
        let swapped = Coordinator.retryJob(offered, localeID: chosen)
        check(swapped.localeID == chosen, "言語指定つきは localeID を差し替える")
        check(swapped.recordingURL == job.recordingURL, "recordingURL を保つ")
        check(swapped.format == job.format, "format を保つ")
        check(swapped.summaryTemplate == job.summaryTemplate, "summaryTemplate を保つ")
        check(swapped.summaryInstructions == job.summaryInstructions, "summaryInstructions を保つ")
        check(swapped.recordingDuration == job.recordingDuration, "recordingDuration を保つ")
        check(swapped.directoryBookmark == job.directoryBookmark, "directoryBookmark を保つ")
        check(Coordinator.retryJob(offered, localeID: nil) == job,
              "localeID nil は元のジョブをそのまま返す (localeID も元のまま)")
        check(Coordinator.retryJob(offered, localeID: "") == job,
              "空文字の localeID は指定なしとして元のジョブを返す")
        check(Coordinator.retryJob(offered, localeID: "  ") == job,
              "空白のみの localeID は指定なしとして元のジョブを返す")
        check(Coordinator.retryJob(offered, localeID: "auto") == job,
              "«auto» は «選んだ対応言語» ではないため指定なしとして元のジョブを返す (自動判定にする場合は «文字起こしを作成» から設定で選ぶ)")
        check(Coordinator.retryJob(failureFromNSError, localeID: chosen) == job,
              "通常の失敗 (NSError) に localeID を渡しても無視して元のジョブを返す")
        check(Coordinator.retryJob(failureFromEngine, localeID: chosen) == job,
              "通常の失敗 (TranscriptionError) に localeID を渡しても無視して元のジョブを返す")
        // 元のジョブが明示ロケールの通常失敗 — 差し替えで言語が変わらない
        let explicitJob = Coordinator.Job(
            recordingURL: recordingURL, format: .txt, summaryTemplate: nil,
            localeID: "ja-JP", recordingDuration: nil)
        let failureOfExplicit = Coordinator.Failure(
            job: explicitJob, message: "モデル未取得", detail: nil,
            error: TranscriptionError.modelNotInstalled("ja-JP"))
        check(Coordinator.retryJob(failureOfExplicit, localeID: chosen) == explicitJob,
              "明示ロケールの通常失敗も localeID は元のまま (ja-JP のまま)")

        // 3) 導線の判定。言語選択を出すのは «非対応端末言語 × 一覧あり» の 1 通りだけ
        typealias Presentation = UnsupportedLocaleRetryView.Presentation
        let cases: [(label: String, failure: Coordinator.Failure, hasEntries: Bool,
                     expected: Presentation)] = [
            ("通常の失敗 (NSError) + 一覧なし → «再試行» のみ",
             failureFromNSError, false, .plainRetry),
            ("通常の失敗 (TranscriptionError) + 一覧ありでも言語選択は出さない",
             failureFromEngine, true, .plainRetry),
            ("非対応端末言語 + 一覧なし (ロード前・照会失敗) → «再試行» のみ",
             offered, false, .plainRetry),
            ("非対応端末言語 + 一覧あり → 言語選択",
             offered, true, .languageChoice),
        ]
        for ruleCase in cases {
            let actual = UnsupportedLocaleRetryView.presentation(
                failure: ruleCase.failure, hasEntries: ruleCase.hasEntries)
            check(actual == ruleCase.expected, ruleCase.label + " → \(actual)")
        }

        // 4) 既定で選ぶ言語
        typealias Entry = TranscriptionLocaleCatalog.Entry
        func entry(_ id: String, installed: Bool) -> Entry {
            Entry(id: id, label: id, installed: installed)
        }
        let defaults: [(label: String, entries: [Entry], expected: String?)] = [
            ("取得済みが先頭 → 先頭項目",
             [entry("ja-jp", installed: true), entry("en-us", installed: false)], "ja-jp"),
            ("未取得が先頭 → 最初の取得済み",
             [entry("ja-jp", installed: false), entry("en-us", installed: true),
              entry("ko-kr", installed: true)], "en-us"),
            ("誰も取得済みでない → 先頭項目",
             [entry("ja-jp", installed: false), entry("en-us", installed: false)], "ja-jp"),
            ("一覧が空 → nil (Picker を出さない)", [], nil),
        ]
        for ruleCase in defaults {
            let actual = UnsupportedLocaleRetryView.defaultEntryID(in: ruleCase.entries)
            check(actual == ruleCase.expected, "既定の選択: \(ruleCase.label) → \(actual ?? "nil")")
        }

        print("selftest: unsupported-locale-retry failures=\(failures)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
