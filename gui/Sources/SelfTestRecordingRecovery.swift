import Foundation
import KildeCore

/// 録画の失敗時の回復の案内 (issue #720) の UI 無し検証。
/// - `RecordingRecoveryGuidance.make` — 全エラーコード (`KilError.Code.allCases`) で
///   種別が計測と同じ写像 (`UsageAnalytics.recordingFailureKind`) に一致し、案内文に
///   エラーの文面・context (パス・デバイス名・bundleID) を混ぜないこと。種別ごとの
///   導線が期待どおりで、12 種の案内文がすべて異なる (一律の文言でない) こと
/// - `RecordingRecoveryGuidance.presentation` — 準備中に利用者が止めたもの (失敗通知を
///   抑止する «中止») は従来の表示のまま案内を出さないこと、部分ファイルの 1 行が
///   従来と同じ条件・文面で付くこと
/// - 実際の `RecordingController` 経路 — エンジンが権限確認やキャプチャより**前に**
///   弾く入力 (音声のみ + 領域指定 = recorder.optionConflict) で録画を始め、失敗表示に
///   案内が載ること、準備中に止めたときは従来の表示で案内が無いこと、どちらも
///   «失敗 / 中止» の計測が 1 セッション 1 回だけ (失敗は recording_fail、中止は
///   recording_cancel 側) であること
///
/// **権限ダイアログ・キャプチャ・ファイル書き込みを伴わない** (エンジンの入力検証で
/// 止まる) ため、録画のスロット (権限・スピーカー) を占有しない。Firebase は
/// 初期化しない — 送信先は記録用のクロージャに差し替える。
///
/// 使い方: `KILDE_GUI_SELFTEST_RECORDING_RECOVERY=1 <GUI>` (SelfTest.runIfRequested から配線)
@MainActor
enum SelfTestRecordingRecovery {

    private static var failures = 0

    /// 案内文に紛れ込んではいけない値。エンジンのエラーの文面と context に入れて、
    /// 案内がコードだけから作られていることを確かめる
    private static let leakyMessage = "/Users/secret/path Device X"
    private static let leakyContext = [
        "path": "/Users/secret", "device": "Mic 001", "app": "com.example.secret",
    ]
    private static let leakyFragments = [
        "/Users/secret", "Device X", "Mic 001", "com.example.secret", "kilde doctor",
    ]

    static func run() {
        checkGuidance()
        checkPresentation()
        Task { @MainActor in
            await checkControllerPath()
            finish()
        }
    }

    // MARK: - 純関数

    private static func checkGuidance() {
        // 1) 全コード: 種別は計測と同じ写像、案内文は空でなくエラーの文面・context を含まない、
        //    導線が 1 つ以上ある
        for code in KilError.Code.allCases {
            let error = KilError.coded(code: code, message: leakyMessage, context: leakyContext)
            let guidance = RecordingRecoveryGuidance.make(
                for: error, usesScreenCapture: true, usesMicrophone: true)
            check(guidance.kind == UsageAnalytics.recordingFailureKind(error),
                  "\(code.rawValue): 種別は計測の写像と一致 (\(guidance.kind.rawValue))")
            check(!guidance.message.isEmpty
                    && !leakyFragments.contains { guidance.message.contains($0) },
                  "\(code.rawValue): 案内文にエラーの文面・context を含まない")
            check(!guidance.actions.isEmpty, "\(code.rawValue): 導線が 1 つ以上ある")
        }
        // .permission / .deviceNotFound / .failed (コード無しの表現) も同じ
        let screenPermission = KilError.permission(
            "画面収録の権限がありません。`kilde doctor` を実行して許可 → 再実行してください")
        let permissionGuidance = RecordingRecoveryGuidance.make(
            for: screenPermission, usesScreenCapture: true, usesMicrophone: false)
        check(permissionGuidance.kind == .permissionDenied
                && !permissionGuidance.message.contains("kilde doctor"),
              ".permission: CLI 向けの案内 (kilde doctor) を出さない")

        // 2) 種別ごとの導線 (期待値は列挙とは独立に書く)
        let expected: [UsageAnalytics.RecordingFailureKind: [RecordingRecoveryAction]] = [
            .deviceNotFound: [.reselectTarget, .retry],
            .noVideoFrames: [.retry],
            .insufficientDiskSpace: [.chooseOutputFolder, .retry],
            .captureStartFailed: [.retry],
            .micStartFailed: [.reselectTarget, .retry],
            .writerFailed: [.chooseOutputFolder, .retry],
            .targetUnavailable: [.reselectTarget, .retry],
            .hdrFailed: [.reselectTarget, .retry],
            .outputFileFailed: [.chooseOutputFolder, .retry],
            .deviceIOFailed: [.reselectTarget, .retry],
            .engineError: [.retry],
        ]
        var messages: [UsageAnalytics.RecordingFailureKind: String] = [:]
        for kind in UsageAnalytics.RecordingFailureKind.allCases {
            guard let code = representativeCode(for: kind) else {
                check(false, "\(kind.rawValue): 代表コードがある")
                continue
            }
            let guidance = RecordingRecoveryGuidance.make(
                for: .coded(code: code, message: leakyMessage, context: leakyContext),
                usesScreenCapture: true, usesMicrophone: true)
            messages[kind] = guidance.message
            if let want = expected[kind] {
                check(guidance.actions == want,
                      "\(kind.rawValue): 導線 \(want) (実際 \(guidance.actions))")
            }
        }
        // 権限: 構成に応じて開く設定画面を変え、再試行は出さない
        let permissionCases: [(screen: Bool, mic: Bool, want: [RecordingRecoveryAction])] = [
            (true, false, [.openScreenRecordingSettings]),
            (false, true, [.openMicrophoneSettings]),
            (true, true, [.openScreenRecordingSettings, .openMicrophoneSettings]),
            (false, false, [.openScreenRecordingSettings, .openMicrophoneSettings]),
        ]
        var permissionMessages: [String] = []
        for c in permissionCases {
            let guidance = RecordingRecoveryGuidance.make(
                for: .permission(leakyMessage), usesScreenCapture: c.screen,
                usesMicrophone: c.mic)
            permissionMessages.append(guidance.message)
            check(guidance.actions == c.want,
                  "permission_denied (画面 \(c.screen) / マイク \(c.mic)) → \(c.want) (実際 \(guidance.actions))")
        }
        // 文面も構成に合わせて分かれる (画面のみ / マイクのみ / 両方)。«両方» と
        // «どちらも不明» は同じ文面
        check(Set(permissionMessages[0...2]).count == 3 && permissionMessages[2] == permissionMessages[3],
              "permission_denied: 画面のみ・マイクのみ・両方で案内文が分かれる")

        // 3) 12 種の案内文がすべて異なる (種別を問わない一律の文言でない)
        check(messages.count == UsageAnalytics.RecordingFailureKind.allCases.count
                && Set(messages.values).count == messages.count,
              "12 種の案内文がすべて異なる (\(Set(messages.values).count) 種)")
    }

