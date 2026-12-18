import Foundation
import KildeCore

/// 録画セッションが «完了» 以外に至った結果の判定 (issue #715)。
/// Controller の失敗経路とセルフテスト (SelfTestRecordingFailure) の両方から
/// **同じ判定を再利用**できるよう、純粋な型に切り出してある — 判定を
/// RecordingController の中に直接書くと、«キャンセル» の根拠を変えるときに
/// 通知の抑止だけが直り計測が取り残される、という食い違いが起こりうる
enum RecordingFailureOutcome: Equatable {
    /// 収録が始まる前に利用者が停止を要求したセッション (またはエンジンが
    /// cancelledDuringPreparation を返した)。停止要求が準備中でも、エンジンは
    /// 一度 .recording を通知してから止まるため、その後の確定で起きた失敗も
    /// ここに入る — 通知の抑止と同じ範囲 (RecordingController の .failed のコメント)。
    /// 失敗に数えない — recording_cancel を送る
    case cancelled
    /// 失敗。種別は UsageAnalytics の語彙 (recordingFailureKind が写像する)
    case failed(UsageAnalytics.RecordingFailureKind)
}

extension RecordingFailureOutcome {
    /// 失敗イベントを «キャンセル» と «失敗» に分ける。
    ///
    /// キャンセルの根拠は、RecordingController が失敗通知の抑止に使っている
    /// `stopRequestedDuringPreparation` (GUI が準備中に stop() を要求した) と
    /// **同じもの**にする。«録画に失敗しました» の誤報を避けるために通知を
    /// 抑止するものは、計測でも «製品の不具合の失敗» として数えない —
    /// «どこで壊れているか» の解析が «利用者が自分で止めた» 分だけ水増しされるため。
    /// 片方だけが «キャンセル» と判定すると «通知が出ないのに recording_fail が
    /// 増える» (またはその逆) になり、計測と体験の食い違いを生む。
    /// 加えてエンジンが明示的に `recorder.cancelledDuringPreparation` を返した
    /// ときも同じ «中止» 扱いにする — 停止要求の搬送方法が変わって GUI 側の
    /// フラグが立たない経路でも、エンジン自身の判定を取りこぼさないため。
    /// どちらでもなければ種別への写像 (UsageAnalytics.recordingFailureKind) を行う
    static func classify(_ error: KilError,
                         stopRequestedDuringPreparation: Bool) -> RecordingFailureOutcome {
        // **例外: 停止は受け付けたが書きかけのファイルを消せなかった
        // (recorder.stopLeftOverwritingFile)** は、停止フラグが立っていても失敗に数える。
        // 利用者の操作は «中止» でも、ファイルが残るのは製品側の不具合で、中止に
        // 混ぜると recording_fail から見えなくなる (計測だけの例外 — 通知の抑止は
        // RecordingController 側で従来どおり停止フラグで決める)
        if error.code == .recorderStopLeftOverwritingFile {
            return .failed(UsageAnalytics.recordingFailureKind(error))
        }
        if stopRequestedDuringPreparation
            || error.code == .recorderCancelledDuringPreparation {
            return .cancelled
        }
        return .failed(UsageAnalytics.recordingFailureKind(error))
    }
}

/// セッションごとに «失敗 / 中止» の計測を **1 回だけ** 送る門 (issue #715)。
/// RecordingController がセッションの開始 (start() の二重起動ガードを通過した後の
/// 初期化) で `beginSession()` を、`.failed` の到達で `report(...)` を呼ぶ。
///
/// 送信先はクロージャで注入する。既定は UsageAnalytics。セルフテストは記録用の
/// クロージャを注入して «送られた回数と値» を直接確かめる — セルフテストでは
/// Firebase が未初期化のため UsageAnalytics の送信は内部で跳ねるので、
/// «送ろうとしたこと» を観測するにはここを差し替えるのが確実
@MainActor
final class RecordingFailureReporter {
    private let send: (RecordingFailureOutcome, TimeInterval?) -> Void
    /// このセッションの報告を受け付けているか。**初期状態は false** —
    /// beginSession の前 (起動直後、どのセッションにも属さない) の report は
    /// «どの録画の失敗か分からない» ので送らない
    private var awaitingOutcome = false

    init(send: @escaping (RecordingFailureOutcome, TimeInterval?) -> Void =
             RecordingFailureReporter.sendToAnalytics) {
        self.send = send
    }

    /// 次のセッションの報告を受け付ける (セッションの開始ごとに呼ぶ)
    func beginSession() {
        awaitingOutcome = true
    }

    /// セッションの結果を報告する。**セッション内 2 回目以降は無視**する —
    /// «1 セッション 1 回» をここで保証することで、将来 .failed が同じセッションに
    /// 複数届く経路 (再試行・二重通知) ができても計測が重複しない
    func report(_ outcome: RecordingFailureOutcome, recordedDuration: TimeInterval?) {
        guard awaitingOutcome else { return }
        awaitingOutcome = false
        send(outcome, recordedDuration)
    }

    /// 既定の送信先。.cancelled → UsageAnalytics.recordingCancelled、
    /// .failed(kind) → UsageAnalytics.recordingFailed
    static func sendToAnalytics(_ outcome: RecordingFailureOutcome,
                                _ recordedDuration: TimeInterval?) {
        switch outcome {
        case .cancelled:
            UsageAnalytics.recordingCancelled(recordingDuration: recordedDuration)
        case .failed(let kind):
            UsageAnalytics.recordingFailed(kind: kind, recordingDuration: recordedDuration)
        }
    }
}
