import Foundation
import KildeCore

/// 録画に失敗したときに利用者が取れる次の行動 (issue #720)。
/// パネルの失敗表示にボタンとして並べる。実際の処理 (システム設定を開く・
/// 列挙の取り直し・保存先の選択・再開始) は ContentView が持つ —
/// ここは «どの行動を出すか» だけを決める純粋な値
enum RecordingRecoveryAction: Hashable, CaseIterable {
    /// システム設定 › プライバシーとセキュリティ › 画面収録
    case openScreenRecordingSettings
    /// システム設定 › プライバシーとセキュリティ › マイク
    case openMicrophoneSettings
    /// 録画対象 (ウィンドウ・ディスプレイ・入力デバイス) を列挙し直して選び直す
    case reselectTarget
    /// 保存先のフォルダを選び直す
    case chooseOutputFolder
    /// その場でもう一度録画を始める (録画開始ボタンと同じ経路)
    case retry
}

/// 録画の失敗に対する、種別ごとの回復の案内 (issue #720)。
///
/// **種別の判定は計測と同じ写像 (`UsageAnalytics.recordingFailureKind`) を使う** —
/// 案内用に KilError.Code からの写像をもう 1 つ持つと、コードが増えたときに
/// «計測では writer_failed なのに案内は汎用文» のような食い違いが起こるため。
///
/// **文面にエラーの生文字列・context を混ぜない。** エンジンの既定文言は ja 固定で
/// (en などの利用者にも日本語が出る)、デバイスの UID・保存先のパス・CLI 向けの
/// 案内 (`kilde doctor`) を含みうる。案内はコードだけから決める
struct RecordingRecoveryGuidance: Equatable {
    let kind: UsageAnalytics.RecordingFailureKind
    /// 利用者向けの案内文 (ローカライズ済み)。何が起きたかと、次に何をすればよいか
    let message: String
    /// パネルに並べる行動 (表示順)
    let actions: [RecordingRecoveryAction]