    private static func checkPresentation() {
        let error = KilError.coded(
            code: .writerFinishFailed, message: leakyMessage, context: leakyContext)
        let url = URL(fileURLWithPath: "/tmp/kilde-selftest-partial.mp4")
        let partialLine = "\n" + String(localized: "不完全なファイルが残っています: \(url.path)")

        // 中止 (準備中に止めた): 従来の表示 ("\(error)" + 部分ファイルの行) のまま、案内なし
        let cancelled = RecordingRecoveryGuidance.presentation(
            for: error, partialFileExists: false, outputURL: url,
            stopRequestedDuringPreparation: true, usesScreenCapture: true, usesMicrophone: false)
        check(cancelled.message == "\(error)" && cancelled.guidance == nil,
              "中止: 表示は従来どおり (エラーの文面) で案内なし")
        let cancelledPartial = RecordingRecoveryGuidance.presentation(
            for: error, partialFileExists: true, outputURL: url,
            stopRequestedDuringPreparation: true, usesScreenCapture: true, usesMicrophone: false)
        check(cancelledPartial.message == "\(error)" + partialLine,
              "中止 + 部分ファイル: 従来どおりの 2 行")

        // 失敗: 案内文 (エラーの文面を含まない)。部分ファイルの行は従来と同じ条件・文面
        let failed = RecordingRecoveryGuidance.presentation(
            for: error, partialFileExists: false, outputURL: url,
            stopRequestedDuringPreparation: false, usesScreenCapture: true, usesMicrophone: false)
        check(failed.guidance?.kind == .writerFailed
                && failed.message == failed.guidance?.message
                && !failed.message.contains(leakyMessage),
              "失敗: 表示は案内文 (エラーの文面を含まない)")
        let failedPartial = RecordingRecoveryGuidance.presentation(
            for: error, partialFileExists: true, outputURL: url,
            stopRequestedDuringPreparation: false, usesScreenCapture: true, usesMicrophone: false)
        check(failedPartial.message == (failedPartial.guidance?.message ?? "") + partialLine,
              "失敗 + 部分ファイル: 案内文 + 従来の部分ファイルの行")
        // エンジンが中止 (recorder.cancelledDuringPreparation) を返したときは、GUI の
        // 停止フラグが立っていなくても案内を出さず従来の表示
        let engineCancel = KilError.coded(
            code: .recorderCancelledDuringPreparation, message: "準備中に停止しました", context: [:])
        let engineCancelled = RecordingRecoveryGuidance.presentation(
            for: engineCancel, partialFileExists: false, outputURL: url,
            stopRequestedDuringPreparation: false, usesScreenCapture: true, usesMicrophone: false)
        check(engineCancelled.guidance == nil && engineCancelled.message == "\(engineCancel)",
              "エンジンの中止 (停止フラグなし): 案内なし・従来の表示")
        let failedPartialNoURL = RecordingRecoveryGuidance.presentation(
            for: error, partialFileExists: true, outputURL: nil,
            stopRequestedDuringPreparation: false, usesScreenCapture: true, usesMicrophone: false)
        check(failedPartialNoURL.message == failedPartialNoURL.guidance?.message,
              "失敗 + 部分ファイル (出力先不明): 部分ファイルの行は付かない (従来どおり)")
    }

