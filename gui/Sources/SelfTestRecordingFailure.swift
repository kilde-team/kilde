import Foundation
import KildeCore

/// 録画の «失敗 / 中止» の計測 (issue #715) の UI 無し検証。
/// «録画を始めたあとに完了へ至らなかったセッション» の計測の判定規則を、
/// 純関数 / 注入した送信先で確かめる:
/// - `UsageAnalytics.recordingFailureKind` — 全エラーコード (`KilError.Code.allCases`)
///   が語彙 (`RecordingFailureKind`) に写像すること。エラーの文面・context
///   (パス・デバイス名が入りうる) を語彙に漏らさないこと
/// - `RecordingFailureOutcome.classify` — «準備中の停止は cancelled» (通知の
///   抑止と同じ根拠: GUI の停止フラグ + エンジンの recorder.cancelledDuringPreparation)
/// - `RecordingFailureReporter` — «1 セッション 1 回» (beginSession の前と
///   セッション内 2 回目以降の report は送らない)
///
/// **実録画を伴わない**ため、録画のスロット (権限・スピーカー) を占有しない
/// (並行する録画テストと同時に回せる)。Firebase は初期化しない — 送信そのものは
/// `UsageAnalytics.log` のゲートと実機の Firebase コンソールで確認するもので、
/// ここでは «送ろうとした値» までを検証する。
///
/// 使い方: `KILDE_GUI_SELFTEST_RECORDING_FAILURE=1 <GUI>` (SelfTest.runIfRequested から配線)
@MainActor
enum SelfTestRecordingFailure {

    private static var failures = 0

    /// テスト用の語彙 (12 種)。**allCases から作らず rawValue を独立して書く** —
    /// 列挙側のタイポ・語彙の増減を «集合一致» で検出するため
    private static let expectedVocabulary: Set<String> = [
        "permission_denied", "device_not_found", "no_video_frames",
        "insufficient_disk_space", "capture_start_failed", "mic_start_failed",
        "writer_failed", "target_unavailable", "hdr_failed", "output_file_failed",
        "device_io_failed", "engine_error",
    ]

    /// 紛れ込み検出用のエラー文面 / context。種別 (rawValue) は半角小文字と `_`
    /// のみなので本来含みえないが、«写像がエラーコードだけを見ている» ことの
    /// 実証として、あえてパスとデバイス名を入れて確かめる
    private static let leakyMessage = "/Users/secret/path Device X"
    private static let leakyContext = ["path": "/Users/secret", "device": "Mic 001"]