    /// - Parameters:
    ///   - usesScreenCapture: そのセッションが画面収録 (SCK) を使う構成だったか
    ///   - usesMicrophone: そのセッションがマイク / 入力デバイスを使う構成だったか
    ///   権限の失敗 (`.permission`) はエンジンのエラーから画面収録とマイクを区別
    ///   できないため、構成から «開くべき設定画面» を決める
    static func make(for error: KilError, usesScreenCapture: Bool,
                     usesMicrophone: Bool) -> RecordingRecoveryGuidance {
        let kind = UsageAnalytics.recordingFailureKind(error)
        switch kind {
        case .permissionDenied:
            // どちらの構成も立っていない (ありえないはず) ときは両方を出す —
            // 導線が 1 つも無い権限エラーにしないため。再試行のボタンは出さない:
            // 許可せずに押しても同じ失敗になり、画面収録の許可は再起動後にしか
            // 効かない (CLAUDE.md §5-6) ので、まず設定へ案内する
            // 文面も構成に合わせる — マイクだけの録画に «画面収録の許可と再起動» を
            // 案内すると、不要な権限を求める誤案内になる
            switch (usesScreenCapture, usesMicrophone) {
            case (true, false):
                return .init(kind: kind, message: String(localized: "画面収録の権限が許可されていません。システム設定で Kilde の画面収録を許可し、Kilde を再起動してから、もう一度録画してください。"),
                             actions: [.openScreenRecordingSettings])
            case (false, true):
                return .init(kind: kind, message: String(localized: "マイクの権限が許可されていません。システム設定で Kilde のマイクの使用を許可してから、もう一度録画してください。"),
                             actions: [.openMicrophoneSettings])
            default:
                return .init(kind: kind, message: String(localized: "録画に必要な権限 (画面収録またはマイク) が許可されていません。システム設定で Kilde を許可してから、もう一度録画してください。画面収録の許可は Kilde を再起動すると有効になります。"),
                             actions: [.openScreenRecordingSettings, .openMicrophoneSettings])
            }
        case .deviceNotFound:
            return .init(kind: kind, message: String(localized: "録画対象のウィンドウ・ディスプレイ、または音声の入力デバイスが見つかりませんでした。対象を選び直してから、もう一度録画してください。"),
                         actions: [.reselectTarget, .retry])
        case .noVideoFrames:
            return .init(kind: kind, message: String(localized: "画面の映像を取得できませんでした。録画を始めてすぐに停止した場合は、少し長めに録画してください。そうでない場合は、画面がスリープやロック中でないこと、録画対象のウィンドウが表示されていることを確かめてから、もう一度録画してください。"),
                         actions: [.retry])
        case .insufficientDiskSpace:
            return .init(kind: kind, message: String(localized: "保存先の空き容量が足りません。不要なファイルを削除するか保存先を変更してから、もう一度録画してください。"),
                         actions: [.chooseOutputFolder, .retry])
        case .captureStartFailed:
            return .init(kind: kind, message: String(localized: "画面の収録を開始できませんでした。少し待ってから、もう一度録画してください。改善しない場合は Kilde を再起動してください。"),
                         actions: [.retry])
        case .micStartFailed:
            return .init(kind: kind, message: String(localized: "マイクを開始できませんでした。ほかのアプリがマイクを使っていないか確かめるか、別の入力デバイスを選んでから、もう一度録画してください。"),
                         actions: [.reselectTarget, .retry])
        case .writerFailed:
            return .init(kind: kind, message: String(localized: "録画ファイルの書き込みに失敗しました。保存先に書き込めるか、空き容量が足りているかを確かめるか、保存先を変更してから、もう一度録画してください。"),
                         actions: [.chooseOutputFolder, .retry])
        case .targetUnavailable:
            return .init(kind: kind, message: String(localized: "録画対象のウィンドウや範囲が小さすぎるか、画面の外にあります。対象を画面内に表示するか選び直してから、もう一度録画してください。"),
                         actions: [.reselectTarget, .retry])
        case .hdrFailed:
            return .init(kind: kind, message: String(localized: "HDR での録画を準備できませんでした。もう一度録画してください。改善しない場合は別のディスプレイを選ぶか、Kilde を再起動してください。"),
                         actions: [.reselectTarget, .retry])
        case .outputFileFailed:
            return .init(kind: kind, message: String(localized: "保存先に録画ファイルを作成できませんでした。保存先のフォルダがあり書き込めるかを確かめるか、保存先を変更してから、もう一度録画してください。"),
                         actions: [.chooseOutputFolder, .retry])
        case .deviceIOFailed:
            return .init(kind: kind, message: String(localized: "音声デバイスの情報を取得できませんでした。デバイスを接続し直すか別のデバイスを選んでから、もう一度録画してください。"),
                         actions: [.reselectTarget, .retry])
        case .engineError:
            return .init(kind: kind, message: String(localized: "録画で予期しない問題が起きました。もう一度録画してください。改善しない場合は Kilde を再起動してください。"),
                         actions: [.retry])
        }
    }

    /// 失敗表示 (パネルの赤字と失敗通知の本文) の文面と案内を決める。
    ///
    /// **準備中に利用者が止めたもの (`stopRequestedDuringPreparation`、またはエンジンの
    /// `recorder.cancelledDuringPreparation`) は従来の表示のまま** — 失敗通知を抑止している «中止» と同じ根拠 (RecordingController の
    /// .failed のコメント)。自分で止めた録画に «権限を確認して» 等の案内を出すと
    /// 誤報になるため、案内は出さずに表示も変えない。
    /// 部分ファイルの 1 行 (`partialFileExists`) は従来と同じ文面・条件で付ける
    static func presentation(for error: KilError, partialFileExists: Bool, outputURL: URL?,
                             stopRequestedDuringPreparation: Bool, usesScreenCapture: Bool,
                             usesMicrophone: Bool)
        -> (message: String, guidance: RecordingRecoveryGuidance?) {
        // エンジンが «準備中に停止した» と返したもの (recorder.cancelledDuringPreparation)
        // も中止として扱う — 計測の classify と同じ根拠。停止要求の搬送経路が変わって
        // GUI のフラグが立たなくても、中止に «再試行» 等の案内を出さないため
        let isCancel = stopRequestedDuringPreparation
            || error.code == .recorderCancelledDuringPreparation
        let guidance = isCancel
            ? nil
            : make(for: error, usesScreenCapture: usesScreenCapture, usesMicrophone: usesMicrophone)
        var message = guidance?.message ?? "\(error)"
        if partialFileExists, let outputURL {
            message += "\n" + String(localized: "不完全なファイルが残っています: \(outputURL.path)")
        }
        return (message, guidance)
    }
}
