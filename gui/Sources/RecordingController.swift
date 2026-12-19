import Foundation
import KildeCore

/// 録画セッションの GUI 側の持ち主 (issue #18)。
///
/// AppDelegate が 1 つだけ持ち、ポップオーバー (ContentView) は状態を表示して操作を渡すだけ。
/// Recorder への参照とイベント購読をビューから切り離しているので、ポップオーバーを閉じても
/// 録画は続く (issue #18 の受け入れ条件)。録画そのものは CLI と同じ `Recorder` が行う
@MainActor
final class RecordingController: ObservableObject {
    enum Phase: Equatable {
        case idle
        /// 権限確認・デバイス解決・ストリーム構築中
        case starting
        case recording
        case paused
        /// 停止後のファイナライズ中
        case finalizing
        case finished(URL)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isPaused = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var outputBytes: Int64 = 0
    /// ソースのラベル (system / mic / dev:<名前>) ごとの直近のピーク (0...1)
    @Published private(set) var peaks: [String: Float] = [:]
    @Published private(set) var warnings: [String] = []
    @Published private(set) var outputURL: URL?
    /// 直近の失敗に対する回復の案内 (issue #720)。phase が `.failed` のときだけ意味を持ち、
    /// 準備中に利用者が止めたもの (従来どおりの表示) は nil。パネルはこれを見て
    /// 種別に応じた導線 (設定を開く・選び直す・再試行) を並べる。
    /// **Phase の associated value に入れない** — `.failed(String)` は通知・
    /// メニューバー・セルフテストなど多くの箇所が文字列として見ており、
    /// 案内の追加のためにその全てを書き換える理由が無い
    @Published private(set) var failureGuidance: RecordingRecoveryGuidance?

    private var recorder: Recorder?
    /// 録画セッション中のディスプレイのアイドル スリープ防止 (issue #516)。
    /// start() で映像ありのセッションなら取得し、結果確定 (.completed / .failed) で
    /// 解放する。ここ (AppDelegate が持つ録画モデル) に置くことで、手動録画と
    /// 会議の自動録画 (MeetingAutoRecorder) の両経路で効く
    private let sleepGuard = DisplaySleepGuard()
    /// 終了ハンドラと、紐付くセッション。
    /// セッションを持たないと、別のセッションのハンドラまで発火させてしまう。
    /// `nil` は「まだ始まっていない次のセッション」を意味し、`start()` が引き受ける
    private var sessionEndHandlers: [(session: Recorder?, handler: () -> Void)] = []

    /// 録画完了の通知先 (issue #20)。AppDelegate が生成して渡す。
    /// GUI 専用の機能なので Recorder / KildeCore には持たせない
    var notifier: RecordingNotifier?

    /// 録画の «失敗 / 中止» の計測の門 (issue #715)。«1 セッション 1 回» を
    /// このクラスが保証するため、Controller は開始で beginSession()、
    /// .failed の到達で report() を呼ぶだけ。送信先は既定の UsageAnalytics
    private let failureReporter: RecordingFailureReporter

    /// `failureReporter` はセルフテスト (SelfTestRecordingRecovery) が送信先を
    /// 差し替えるための注入口。アプリ本体 (AppDelegate) は nil (既定の送信先) で生成する。
    /// 既定引数に `RecordingFailureReporter()` を書かないのは、既定引数が nonisolated の
    /// 文脈で評価され、MainActor の初期化子を呼べないため
    init(failureReporter: RecordingFailureReporter? = nil) {
        self.failureReporter = failureReporter ?? RecordingFailureReporter()
    }