    static func run() {
        // 1) 全エラーコード → 語彙への写像。将来 KilError.Code に case が増えても
        //    (allCases の全数検査) 語彙から外れず、engine_error に潰って壊れない。
        //    rawValue は列挙の定数なので文面を含みえない — 文面に依らないことの実証は
        //    1b の «文面と context を変えても種別は不変» が担う
        for code in KilError.Code.allCases {
            let error = KilError.coded(
                code: code, message: leakyMessage, context: leakyContext)
            let raw = UsageAnalytics.recordingFailureKind(error).rawValue
            check(matchesVocabularyRule(raw) && expectedVocabulary.contains(raw),
                  "\(code.rawValue) → \(raw) (定めた語彙に一致)")
        }

        // 1b) 既知コードごとの期待値 (cubic の指摘 — «語彙のどれか» だけだと、既知の
        //     コードが default (engine_error) に落ちても通ってしまう)。表に無いコードは
        //     engine_error であることを確かめる
        let expected: [KilError.Code: UsageAnalytics.RecordingFailureKind] = [
            .permissionDenied: .permissionDenied,
            .deviceNotFound: .deviceNotFound,
            .recorderNoVideoFrames: .noVideoFrames,
            .recorderNoVideoFramesShort: .noVideoFrames,
            .recorderInsufficientDiskSpace: .insufficientDiskSpace,
            .captureStreamStartFailed: .captureStartFailed,
            .captureMicStartFailed: .micStartFailed,
            .writerSetupFailed: .writerFailed,
            .writerAppendFailed: .writerFailed,
            .writerFinishFailed: .writerFailed,
            .recorderWindowTooSmall: .targetUnavailable,
            .recorderWindowOffDisplay: .targetUnavailable,
            .recorderDisplayTooSmall: .targetUnavailable,
            .recorderRegionOutOfRange: .targetUnavailable,
            .recorderRegionTooSmall: .targetUnavailable,
            .recorderHDRConfigurationFailed: .hdrFailed,
            .recorderHDRCapabilityNotResolved: .hdrFailed,
            .outputReservationFailed: .outputFileFailed,
            .recorderOutputReservationMismatch: .outputFileFailed,
            .outputReservationReleaseFailed: .outputFileFailed,
            .recorderStopLeftOverwritingFile: .outputFileFailed,
            .deviceEnumerationFailed: .deviceIOFailed,
            .deviceInvalidUID: .deviceIOFailed,
            .deviceStateIOFailed: .deviceIOFailed,
        ]
        for code in KilError.Code.allCases {
            let kind = UsageAnalytics.recordingFailureKind(
                .coded(code: code, message: "", context: [:]))
            let want = expected[code] ?? .engineError
            check(kind == want, "\(code.rawValue) → \(want.rawValue) (実際 \(kind.rawValue))")
            // 写像がエラーコードだけを見ることの実証: 文面と context を変えても種別は同じ
            let varied = UsageAnalytics.recordingFailureKind(
                .coded(code: code, message: leakyMessage, context: leakyContext))
            check(varied == kind, "\(code.rawValue): 文面と context を変えても種別は不変")
        }

        // 2) .coded 以外のエラー表現も同じ写像を通る。.permission / .deviceNotFound
        //    は `code` プロパティが対応コードを返し、.failed は generalFailure
        //    (recorder 以外の領域) なので engine_error に潰る
        check(UsageAnalytics.recordingFailureKind(
            .permission("画面収録の権限がありません")) == .permissionDenied,
              ".permission → permission_denied")
        check(UsageAnalytics.recordingFailureKind(
            .deviceNotFound("dev:BlackHole 2ch")) == .deviceNotFound,
              ".deviceNotFound → device_not_found")
        check(UsageAnalytics.recordingFailureKind(
            .failed(leakyMessage)) == .engineError,
              ".failed (generalFailure) → engine_error")
        check(UsageAnalytics.recordingFailureKind(
            .coded(code: .recorderNoVideoFrames, message: leakyMessage, context: [:]))
            == .noVideoFrames,
              "recorderNoVideoFrames → no_video_frames")
        check(UsageAnalytics.recordingFailureKind(
            .coded(code: .recorderNoVideoFramesShort, message: leakyMessage, context: [:]))
            == .noVideoFrames,
              "recorderNoVideoFramesShort → no_video_frames")

        // 3) 語彙はちょうど定めた 12 種 (集合一致) で、«cancelled» を含まない —
        //    キャンセルは失敗に数えず recording_cancel へ分離する方針の実証
        let vocabulary = Set(UsageAnalytics.RecordingFailureKind.allCases.map(\.rawValue))
        check(vocabulary == expectedVocabulary,
              "語彙は定めた 12 種と集合一致 (実際 \(vocabulary.count) 種)")
        check(!vocabulary.contains("cancelled"),
              "«cancelled» は失敗の語彙に含まれない")

        // 4) classify — «準備中の停止は cancelled»。エンジンの
        //    recorder.cancelledDuringPreparation は停止フラグに依らず cancelled。
        //    停止フラグが立っていれば、失敗種別になりうるコード (短尺検出・
        //    writer の確定失敗) も cancelled になる — 通知の抑止と同じ根拠
        //    (RecordingOutcome.classify のコメント)
        let cancelledError = KilError.coded(
            code: .recorderCancelledDuringPreparation,
            message: "録画は開始されませんでした (準備中に停止しました)", context: [:])
        check(RecordingFailureOutcome.classify(
            cancelledError, stopRequestedDuringPreparation: false) == .cancelled,
              "recorder.cancelledDuringPreparation (停止フラグなし) → cancelled")
        check(RecordingFailureOutcome.classify(
            cancelledError, stopRequestedDuringPreparation: true) == .cancelled,
              "recorder.cancelledDuringPreparation (停止フラグあり) → cancelled")
        let shortFrames = KilError.coded(
            code: .recorderNoVideoFramesShort, message: leakyMessage, context: [:])
        check(RecordingFailureOutcome.classify(
            shortFrames, stopRequestedDuringPreparation: true) == .cancelled,
              "停止フラグあり + recorderNoVideoFramesShort → cancelled")
        let writerFinish = KilError.coded(
            code: .writerFinishFailed, message: leakyMessage, context: [:])
        check(RecordingFailureOutcome.classify(
            writerFinish, stopRequestedDuringPreparation: true) == .cancelled,
              "停止フラグあり + writerFinishFailed → cancelled")
        check(RecordingFailureOutcome.classify(
            writerFinish, stopRequestedDuringPreparation: false) == .failed(.writerFailed),
              "停止フラグなし + writerFinishFailed → failed(writer_failed)")

        // 4b) 例外: 停止フラグが立っていても «書きかけのファイルを消せなかった» は
        //     失敗に数える (製品側の不具合を中止に混ぜない)
        let leftFile = KilError.coded(
            code: .recorderStopLeftOverwritingFile, message: leakyMessage, context: leakyContext)
        check(RecordingFailureOutcome.classify(
            leftFile, stopRequestedDuringPreparation: true) == .failed(.outputFileFailed),
              "停止フラグあり + recorderStopLeftOverwritingFile → failed(output_file_failed)")

        // 5) «1 セッション 1 回» の門。beginSession の前 (初期状態) は送らない /
        //    セッション内 2 回目以降は無視 / 次のセッションでもう 1 回だけ送る。
        //    送られた outcome と recordedDuration が渡した値と一致することも
        //    一緒に確かめる
        let log = SendRecorder()
        let reporter = RecordingFailureReporter(send: { log.record($0, $1) })
        // 初期状態 — どのセッションにも属さない報告は送らない
        reporter.report(.failed(.deviceIOFailed), recordedDuration: 99)
        check(log.sends.isEmpty, "beginSession 前 (初期状態) の report は送らない")
        reporter.beginSession()
        reporter.report(.failed(.writerFailed), recordedDuration: 12.5)
        reporter.report(.cancelled, recordedDuration: nil)  // 2 回目 — 無視される
        check(log.sends.count == 1, "セッション内 2 回目の report は無視 (送信 1 回)")
        check(log.sends.first?.outcome == .failed(.writerFailed)
                && log.sends.first?.duration == 12.5,
              "送信の outcome と duration が渡したものと一致 (writer_failed / 12.5)")
        reporter.beginSession()
        reporter.report(.cancelled, recordedDuration: nil)
        check(log.sends.count == 2, "次のセッションでもう 1 回だけ送る (累計 2 回)")
        check(log.sends.last?.outcome == .cancelled && log.sends.last?.duration == nil,
              "2 セッション目の outcome と duration も一致 (cancelled / nil)")

        if failures == 0 {
            print("selftest: recording failure OK")
        } else {
            print("selftest: recording failure FAIL: failures=\(failures)")
        }
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }

    /// 語彙の規則 `^[a-z_]{1,40}$` に相当する検査。正規表現を持ち込むほどでは
    /// ないので文字単位で確かめる (半角小文字と `_` の 1〜40 文字)
    private static func matchesVocabularyRule(_ raw: String) -> Bool {
        (1...40).contains(raw.count) && raw.allSatisfy { character in
            character == "_"
                || (character.isASCII && character.isLetter && character.isLowercase)
        }
    }

    /// reporter の送信を記録する箱。送信クロージャは reporter に保持される
    /// (escaping) ので、ローカル変数を直接書き換えられない — このセルフテスト
    /// (MainActor) からしか触らない参照型にする
    private final class SendRecorder {
        var sends: [(outcome: RecordingFailureOutcome, duration: TimeInterval?)] = []

        func record(_ outcome: RecordingFailureOutcome, _ duration: TimeInterval?) {
            sends.append((outcome, duration))
        }
    }

    private static func check(_ condition: Bool, _ label: String) {
        if condition {
            print("selftest: recording failure OK: \(label)")
        } else {
            failures += 1
            print("selftest: recording failure FAIL: \(label)")
        }
    }
}