    // MARK: - 実際の Controller 経路

    private static func checkControllerPath() async {
        // ケース 1: 失敗 → 案内つきの表示、recording_fail 側が 1 回だけ
        let failedLog = SendRecorder()
        let failedController = RecordingController(
            failureReporter: RecordingFailureReporter(send: { failedLog.record($0, $1) }))
        failedController.start(rejectedOptions())
        let failedMessage = await waitForFailure(failedController)
        try? await Task.sleep(nanoseconds: 1_000_000_000)  // 2 回目の報告が無いことを待って確かめる
        let guidance = failedController.failureGuidance
        check(failedMessage != nil, "Controller (失敗): phase が .failed になる")
        check(guidance?.kind == .engineError && guidance?.actions == [.retry],
              "Controller (失敗): recorder.optionConflict → engine_error の案内 (実際 \(String(describing: guidance)))")
        check(failedMessage == guidance?.message,
              "Controller (失敗): 表示は案内文 (エラーの文面を出さない)")
        check(failedLog.sends.count == 1 && failedLog.sends.first?.outcome == .failed(.engineError),
              "Controller (失敗): 計測は recording_fail 側へ 1 回だけ (実際 \(failedLog.sends.map(\.outcome)))")

        // ケース 2: 準備中に停止 → 従来の表示 (エラーの文面)・案内なし、recording_cancel 側が 1 回だけ
        let cancelLog = SendRecorder()
        let cancelController = RecordingController(
            failureReporter: RecordingFailureReporter(send: { cancelLog.record($0, $1) }))
        cancelController.start(rejectedOptions())
        cancelController.stop()
        let cancelMessage = await waitForFailure(cancelController)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        check(cancelController.failureGuidance == nil,
              "Controller (中止): 案内を出さない")
        // 中止の文面はエンジンが停止要求と入力検証のどちらを先に処理したかで
        // (optionConflict / cancelledDuringPreparation) 変わりうるので、«エンジンの文面で
        // あって案内文ではない» ことを確かめる
        let guidanceMessages = Set(UsageAnalytics.RecordingFailureKind.allCases.compactMap { kind in
            representativeCode(for: kind).map {
                RecordingRecoveryGuidance.make(for: .coded(code: $0, message: "", context: [:]),
                                               usesScreenCapture: true, usesMicrophone: true).message
            }
        })
        check(cancelMessage.map { !$0.isEmpty && !guidanceMessages.contains($0) } == true,
              "Controller (中止): 表示は従来どおりエラーの文面 (実際 \(cancelMessage ?? "nil"))")
        check(cancelLog.sends.count == 1 && cancelLog.sends.first?.outcome == .cancelled,
              "Controller (中止): 計測は recording_cancel 側へ 1 回だけ (実際 \(cancelLog.sends.map(\.outcome)))")
    }

    /// エンジンが権限確認・既定出力の変更・ファイル予約より**前に**弾く構成
    /// (音声のみ + 領域指定 → recorder.optionConflict)。権限ダイアログもキャプチャも
    /// 起こさずに、実際の Recorder → Controller の失敗経路を通せる
    private static func rejectedOptions() -> RecordOptions {
        var options = RecordOptions()
        options.wantsVideo = false
        options.audioSources = [.mic]
        options.region = CGRect(x: 0, y: 0, width: 100, height: 100)
        options.outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kilde-selftest-recovery-\(UUID().uuidString).m4a")
        options.outputPathIsExplicit = true
        return options
    }

    /// phase が .failed になるまで待つ (上限 10 秒)。届いた文面を返す
    private static func waitForFailure(_ controller: RecordingController) async -> String? {
        for _ in 0..<100 {
            if case .failed(let message) = controller.phase { return message }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return nil
    }

    /// 種別ごとの代表コード (その種別に写像される最初のコード)
    private static func representativeCode(
        for kind: UsageAnalytics.RecordingFailureKind) -> KilError.Code? {
        KilError.Code.allCases.first {
            UsageAnalytics.recordingFailureKind(.coded(code: $0, message: "", context: [:])) == kind
        }
    }

    /// reporter の送信を記録する箱 (SelfTestRecordingFailure と同じ理由で参照型)
    private final class SendRecorder {
        var sends: [(outcome: RecordingFailureOutcome, duration: TimeInterval?)] = []

        func record(_ outcome: RecordingFailureOutcome, _ duration: TimeInterval?) {
            sends.append((outcome, duration))
        }
    }

    private static func finish() {
        if failures == 0 {
            print("selftest: recording recovery OK")
        } else {
            print("selftest: recording recovery FAIL: failures=\(failures)")
        }
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ condition: Bool, _ label: String) {
        if condition {
            print("selftest: recording recovery OK: \(label)")
        } else {
            failures += 1
            print("selftest: recording recovery FAIL: \(label)")
        }
    }
}