    /// 実際に収録が始まった時刻 (.recording に入った瞬間) と、
    /// 停止して finalizing に入った時刻。
    ///
    /// 通知に出す長さを **progress の最終値から取らない**ために持つ — progress は
    /// 0.5 秒周期なので、短い録画では 1 度も届かず `00:00` になってしまう。
    /// 起点を `start()` の呼び出しではなく `.recording` への遷移にしているのは、
    /// **準備フェーズ (権限確認・デバイス解決・ストリーム構築) を長さに混ぜないため** —
    /// 準備は数秒かかることがあり (issue #70)、そのぶん «実収録時間» が水増しされる。
    /// 終点を `.finalizing` にしているのも同じ理由で、writer の finish は収録ではない
    private var recordingStartedAt: Date?
    private var stoppedAt: Date?
    /// 完了時に確定した実収録時間 (準備フェーズと一時停止を除く)。評価依頼 (issue #156)
    /// の 15 秒判定はこの値を使う — progress の `elapsed` は 0.5 秒周期の刻みなので、
    /// 閾値ぎりぎりの録画で最後の更新が 14.5 秒のまま止まり «15 秒以上録ったのに
    /// 数えられない» ことがある。通知 (`notifyCompleted`) と同じ値
    private(set) var lastRecordedDuration: TimeInterval = 0
    /// 実収録開始前に stop() が呼ばれたか (準備中の失敗が自発的な停止かの判定に使う)
    private var stopRequestedDuringPreparation = false
    /// 今のセッションが «アプリの音声» を使うか (issue #364)。start() の options から
    /// 確定させ、recording_start 計測に渡す (セッションごとの属性)
    private var usesAppAudio = false
    /// 今のセッションの収録対象ウィンドウの区分 (issue #429)。start() の options から
    /// 確定させ、recording_start の window_service に渡す。ウィンドウ収録でなければ nil
    private var windowService: WindowService?
    /// 今のセッションが画面収録 (SCK) / マイク・入力デバイスを使う構成か (issue #720)。
    /// 権限の失敗 (`.permission`) はエンジンのエラーから画面収録とマイクを区別
    /// できないので、回復の案内で «どの設定画面を開くか» を構成から決めるために持つ
    private var usesScreenCapture = false
    private var usesMicrophone = false

    /// 録画が進行中か。
    ///
    /// **通知の登録待ち (`awaitingNotification`) はここに含めない。** `phase` は
    /// `.finished` / `.failed` を先に立ててから通知を出すので、含めると録画が
    /// 終わっているのに «進行中» の 2 秒ができてしまう — ポップオーバーが
    /// 「準備中…」のまま固まり、停止直後の再開が二重起動ガードに掛かり、
    /// ホットキーが「停止」側へ分岐する。終了を待たせたいのは
    /// `applicationShouldTerminate` だけなので、そこで個別に見る
    var isActive: Bool { Self.isActive(phase) }

    /// `isActive` の判定の正本。**引数の phase** から計算する — @Published の
    /// willSet sink (AppDelegate) ではプロパティ `isActive` がまだ前の値を見るため、
    /// 流れてきた値から判定したい呼び出し側のために公開している
    static func isActive(_ phase: Phase) -> Bool {
        switch phase {
        case .starting, .recording, .paused, .finalizing: return true
        case .idle, .finished, .failed: return false
        }
    }

    /// 通知の登録完了 (またはタイムアウト) を待っているセッション。
    /// アプリ終了の保留判定にだけ使う (`isActive` とは別物)。
    ///
    /// **単一の Bool にしない** — 旧セッションの通知が完了したときに新セッションの
    /// 待ちまで解除してしまい、A の通知待ち中に B を始めて終了すると
    /// B の完了通知が失われる
    private var notificationWaiters: Set<ObjectIdentifier> = []

    /// 通知の登録を待っているセッションがあるか
    var awaitingNotification: Bool { !notificationWaiters.isEmpty }

    func start(_ options: RecordOptions) {
        guard !isActive else {
            // 既に録画中で options を使わないとき、makeOptions が確保した予約だけが
            // 0 バイトのファイルとして残る — Recorder に渡らないため誰も消さない
            if let r = options.outputReservation, !r.removeIfStillReserved() {
                // この経路は Recorder に渡らないため cleanupWarnings も出ない —
                // 残留予約が黙らないよう stderr に直接出す
                FileHandle.standardError.write(
                    "WARNING: 予約した出力ファイルを削除できませんでした: \(r.url.path)\n"
                        .data(using: .utf8)!)
            }
            return
        }
        recordingStartedAt = nil
        stoppedAt = nil
        stopRequestedDuringPreparation = false
        // このセッションの «失敗 / 中止» の計測の受け付けを始める (issue #715)。
        // 二重起動ガードを通過した後 (このセッションが実際に始まる) で呼ぶ —
        // 通らなかったときに受け付けを始めると、«始まっていない録画» の
        // 失敗報告の受け皿ができてしまう。«1 セッション 1 回» は
        // RecordingFailureReporter 側の保証
        failureReporter.beginSession()
        // **GUI はセッションが終わっても生き続け、次の録画を受け付ける (issue #95)。**
        // 失敗経路で `stopCapture()` を待たずに次を始めると、未完了の停止が次の
        // `startCapture()` と重なり、#70 / #95 が実測した replayd の楔付け
        // (SIGKILL でも 60 秒回復しない) を起こす。引数は let なので複製して立てる
        var sessionOptions = options
        sessionOptions.callerOutlivesSession = true
        // «アプリの音声» を使う構成か (issue #364)。計測の recording_start に
        // 構成の属性として載せる (語彙は 2 値 — UsageAnalytics.recordingStarted のコメント)。
        // **options から確定させる** — setup の現在値を後から読むと、«開始した構成» と
        // «表示中の構成» が録画中の変更でずれる (文字起こしの enqueue と同じ経路の選択)
        usesAppAudio = sessionOptions.audioSources.contains { source in
            if case .app = source { return true }
            return false
        }
        // 収録対象がウィンドウのとき、その区分 (会議サービス・動画サービス等) を確定させる
        // (issue #429)。usesAppAudio と同じく «開始した構成» を計測に渡すため、ここで
        // 確定させる。GUI の makeOptions は windowID 1 つだけを windowMatches に入れる
        // (RecordRequest.makeOptions) ので、数字として読めない要素 (CLI の --window の
        // タイトル指定を手編集 config で再現した場合) は «区分不明» としてパラメータを
        // 省く。問い合わせは CGWindowList で、SCK の録画開始と競合しない
        // (WindowService.classify(windowID:) のコメント)
        windowService = sessionOptions.windowMatches.count == 1
            ? UInt32(sessionOptions.windowMatches[0]).flatMap(WindowService.classify(windowID:))
            : nil
        // 回復の案内 (issue #720) で開く設定画面を決めるための構成。usesAppAudio と同じく
        // «開始した構成» から確定させる。前のセッションの案内はここで消す
        usesScreenCapture = sessionOptions.usesScreenCapture
        usesMicrophone = sessionOptions.audioSources.contains { source in
            switch source {
            case .mic, .device: return true
            default: return false
            }
        }
        failureGuidance = nil
        // 録画セッションの間だけディスプレイのアイドル スリープを防ぐ (issue #516)。
        // 消灯中は SCK がフレームを出さないため、離席中のスリープで «フレームの欠落»
        // と «早期ファイナライズ» が起こる。準備フェーズ (権限確認・デバイス解決・
        // ストリーム構築) も含めて取得する — 開始直後の消灯は 0 フレームの失敗になるため。
        // 音声のみの録画は消灯の影響を受けないので効かせない (挙動を変えない)
        if DisplaySleepGuard.shouldPrevent(wantsVideo: sessionOptions.wantsVideo) {
            sleepGuard.acquire()
        }
        let recorder = Recorder(options: sessionOptions)
        self.recorder = recorder
        // **開始前に登録されたハンドラをこのセッションへ移す。** SelfTest は
        // start() の前に whenSessionEnds を呼ぶので、登録時点の recorder は nil。
        // 移さないと endSession が渡す非 nil の session と一致せず、
        // **セルフテストの完了ハンドラが永久に発火しない** (T11 の録画経路が終わらない)
        for index in sessionEndHandlers.indices where sessionEndHandlers[index].session == nil {
            sessionEndHandlers[index].session = recorder
        }
        phase = .starting
        isPaused = false
        elapsed = 0
        outputBytes = 0
        peaks = [:]
        warnings = []
        outputURL = options.outputURL
        // Recorder.events は start() の前に購読する契約 (購読前のイベントは捨てられうる)。
        // この Task は MainActor を引き継ぐので、handle は常にメインスレッドで走る
        let events = recorder.events
        Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        }
        recorder.start()
    }

    /// 停止を要求する (SIGINT / --duration と同じ経路。冪等)。完了は phase の変化で分かる
    func stop() {
        // 収録が始まる前の停止要求を覚えておく。準備中の失敗が «ユーザーが止めた»
        // のか «デバイス解決などに失敗した» のかは、これが無いと区別できない
        if recordingStartedAt == nil { stopRequestedDuringPreparation = true }
        recorder?.stop()
    }

    /// 状態イベントを正として表示を切り替える。連打や停止中の操作は Recorder に渡さない
    func togglePause() {
        switch phase {
        case .recording: recorder?.pause()
        case .paused: recorder?.resume()
        default: break
        }
    }

    /// 経過時間の表示 (mm:ss、1 時間以上は h:mm:ss)。メニューバーとポップオーバーで共用
    nonisolated static func formatElapsed(_ elapsed: TimeInterval) -> String {
        let seconds = max(0, Int(elapsed))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// 次のセッション終了 (成功・失敗) で 1 回だけ呼ぶ。アプリ終了時のファイナライズ待ちとセルフテストが使う。
    ///
    /// **登録時点のセッションに紐付ける。** 紐付けないと、旧セッションの通知が
    /// 完了したときに新セッション用のハンドラまで実行してしまい、
    /// `applicationShouldTerminate` が登録した終了応答が**ファイナライズ前に返って
    /// プロセスが落ちる** — 「停止しても必ずファイナライズする」に反する
    func whenSessionEnds(_ handler: @escaping () -> Void) {
        sessionEndHandlers.append((session: recorder, handler: handler))
    }

    private func handle(_ event: RecorderEvent) {
        switch event {
        case .stateChanged(let state):
            switch state {
            case .preparing, .armed:
                isPaused = false
                phase = .starting
            case .recording, .paused:
                // 収録が実際に始まった瞬間。準備フェーズを長さに含めない
                if recordingStartedAt == nil {
                    recordingStartedAt = Date()
                    // 録画開始の計測 (issue #343)。«試行 → 完了» のファネルの始点。
                    // Firebase が無い構成 (セルフテスト・Debug) では
                    // UsageAnalytics 内で跳ねるので、ここからは送信条件を気にしない
                    UsageAnalytics.recordingStarted(
                        usesAppAudio: usesAppAudio, windowService: windowService)
                }
                isPaused = state == .paused
                phase = isPaused ? .paused : .recording
            case .finalizing:
                // 収録が止まった時刻。ここから先 (writer の finish) は録画時間ではない
                if stoppedAt == nil { stoppedAt = Date() }
                isPaused = false
                phase = .finalizing
            // 結果は .completed / .failed で確定させる (done / error の遷移は必ずその直前に来る)
            case .idle, .done, .error: break
            }
        case .progress(let progress):
            elapsed = progress.elapsed
            outputBytes = progress.outputBytes
            peaks = progress.peaks
        case .cleanupWarning(let warning):
            // monitor の既定出力の復元失敗など。録画は成立しているので結果と一緒に見せる
            warnings.append(warning)
        case .completed(let summary):
            isPaused = false
            // 結果が確定したのでスリープの防止を下ろす (issue #516)。
            // **endSession ではなくここで解放する** — endSession は完了通知の待ちの
            // 間に次のセッションが始まったあとに走ることがあり、そこで解放すると
            // 次のセッションの防止まで消える (DisplaySleepGuard の参照カウントは
            // この解放と次の start() の取得が重なっても正しく対になる)
            sleepGuard.release()
            // 実収録時間の確定は **phase 更新の前**。評価依頼 (issue #156) の sink は
            // .finished の willSet の次の MainActor ホップで lastRecordedDuration を
            // 読む — 更新後に計算すると sink が古い値 (0) を見てしまう
            let recorded = recordingStartedAt.map { started in
                max(0, (stoppedAt ?? Date()).timeIntervalSince(started) - summary.pausedDuration)
            } ?? 0
            lastRecordedDuration = recorded
            // 録画完了の計測 (issue #159)。«月間アクティブ (録画完了)» «録画完了 3 回
            // 以上のユーザー率» «チャネル別の内訳» の基礎。Firebase が無い構成
            // (セルフテスト・Debug) では UsageAnalytics 内で跳ねるので、ここからは
            // 送信条件を気にしない。文字起こしの transcription_complete (#153) と
            // 同じく «完了» だけを送る — «完了へ至らなかった» 側は recording_fail /
            // recording_cancel (issue #715) が種別つきで別に数える (個別の調査は
            // 通知と Crashlytics の方で分かる)
            UsageAnalytics.recordingCompleted(recordingDuration: recorded)
            // **キャプチャの中断 (issue #298)。** エンジンが SCK ストリームの自停止を
            // 検知した完了。ファイルは成立しているが «利用者が意図した長さ» ではないため、
            // 通知の文面を替え、エンジンの詳細文 (OS のエラーを含む) をポップオーバーの
            // warnings にも残して何が起きたか後から分かるようにする。
            // 判定は DESIGN.md で定義された Summary.captureInterrupted に寄せる —
            // interruptionReason は必ず組で設定されるが (Recorder が同じ値から
            // 構築する)、GUI が見るフィールドを文書と揃えておく。
            // **エンジン v0.9.0 (kilde-cli-swift#73) からは中断後に自動リスタートし、
            // 同一ファイルへの録画を継続する**。通知の文面は次の 3 状態で分ける:
            //   - captureInterrupted == false → 通常の «保存しました»。ただし中断から
            //     自動で再開した実績があれば (captureRestartCount > 0) «自動で再開» の
            //     ひとことを添える — このとき未回収の中断は無いので «最後まで» が成立する
            //   - captureInterrupted == true && restartCount == 0 → 1 回も再開できず
            //     早期ファイナライズ。従来どおり «中断された» 文面
            //   - captureInterrupted == true && restartCount > 0 → 途中の再開には
            //     成功したが**最後の中断で使い切って**早期ファイナライズ。ファイルは
            //     途中までなので «中断された» 文面を使う (cubic の指摘 — restartCount > 0
            //     だけだと部分ファイルに «最後まで録画した» と誤表示する)
            let interrupted = summary.captureInterrupted
            let interruptedReason = interrupted ? summary.interruptionReason : nil
            let recoveredRestarts = interrupted ? 0 : summary.captureRestartCount
            if let interruptedReason {
                warnings.append(interruptedReason)
            }
            phase = .finished(summary.outputURL)
            // 通知は endSession の前に出す — endSession はハンドラ経由でアプリを
            // 終了させることがあり (applicationShouldTerminate の待ち)、
            // 後に置くと «終了時に録画を止めた» 場合に通知が出ないまま消える
            // .recording に到達しないまま完了することはないはずだが、到達していなければ
            // 収録時間 0 として扱う (準備中に止めた場合など)
            notifyThenEndSession { [weak self] done in
                self?.notifier?.notifyCompleted(url: summary.outputURL, elapsed: recorded,
                                                bytes: self?.outputBytes ?? 0,
                                                interruptionReason: interruptedReason,
                                                recoveredRestarts: recoveredRestarts,
                                                completion: done)
            }
        case .failed(let error, let partialFileExists):
            isPaused = false
            // 失敗でも結果は確定 — スリープの防止を下ろす (issue #516、
            // completed と同じ理由で endSession ではなくここで解放する)
            sleepGuard.release()
            // 録画の «失敗 / 中止» の計測 (issue #715)。«試行 → 完了» のファネルの
            // «どこで落ちたか» を種別つきで送る。収録が始まっていなければ
            // recording_length を送らない («収録開始前 (準備中) の失敗» と読める)。
            // 失敗では Summary が無く一時停止の時間を引けないため、長さは
            // recording_complete と違い **一時停止を含む** (区分の粗さに対して許容)。
            // «1 セッション 1 回» の保証は failureReporter 側
            let recordedDuration = recordingStartedAt.map { started in
                max(0, (stoppedAt ?? Date()).timeIntervalSince(started))
            }
            let outcome = RecordingFailureOutcome.classify(
                error, stopRequestedDuringPreparation: stopRequestedDuringPreparation)
            failureReporter.report(outcome, recordedDuration: recordedDuration)
            // 表示と通知の文面は種別に応じた回復の案内にする (issue #720)。エンジンの
            // 文面は ja 固定でパスやデバイスの UID・CLI 向けの案内を含みうるため、
            // 案内の経路では表示しない。準備中に利用者が止めたもの (下の suppress と
            // 同じ根拠) は従来の表示のまま — RecordingRecoveryGuidance.presentation
            let presentation = RecordingRecoveryGuidance.presentation(
                for: error, partialFileExists: partialFileExists, outputURL: outputURL,
                stopRequestedDuringPreparation: stopRequestedDuringPreparation,
                // アプリの音声 (process tap) の許可は macOS の «画面とシステムオーディオ収録»
                // 画面 (画面収録と同じ設定画面) にあるため、案内では画面収録側として扱う
                usesScreenCapture: usesScreenCapture || usesAppAudio,
                usesMicrophone: usesMicrophone)
            let message = presentation.message
            failureGuidance = presentation.guidance
            phase = .failed(message)
            // ホットキーで他アプリの前面から始めた録画は、失敗しても画面上に何も出ない。
            // 失敗こそ気づかせる必要があるので通知する (issue #20)
            // 準備中に**ユーザーが自分で止めた**場合だけ失敗通知を抑止する。
            // 映像を 1 フレームも書けずに止めた録画は validateVideoFrameCount により
            // .failed になるが、意図的な即停止まで「録画に失敗しました」と通知するのは
            // 誤報になる。ただし **.recording 未到達というだけで抑止してはいけない** —
            // デバイス解決や SCStream 構築の失敗も同じ条件を満たすので、
            // 本物の失敗まで黙殺してしまう (画面を見ていないユーザーには何も届かない)
            // **`.recording` 未到達では判定できない。** `Recorder.stop()` は停止要求を
            // 積むだけでセッションを中断しないので、準備中に押しても Recorder は
            // 準備を続けて `.recording` を通知し、その直後の `waitForStopOrDuration()`
            // で積まれた要求を受け取って止まる。つまり `recordingStartedAt` は必ず
            // 設定される。抑止の根拠は「収録が始まる前に停止を要求したか」だけ
            // 抑止の根拠は従来どおり停止フラグだけ (エンジンの
            // recorder.cancelledDuringPreparation は停止要求があったときだけ投げられる
            // ので、このフラグに含まれる)。計測の classify も同じフラグを «中止» の
            // 根拠にするが、書きかけのファイルを消せなかった場合だけは計測上の失敗に
            // 数える (RecordingFailureOutcome.classify の例外 — 通知の挙動は変えない)
            let suppress = stopRequestedDuringPreparation
            notifyThenEndSession { [weak self] done in
                guard !suppress else { done(); return }
                self?.notifier?.notifyFailed(message: message, completion: done)
            }
            // 画面に出さなくなった元のエラーは調査用に stderr へ残す (Console.app /
            // ターミナル起動で見える。送信はしない)。**MainActor の外で非同期に書く** —
            // stderr の読み手が詰まっても、失敗の表示・通知・終了待ち (2 秒の上限を含む)
            // を止めないため
            if presentation.guidance != nil {
                let line = Data("ERROR: 録画に失敗しました: \(error)\n".utf8)
                DispatchQueue.global(qos: .utility).async {
                    FileHandle.standardError.write(line)
                }
            }
        }
    }

    /// 通知の登録が終わってから `endSession()` を呼ぶ。
    ///
    /// `endSession` は `applicationShouldTerminate` のハンドラ経由で
    /// `NSApp.reply(toApplicationShouldTerminate: true)` を呼ぶことがあり、そこで
    /// プロセスが終わる。`UNUserNotificationCenter.add` は非同期 (XPC) なので、
    /// 待たずに進むと**「録画中にアプリを終了」経路で完了通知が消える**。
    ///
    /// 通知が返らないせいでアプリが終われなくなるのは本末転倒なので、短い上限を置く。
    /// 二重に呼ばれても `endSession` は 1 回だけ走らせる
    private func notifyThenEndSession(_ notify: (@escaping () -> Void) -> Void) {
        // タイムアウトは **このセッションにだけ効かせる**。フラグだけで多重呼び出しを
        // 防いでも、2 秒を超えた後に次の録画が始まっていると、遅れて発火した
        // タイムアウトが**新しいセッションの recorder を破棄**してしまう
        // (停止できない録画が残り、sessionEndHandlers も失われる)
        let session = recorder
        var finished = false
        // 通知の登録を待っている間だけ、このセッションを待ち行列に入れる。
        // applicationShouldTerminate がこれを見て終了を保留する (isActive には
        // 含めない — 含めると «録画が終わっているのに進行中» の 2 秒ができる)
        let waiterKey = session.map(ObjectIdentifier.init)
        if let waiterKey { notificationWaiters.insert(waiterKey) }
        let finish = { [weak self] in
            guard !finished else { return }
            finished = true
            guard let self else { return }
            // **自分のセッションの待ちだけ解除する。** 一括で下ろすと、
            // このセッションの通知完了が新しいセッションの待ちまで消してしまう
            if let waiterKey { self.notificationWaiters.remove(waiterKey) }
            if self.recorder === session {
                self.endSession()
            } else {
                // 別のセッションが始まっているので recorder は破棄しない。
                // **このセッションに紐付いたハンドラだけは必ず呼ぶ** — 素通りさせると
                // applicationShouldTerminate が待っている終了応答が永久に来ず
                // アプリが終了できなくなる。一方で全部を呼ぶと、進行中の録画の
                // ファイナライズ待ちまで発火してファイルが壊れる
                self.flushSessionEndHandlers(for: session)
            }
        }
        notify(finish)
        // 通知の登録が 2 秒で返らなければ諦めて先へ進む (ファイナライズは済んでいる)。
        // DispatchQueue.asyncAfter に渡すと Sendable 変換の警告 (Swift 6 でエラー) に
        // なるので、MainActor の Task で待つ
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            finish()
        }
    }

    /// 指定したセッションに紐付く終了ハンドラだけを 1 回実行する。
    /// **他のセッションのハンドラは残す** — 進行中の録画のファイナライズ待ちを
    /// 横から発火させないため
    private func flushSessionEndHandlers(for session: Recorder?) {
        let matched = sessionEndHandlers.filter { $0.session === session }
        sessionEndHandlers.removeAll { $0.session === session }
        matched.forEach { $0.handler() }
    }

    private func endSession() {
        let ended = recorder
        recorder = nil
        peaks = [:]
        flushSessionEndHandlers(for: ended)
    }
}
