import AVFoundation
import Foundation
import KildeCore
import os

/// 録画後の文字起こしの実行と状態の持ち主 (issue #146)。
///
/// AppDelegate が 1 つだけ持つ (RecordingController と同じ持ち主 — CLAUDE.md §5-3)。
/// 進捗を見るために開いたパネルを閉じた瞬間に処理が死ぬのは «閉じても録画が続く»
/// (issue #18) と同じ事故なので、寿命をビュー (NSPopover の contentViewController)
/// に結び付けない。パネルを閉じても文字起こしは完了まで続く。
///
/// 録画完了 (`RecordingController.Phase.finished`) を AppDelegate が受けて
/// enqueue() する。実行は **1 件ずつ直列** — SpeechTranscriber の文字起こしは
/// 長時間音声で CPU とメモリを大きく使うため並行実行せず、文字起こし中に次の
/// 録画が終わってもキューに積んで順に処理する。**録画は文字起こしの完了を
/// 待たない** — 会議を録り逃す方が大きい問題なので、録画開始の可否に
/// 文字起こしの状態は関与しない。
@MainActor
final class TranscriptionCoordinator: ObservableObject {

    /// 文字起こし 1 件の指示。録画完了時点の選択 (RecordingSetup) を
    /// AppDelegate がスナップショットして作る — 実行までに設定を変えても
    /// «録画したときの設定» で処理する
    struct Job: Identifiable, Equatable {
        let id = UUID()
        /// 元の録画ファイル。サイドカーは TranscriptWriter がこの URL の隣に書く
        let recordingURL: URL
        let format: TranscriptOutputFormat
        /// 録画後の要約 (issue #163)。nil は «要約しない»。非 nil のときは文字起こし後に
        /// 指定テンプレートで要約を生成し、**出力は .md に強制される**
        /// (要約は Markdown の先頭側に載る — TranscriptWriter の契約)。
        /// 録画完了時点の選択 (RecordingSetup) をスナップショットして入れる
        let summaryTemplate: MeetingTemplate?
        /// カスタム指示 (issue #472 — 第三弾 Pro)。nil は «未指定» で 0.28.0 までと
        /// 同一の動作。録画完了時点の setup 値を写像して入れる。**権利の判定は
        /// しない** (summaryTemplate と同じ — 実行時のゲートに一任する)。非空の
        /// 指示に `customInstructions` の権利が無いときは要約をスキップして案内する
        /// (下の pre-check。エンジンの 2 段目ゲート kilde-cli-swift#139 の手前)。
        /// 既定 nil — 後から追加したメンバのため、既存の Job 生成箇所は
        /// 書き換えずに済む (directoryBookmark と同じ形)
        var summaryInstructions: ComposerInstructions? = nil
        /// nil は «端末の言語設定»。実行時に CLI と同じ `.bcp47` 表記へ解決する
        /// (kilde-cli-swift の TranscribeCommand.swift と同じ規約)。
        /// «auto» は録音からの自動判定 (kilde#409 — 設定 UI の «自動 (録音から判定)»)。
        /// トラックごとに解決したロケールで書き起こし、判定不能トラックは端末
        /// ロケールにフォールバックする (kilde-cli-swift#131 と同じ契約)
        let localeID: String?
        /// 録画の長さ (秒)。利用状況計測 (issue #153) の区分だけに使い、UI には出さない。
        /// nil は «不明» (セルフテストの直接 enqueue など) — 計測のパラメータを省略する。
        /// 値そのものは送らない (UsageAnalytics が区分にしてから送る)
        let recordingDuration: TimeInterval?
        /// 保存先フォルダ (recordingURL の親ディレクトリ) の security-scoped
        /// bookmark データ。**通常は enqueue() が設定する** — 呼び出し側は渡さない。
        /// 先に設定する例外は 2 つ: 録画完了通知の «文字起こし» (issue #392 — 録画
        /// 完了時点の bookmark を通知が運ぶ) と、ライブラリのファイル取り込み
        /// (issue #416 — コピーの完了時点では旧保存先の sandbox extension が
        /// 解放されていることがあるため、取り込み開始時に先取りする)。
        /// nil は «非サンドボックスビルド» «既定の ~/Movies (movies entitlement で
        /// 担保)» «bookmark 作成に失敗し、録画開始時の先取りも無かった» のどれかで、
        /// その場合は実行時にフォルダへ従来どおり直接アクセスする (issue #192、
        /// 先取りによる救済は issue #230)
        var directoryBookmark: Data? = nil
    }

    /// 実行 1 件の段階と進捗 (0...1)。
    /// preparingModel の progress 0 は «まだ総サイズが取れていない» ので
    /// UI は不定長表示にする
    enum RunPhase: Equatable {
        case preparingModel(progress: Double)
        /// ロケールの自動判定中 (kilde#409 — Job.localeID == "auto" のときのみ)。
        /// 判定は数秒で終わるので進捗値は持たない (UI は不定長表示にする)
        case detectingLocale
        case transcribing(progress: Double)
        /// 要約の生成中 (issue #163)。文字起こし完了後に走る
        case summarizing(progress: Double)
    }

    /// 最後の失敗。再試行のためにジョブごと覚える (オフラインでのモデル取得
    /// 失敗は、ネットワークが戻れば同じジョブの再実行で成功する)。
    ///
    /// 一方で、**同じジョブをそのまま再実行しても決定論的に再失敗する** 失敗もある —
    /// 端末の言語が文字起こし非対応で、録音からの言語判定もできなかった場合
    /// (UnsupportedDeviceLocaleError)。こちらは失敗表示から対応言語を選んでやり直す
    /// 導線 (issue #697) に変えるため、失敗の種別を **型で** 持つ。案内文はロケール
    /// ごとに変わるので、文字列マッチで判定してはいけない
    struct Failure: Identifiable, Equatable {
        let id = UUID()
        let job: Job
        let message: String
        /// 生のエラー (NSError) 由来の失敗における診断情報 (domain / code / userInfo)。
        /// localizedDescription だけでは «操作を完了できませんでした。（OSStatusエラー-12203）»
        /// のように出自が落ちる (issue #221) ための足場で、UI では選択可能に表示し
        /// バグ報告にそのまま貼れるようにする。**TranscriptionError は nil** —
        /// 説明 (description) を自前で持ち、診断の対象が無いため
        let detail: String?
        /// nil = 通常の失敗。非 nil = `UnsupportedDeviceLocaleError.localeIdentifier`
        /// (非対応だった端末の言語)。失敗表示が «言語» の選択つきで再試行できるか
        /// (`offersLanguageChoice`) の判定に使う (issue #697)
        let unsupportedDeviceLocaleID: String?

        /// 失敗表示に «言語» の選択と «選んだ言語で再試行» を出すか。false は従来どおり
        /// «再試行» (同じジョブの再実行) のみ
        var offersLanguageChoice: Bool { unsupportedDeviceLocaleID != nil }

        /// 失敗の種別を **エラーから** 導いて作る。fail() もセルフテストもこの init を
        /// 通す。種別を引数で別渡しにする形 (memberwise init) にすると、message と種別の
        /// 食い違いをコンパイラが拾えなくなるため、持たせない
        init(job: Job, message: String, detail: String?, error: Error) {
            self.job = job
            self.message = message
            self.detail = detail
            // 文字列マッチではなく型で判定する (UsageAnalytics.errorKind と同じ判定)
            self.unsupportedDeviceLocaleID = (error as? UnsupportedDeviceLocaleError)?.localeIdentifier
        }
    }

    /// 最後の完了。«サイドカーを書きました» の表示と «Finder で表示» に使う
    struct Completion: Equatable {
        let job: Job
        let sidecarURL: URL
        /// 要約を生成したときの結果。nil は «要約なし» (トグルオフ)
        let summary: MeetingSummary?
        /// 要約を生成しなかった理由 (Apple Intelligence 無効など)。
        /// **文字起こし自体は成功している**ので失敗にはせず、案内として通知に載せる (issue #163)
        let summaryNote: String?
    }

    @Published private(set) var running: Job?
    @Published private(set) var runPhase: RunPhase?
    @Published private(set) var queue: [Job] = []
    @Published private(set) var lastFailure: Failure?
    @Published private(set) var lastCompletion: Completion?
    /// 既存サイドカーの確認中 (`enqueueIfNoExistingSidecar`) の録画 URL。
    /// 同一録画への多重確認を防ぎつつ、UI 側 (`isCheckingSidecar`) から確認中状態を表示する (issue #671)
    @Published private var pendingSidecarChecks: Set<URL> = []
    /// 実行中の既存サイドカー確認 Task (`cancelAll` でキャンセルするため保持)
    private var pendingSidecarCheckTasks: [URL: (generation: Int, task: Task<Void, Never>)] = [:]
    /// `cancelAll` の呼び出し世代。確認 Task が `await` から戻ったときに、その間に
    /// 全件中止が走っていればジョブを投入しないようにする
    private var cancelAllGeneration = 0
    /// 完了の世代番号 (`finish` のたびに増える)。`enqueueIfNoExistingSidecar` が
    /// 非同期の既存サイドカー探索中に別経路で完了が起きていないか検知するために使う
    private var completionRevision = 0

    /// Pro 権利の提供元 (issue #169 / #170)。AppDelegate が起動時に
    /// ProCoordinator の現在値を返すクロージャを渡す — **Job のスナップショット
    /// 時点ではなく実行時点の権利**で判定する (購入直後に並んだジョブも、返金後に
    /// 並んだジョブも、実行の瞬間の権利が正しいため)。既定は «権利なし»:
    /// 未配線なら課金対象機能は閉じる (フェイルセーフ — 配線は AppDelegate が
    /// applicationDidFinishLaunching で必ず行う)
    var licenseProvider: () -> LicenseContext = { LicenseContext(entitlement: .none) }

    /// 現在の Pro 権利 (licenseProvider の値)。ProCoordinator を直接持たない画面
    /// (ライブラリウィンドウの «議事録を作成» など) のロック表示に使う —
    /// 権利の持ち主を一元化するため、GUI のどこでもこの経路で読む
    var currentLicense: LicenseContext { licenseProvider() }

    /// 実行中または待機中。メニューバー表示の分岐に使う
    var isBusy: Bool { running != nil || !queue.isEmpty }

    private var task: Task<Void, Never>?
    /// 実行の世代。pump が新しいジョブを始めるたびに増える。Task は同一性比較
    /// (===) できないため、cancelAll の hung 観測が «自分が cancel した実行»
    /// か «猶予中に始まった次の実行» かを区別するのに使う
    private var runGeneration = 0
    /// 現在の実行を始めた時刻 (pump で設定)。処理時間の計測 (issue #153) 用。
    /// ContinuousClock — «かかった時間» の区分には単調時計が適する
    /// (Date は NTP 等で跳ねうる)。計測値そのものは UsageAnalytics で区分化し、
    /// 生の秒数は送らない
    private var runStartedAt: ContinuousClock.Instant?
    /// 現在の実行が security-scoped アクセスを開始した URL (対応する stop を
    /// まだ呼んでいない)。実行は 1 件ずつ直列なので «実行中» は常に高々 1 つ。
    /// start/stop の対応が取れているのが契約 — 開始したら finish / fail /
    /// cancelAll の hung 観測のどれかで必ず解放する (issue #192)
    private var executingScopedURL: URL?
    /// 録画 «開始» 時に先取りした保存先フォルダの bookmark (issue #230)。
    /// 録画 «中» に保存先が変更されると persist() が完了より前に旧フォルダの
    /// sandbox extension を解放し、enqueue 時の bookmark 作成が失敗する —
    /// 開始時点 (extension が生きている) にとっておいたデータをその場合の
    /// 代替に使う。データはアクセス権そのものではない (実行時に resolve +
    /// start する) ので解放の概念はなく、次の録画開始で差し替える
    private var heldDestination: (url: URL, bookmark: Data)?

    /// 完了 1 件ごとに呼ばれる (issue #147)。AppDelegate が «文字起こしを保存しました»
    /// 通知 (RecordingNotifier) につなぐためのフック。**@Published の lastCompletion を
    /// Combine で監視しない** — willSet で流れるので sink の場で読む値は前の完了で、
    /// «この呼び出しがどの完了に対応するか» の対応を取るには delayed な間接参照になる。
    /// 1 対 1 のコールバックの方が «完了したら確実に 1 回呼ばれる» 契約になる
    var onCompletion: ((Completion) -> Void)?

    /// 録画完了時に AppDelegate から呼ぶ。実行は pump() が担当し、
    /// 先に走っている文字起こしがあれば待ち行列に入るだけ。
    ///
    /// **同じ録画のジョブが既に実行中・待機中なら捨てる。** «後から文字起こしする»
    /// (issue #147) が加わって、録画完了の自動投入と手動投入が、あるいは手動投入の
    /// 連打が同じ録画を 2 回走らせる経路ができた。TranscriptWriter は上書きせず
    /// 連番退避するため、2 回走ると `kilde-….md` と `kilde-…-2.md` が並び、
    /// «どちらが正しい文字起こしか» 分からなくなる。«同じ録画のジョブは最大 1 件»
    /// に絞る。録画完了の自動投入は新規ファイルなので影響しない
    func enqueue(_ job: Job) {
        guard running?.recordingURL != job.recordingURL,
              !queue.contains(where: { $0.recordingURL == job.recordingURL }) else { return }
        // 旧保存先フォルダへのアクセスがまだ生きている **この時点** で bookmark を
        // 取っておく (issue #192)。モデル準備 (数百 MB の DL もありうる) の待ち時間に
        // 保存先が変更されて SandboxOutputDirectory.persist() が旧フォルダの
        // sandbox extension を解放しても、実行時に bookmark からアクセスを
        // 取り直せる。捨てられる重複ジョブの前に行わないよう、guard の後で作る
        //
        // **録画 «中» の保存先変更** (issue #230) では、録画完了 (enqueue) より前に
        // persist() が extension を解放済みなので上記の作成は失敗する — 代わりに
        // 録画開始時に先取りした bookmark (holdDestinationForRecording) を使う。
        // 先取りが無い (録画開始後に文字起こしをオフにした等) 場合は従来どおり
        // 失敗通知で可視化される
        //
        // **録画完了通知の «文字起こし» アクション (issue #392)** は、録画完了時点で
        // 作った bookmark を Job に先に載せてくる — 保存先を変えてアプリを再起動した
        // 後のタップでは enqueue のこの時点で旧フォルダへのアクセスが無く、
        // 下の作成は失敗するため。先に載っているものを壊さない
        var job = job
        let directory = job.recordingURL.deletingLastPathComponent()
        if job.directoryBookmark == nil {
            job.directoryBookmark = Self.directoryBookmarkData(forDirectory: directory)
                ?? preheldBookmark(matching: directory)
        }
        queue.append(job)
        pump()
    }

    /// 録画 «開始» 時に、その保存先フォルダの security-scoped bookmark を
    /// 先取りして保持する (issue #230)。AppDelegate の phase sink から、
    /// 録画開始のたびに呼ぶ (bookmark はデータなので解放の概念がなく、
    /// 次の録画開始での差し替えで足りる)。フォルダが bookmark 不要
    /// (既定の ~/Movies) なら保持をクリアする — 古いフォルダの bookmark が
    /// 後の別フォルダの Job に誤って使われる経路を断つため
    func holdDestinationForRecording(at directory: URL) {
        guard let data = Self.directoryBookmarkData(forDirectory: directory) else {
            heldDestination = nil
            return
        }
        heldDestination = (url: directory, bookmark: data)
    }

    /// 先取りした bookmark が、この Job のフォルダ (recordingURL の親) の
    /// ものであるときだけ返す。フォルダ一致を見るのは、保持の後に
    /// «後から文字起こし» で enqueue された別フォルダの Job に、古い
    /// bookmark を渡さないため (issue #230)
    private func preheldBookmark(matching directory: URL) -> Data? {
        guard let held = heldDestination,
              held.url.resolvingSymlinksInPath().standardizedFileURL.path
                  == directory.resolvingSymlinksInPath().standardizedFileURL.path
        else { return nil }
        return held.bookmark
    }

    /// 既存サイドカーが無いときだけジョブを投入する (issue #671)。
    /// 録画完了パネルの «文字起こしする» から呼ぶ。
    ///
    /// - bookmark は MainActor 上で `directoryBookmarkData` → `preheldBookmark` の順に
    ///   先取りして解決する。App Store 版で録画中・録画後に保存先フォルダを変えた場合でも、
    ///   `holdDestinationForRecording` が保持した bookmark で旧フォルダの既存サイドカーを
    ///   検出できる
    /// - サイドカー確認と投入を Coordinator 側で直列化する (`pendingSidecarChecks` で
    ///   同 URL の確認中を排他し、探索中に別経路が投入・完了していた場合は再確認・拒否する)
    ///   ことで、確認直後の完了と競合して `-2` の重複サイドカーを作る経路を断つ
    func enqueueIfNoExistingSidecar(
        _ job: Job,
        onExistingSidecar: @escaping @MainActor (URL) -> Void
    ) {
        let url = job.recordingURL
        guard !isQueuedOrRunning(url), !pendingSidecarChecks.contains(url) else { return }
        let directory = url.deletingLastPathComponent()
        let bookmark = job.directoryBookmark
            ?? Self.directoryBookmarkData(forDirectory: directory)
            ?? preheldBookmark(matching: directory)
        var jobWithBookmark = job
        jobWithBookmark.directoryBookmark = bookmark
        let checkGeneration = cancelAllGeneration
        pendingSidecarChecks.insert(url)
        let checkTask = Task { @MainActor [weak self] in
            defer {
                if let self,
                   self.pendingSidecarCheckTasks[url]?.generation == checkGeneration {
                    self.pendingSidecarCheckTasks.removeValue(forKey: url)
                    self.pendingSidecarChecks.remove(url)
                }
            }
            while true {
                guard let self,
                      !Task.isCancelled,
                      self.cancelAllGeneration == checkGeneration else { return }
                let revisionBefore = self.completionRevision
                let sidecar = await Task.detached(priority: .userInitiated) {
                    Self.existingSidecar(for: url, directoryBookmark: bookmark)
                }.value
                guard !Task.isCancelled,
                      self.cancelAllGeneration == checkGeneration else { return }
                if let sidecar {
                    onExistingSidecar(sidecar)
                    return
                }
                guard !self.isQueuedOrRunning(url) else { return }
                // 探索中に別のジョブが完了していたら、この録画のサイドカーが書かれた
                // 可能性があるため、投入前にもう一度サイドカーを確認する
                if self.completionRevision != revisionBefore {
                    continue
                }
                self.enqueue(jobWithBookmark)
                return
            }
        }
        pendingSidecarCheckTasks[url] = (generation: checkGeneration, task: checkTask)
    }

    /// 録画の既存サイドカー確認が進行中か (`enqueueIfNoExistingSidecar` — issue #671)。
    /// `isQueuedOrRunning` と分離して持つことで、確認中に結果パネルのボタンを
    /// いきなり消さず無効化 + 進捗表示に保てる
    func isCheckingSidecar(_ recordingURL: URL) -> Bool {
        pendingSidecarChecks.contains(recordingURL)
    }

    /// «後から文字起こしする» ボタン (issue #147) の無効化判定。
    /// 同じ録画のジョブが実行中か待機中なら true — enqueue が捨てるので、
    /// «押せるのに押しても何も起きない» ではなく «押せない» を見せる
    func isQueuedOrRunning(_ recordingURL: URL) -> Bool {
        running?.recordingURL == recordingURL
            || queue.contains { $0.recordingURL == recordingURL }
    }

    /// «同じファイルが実行中・待機中か» を **canonical path で** 判定する (issue #523)。
    /// ゴミ箱移動の可否判定に使う — 完全一致 (`isQueuedOrRunning`) だけだと、
    /// ジョブが持つ URL とライブラリの一覧が表記違い (symlink の `/var` ↔
    /// `/private/var`、MAS コンテナ内 Movies の symlink など) のときに
    /// «実行中なのに通ってしまい»、移動済みの録画を実行中のジョブが読み続ける
    /// (cubic レビュー指摘)。`LibraryRecordingCleanup.isSameFile` と同じ
    /// symlink 解決の比較 «だけ» を使う — 完全一致は canonical 比較に含まれる。
    /// **実行時のゲート専用** — symlink 解決はファイルシステムへ触るため、
    /// 一覧の描画ごとに全行で呼ぶとネットワーク保存先で MainActor が止まる
    /// (描画時の無効化は軽い `isQueuedOrRunning` を使い、ここが正門。
    /// cubic レビュー指摘)
    func isQueuedOrRunningSameFile(_ recordingURL: URL) -> Bool {
        let canonical = recordingURL.resolvingSymlinksInPath().standardizedFileURL.path
        if let running = running,
           running.recordingURL.resolvingSymlinksInPath().standardizedFileURL.path == canonical {
            return true
        }
        return queue.contains {
            $0.recordingURL.resolvingSymlinksInPath().standardizedFileURL.path == canonical
        }
    }

    /// «中止»。待機中のジョブを捨て、実行中は Task.cancel() で止める。
    /// running/runPhase は execute の catch 経由でクリアされるまで残す —
    /// ここで即 nil にすると «止まっている途中» に UI が «何もしていない» に見え、
    /// 中止が実際に効いたか分からなくなる。
    ///
    /// 例外: エンジンの SpeechAnalyzer 初期化 (prepareSession) はキャンセルの
    /// 通知窓の外で走るため、この初期化中に cancel すると Task は CancellationError
    /// を投げず await で止まり続ける (実測 — エンジンは pin 固定で直せない)。
    /// Task は強制終了できないので、猶予を過ぎても running が同じ Task のまま
    /// 戻らなければ hung とみなして UI 状態だけ手動で戻す。execute の
    /// finish/fail は `running?.id == job.id` の guard で弾かれるため、hung の
    /// Task が後から戻ってきても状態を壊さない
    func cancelAll() {
        cancelAllGeneration += 1
        for entry in pendingSidecarCheckTasks.values {
            entry.task.cancel()
        }
        pendingSidecarCheckTasks.removeAll()
        pendingSidecarChecks.removeAll()
        queue.removeAll()
        let cancelledGeneration = runGeneration
        let hadRunningTask = task != nil
        task?.cancel()
        guard hadRunningTask else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self else { return }
            // 猶予中に catch 経由で running が空になり、後続ジョブが pump で
            // 始まっていれば世代が進んでいる — 次の実行は触らず何もしない
            guard self.running != nil, self.runGeneration == cancelledGeneration else { return }
            // hung の経路は execute の catch を通らないため、«中止» の計測 (issue #153)
            // をここで送る。通常の中止は fail() が送る — 世代の guard のおかげで
            // 同じ実行から両方が送られることはない
            UsageAnalytics.transcriptionCancelled(
                recordingDuration: self.running?.recordingDuration,
                processingTime: self.takeProcessingTime())
            // hung の実行は finish / fail を通らないため、ここでしか解放されない。
            // 残すと sandbox extension がリークする。hung 判定後も元の Task は
            // cancel() 受け取り後の次の checkCancellation まで生存しうるが、
            // 停止後の残存読み取りに失敗しても fail 側の running?.id ガードが
            // 次のジョブと状態を守る — リーク防止の stop を優先する (issue #192)
            self.stopExecutingScopedAccess()
            self.running = nil
            self.runPhase = nil
            self.task = nil
            self.pump()
        }
    }

    /// 最後の失敗ジョブを先頭に戻して再実行する。
    /// 実行中に押されても待ち行列に入るだけで壊れない (insert 後の pump は
    /// running == nil でなければ何もしない)
    func retryLastFailure() {
        guard let failure = lastFailure else { return }
        retry(failure)
    }

    /// 指定の失敗ジョブを先頭に戻して再実行する (issue #321)。
    /// ライブラリの «再試行» は **画面に出ている失敗** を対象にする —
    /// «その時点の lastFailure» では、表示と押下の間に別の録画が失敗したとき
    /// 違うジョブを再実行しうる (CodeRabbit 指摘)。
    ///
    /// **実行中・待機中の録画は投入しない** (enqueue と同じ «同じ録画のジョブは
    /// 最大 1 件» の契約)。«再試行» を押す前に «後から文字起こし» で同じ録画が
    /// 既に積まれていたとき、二重に積むと TranscriptWriter の連番退避
    /// (`kilde-….md` と `kilde-…-2.md` の並び) が起こるため。対象が現在の
    /// lastFailure と同じときだけ表示を消す — 別の失敗の «再試行» で
    /// パネルの失敗表示まで消さない
    ///
    /// localeID (issue #697): 非対応端末言語の失敗 (`Failure.offersLanguageChoice`) を
    /// **選んだ対応言語で**やり直すときの値。投入するジョブの組み立ては retryJob に
    /// 閉じる (言語選択を offered しない失敗に渡された場合は無視される)。差し替え後の
    /// ジョブは明示ロケールになるので、execute は変えずに «明示ロケールはフォールバック
    /// しない» の現行契約で走る — 選んだ言語で書かれる
    func retry(_ failure: Failure, localeID: String? = nil) {
        let job = Self.retryJob(failure, localeID: localeID)
        guard running?.recordingURL != job.recordingURL,
              !queue.contains(where: { $0.recordingURL == job.recordingURL }) else { return }
        if lastFailure?.id == failure.id {
            lastFailure = nil
        }
        queue.insert(job, at: 0)
        pump()
    }

    /// 再試行に投入するジョブを組み立てる純関数 (issue #697。セルフテスト
    /// KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY が縛る)。
    /// - localeID が nil、または失敗が言語選択を offered しない (通常の失敗) なら
    ///   **元のジョブをそのまま**返す (= 従来の再試行)
    /// - それ以外は localeID だけを差し替えたジョブを返す。recordingURL / format /
    ///   summaryTemplate / summaryInstructions / recordingDuration / directoryBookmark
    ///   は保つ — Job の «録画完了時点の設定で処理する» 契約 (定義のコメント) を、
    ///   言語だけ替えても守るため。**Job にメンバを足したらここでも保つこと** —
    ///   既定値付きで足してもコンパイラは拾えないため (セルフテストの合成ジョブにも足す)
    nonisolated static func retryJob(_ failure: Failure, localeID: String?) -> Job {
        guard failure.offersLanguageChoice, let localeID else { return failure.job }
        // «選んだ対応言語» だけが入る引数。空文字・空白は明示ロケールとして実行できない
        // し、«auto» は自動判定 → 端末ロケール (非対応) へ戻る同じ失敗を繰り返すだけなので、
        // どちらも «指定なし» として扱う (UI は catalog.entries の id しか渡さないが、
        // 引数で受け取る以上ここで閉じる)
        let trimmed = localeID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "auto" else { return failure.job }
        let original = failure.job
        return Job(
            recordingURL: original.recordingURL,
            format: original.format,
            summaryTemplate: original.summaryTemplate,
            summaryInstructions: original.summaryInstructions,
            localeID: trimmed,
            recordingDuration: original.recordingDuration,
            directoryBookmark: original.directoryBookmark)
    }

    private func pump() {
        guard running == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        running = job
        runGeneration += 1
        runStartedAt = .now
        // «開始» は «キューに積まれた時点» ではなく «実行に取りかかった時点» を
        // 数える (issue #153)。積まれたまま実行されなかったジョブは開始にも
        // 終了にも数えない — 前の録画が長時間で、後続が処理されないうちに
        // アプリが終わったケースを «完了率 0%» と誤認させないため
        UsageAnalytics.transcriptionStarted(recordingDuration: job.recordingDuration)
        // 最初の進捗が届くまでの仮表示。モデル取得なのか文字起こしなのかは
        // execute が modelAssetStatus の結果で確定させる
        runPhase = .preparingModel(progress: 0)
        execute(job)
    }

    private func execute(_ job: Job) {
        // 保存先フォルダの security-scoped アクセスを先に開始する (issue #192)。
        // モデル準備の待ち時間の間に保存先が変更されても、以降の録画ファイルの読みと
        // サイドカーの書き出しが旧フォルダで通る。resolve に失敗した場合 (フォルダが
        // 消えた等) はアクセスなしで進める — 文字起こしは従来どおり失敗し、
        // 失敗通知で可視化される
        startScopedAccess(for: job)
        // ロケールの解決は **enqueue 時ではなく実行時** に CLI と同じ
        // `Locale.current.identifier(.bcp47)` で行う (TranscribeCommand.swift と同じ規約)。
        // "auto" は録音からの自動判定 (kilde#409) — 下の Task でトラックごとに解決して
        // から文字起こしに入る。フォールバック (= 端末ロケール) になるため
        // 自動判定の失敗が従来挙動 «端末の言語設定« より悪くならない契約
        let localeAuto = job.localeID?.lowercased() == "auto"
        let localeID = (job.localeID != nil && !localeAuto)
            ? job.localeID! : Locale.current.identifier(.bcp47)
        task = Task { [weak self] in
            // この Task は MainActor を引き継ぐので、await の後もメインスレッドで動く。
            // runRecognition の戻り値を受け取るために冒頭で強参照に昇格する —
            // coordinator は AppDelegate がアプリ生存中ずっと持つので、実行期間の
            // 保持で寿命が変わることはない (cancelAll の hung 観測 Task と同じ流儀)
            guard let self else { return }
            do {
                // ロケール自動判定 (kilde#409)。トラックごとに解決する。断続失敗の自動再試行
                // (runRecognition) は同じロケール列を使う。利用者による «再試行« (execute の
                // やり直し) は判定からやり直す — 同一音声への判定は決定論的で、やり直しの
                // コストは数秒のため)
                // resolve は throw しない設計 (判定不能はフォールバックに解決される)
                // «端末の言語設定» (job.localeID == nil) で端末ロケールが SpeechTranscriber
                // 非対応のときは、モデル確認 (recognizeOnce の modelAssetStatus) が
                // .unsupported で確実に落ちる経路の代わりに «自動» と同じ録音からの判定へ
                // 倒す (issue #486)。GA4 の unsupported_locale (issue #478 コメント) の主因
                // «対応外の端末言語» をアプリ内で救える形にする。«自動» の判定候補は
                // 対応ロケールで絞られる (LocaleAutoDetector.defaultCandidates) ので、
                // 判定に成功したトラックは必ず対応ロケールで書かれる。
                // **明示ロケール (手編集 config.json を含む) はフォールバックしない** —
                // ユーザーが選んだ言語を黙って別言語の判定に差し替えると «選んだ言語で
                // 書かれる» の期待を裏切るため、従来どおり modelAssetStatus の
                // .unsupported で落ちる (cubic / CodeRabbit レビュー指摘。Settings の
                // selectionWarning の文言と実挙動を一致させる)
                let fallbackSupported: Bool
                if localeAuto || job.localeID == nil {
                    fallbackSupported = await Self.isLocaleSupported(localeID)
                } else {
                    fallbackSupported = true  // 明示ロケール経路では参照しない
                }
                let perTrackLocales: [String?]?
                if localeAuto || (job.localeID == nil && !fallbackSupported) {
                    if !localeAuto {
                        Self.logger.info(
                            "device locale \(localeID, privacy: .public) is unsupported; falling back to per-track detection (issue #486)")
                    }
                    self.setPhase(.detectingLocale, for: job)
                    perTrackLocales = await Self.resolveAutoLocales(
                        recordingURL: job.recordingURL, fallbackID: localeID)
                    Self.logger.info(
                        "locale auto-detection resolved: \(perTrackLocales?.compactMap { $0 }.joined(separator: ", ") ?? "-", privacy: .public)")
                    // 判定中のキャンセルは resolve が握るのでここで明示的に中止にする
                    try Task.checkCancellation()
                    // 判定不能のトラックはフォールバック (端末ロケール) で書かれる契約
                    // (kilde-cli-swift#131) だが、端末ロケール自体が非対応のときはその契約が
                    // unsupported_locale に化けてしまう。対応済みのロケールで誤言語の全文を
                    // でっち上げるより «対応言語を選んで» と案内して止める — 誤判定の全文は
                    // 黙って生成される分、質として悪い (案内は UnsupportedDeviceLocaleError)。
                    // 判定は SelfTest からも確かめられる純関数 (needsLocaleGuidance) に
                    // 抽出してある
                    if Self.needsLocaleGuidance(
                        perTrackLocales: perTrackLocales, fallbackSupported: fallbackSupported) {
                        throw UnsupportedDeviceLocaleError(localeIdentifier: localeID)
                    }
                } else {
                    perTrackLocales = nil
                }
                // モデル状態の確認から文字起こしまでを 1 か所にまとめ、断続的な失敗の
                // 自動再試行 (runRecognition) の対象にする。**要約とサイドカー書き出しは
                // 対象外** — 要約は FoundationModels (Apple Intelligence)、書き出しは
                // Cocoa のファイル I/O で Speech とは別のスタック。-12203 の観測は無い
                let segments = try await self.runRecognition(
                    job: job, localeID: localeID, perTrackLocales: perTrackLocales)
                // transcribeWithSpeakers は Task.cancel() を見て CancellationError で
                // 中止するが、キャンセル直後に正常完了して返る狭いレースも排除できない。
                // «中止» したのにサイドカーが書かれる経路を write の直前で閉じる
                try Task.checkCancellation()

                // 要約つきの後半処理 (退避 → 要約 → 確定書き出し) は summarizeAndWrite
                // へ抜き出した (kilde#629 — エンジン kilde-cli-swift#153 の
                // TranscriptStash を GUI の要約経路へ適用する)。抜き出しの目的は 2 つ:
                // execute の本体を «録画と文字起こし» に保ち、後半の «ファイルの保全»
                // を 1 つのメソッドで完結させることと、要約ステップを注入できるように
                // して «要約の道中の異常終了でも退避が残る» «中止時は退避も確定も
                // 残らない» をセルフテスト (SelfTestTranscriptStash) で決定的に
                // 確かめられることにすること (エンジンの TranscriptionRun.summarizeAndWrite
                // と同じ検証方式)
                // «自動 (録音から判定)» (または非対応端末フォールバック) でトラックの
                // ロケールが判定されていたら、その先頭の非 nil ロケールから出力言語を
                // 決めて渡す (issue #681)。判定が無いときは nil (= summarizeAndWrite が
                // job.localeID から決める既定経路。日本語のときは従来どおり変わらない)
                let detectedLanguage = Self.detectedOutputLanguage(from: perTrackLocales)
// 判定が無い «端末の言語設定» のジョブは、**文字起こしに実際に渡したロケール**で
                // 決める (レビュー指摘 — PR #685)。要約完了時に `Locale.current` から
                // 決め直すと、長い文字起こしの道中に macOS の言語が変わったときに
                // «文字起こしは旧言語、見出しと要約だけ新言語» になりうる。明示ロケールの
                // ジョブは nil のまま (summarizeAndWrite が job.localeID から決める既定経路)
                let resolvedLanguage = detectedLanguage
                    ?? ((localeAuto || job.localeID == nil)
                        ? OutputLanguage(localeID: localeID) : nil)
                let completion = try await self.summarizeAndWrite(
                    segments, job: job, language: resolvedLanguage)
                self.finish(job: job, sidecarURL: completion.sidecarURL,
                            summary: completion.summary, summaryNote: completion.summaryNote)
            } catch {
                self.fail(job: job, error: error)
            }
        }
    }

    /// 文字起こしジョブの言語設定 (`Job.localeID`) から出力言語を決める純関数
    /// (issue #681 — エンジン kilde-cli-swift#159 の `OutputLanguage` への橋渡し)。
    /// `summarizeAndWrite` で明示の `language` が渡されなかったときの既定計算に使う。
    /// nil / «auto» はエンジン側の `OutputLanguage.init(localeID:)` が端末の言語へ解決する
    nonisolated static func outputLanguage(forLocaleID localeID: String?) -> OutputLanguage {
        OutputLanguage(localeID: localeID)
    }

    /// 録音からの自動判定で得たトラックごとのロケール列 (`perTrackLocales`) から
    /// 出力言語を決める純関数 (issue #681)。空文字・空白のみ・«auto» を除いた先頭の
    /// 具体的なロケールがあれば `OutputLanguage(localeID:)` を返し、無ければ nil
    /// (`summarizeAndWrite` 側で `job.localeID` から決める既定経路) を返す
    nonisolated static func detectedOutputLanguage(
        from perTrackLocales: [String?]?
    ) -> OutputLanguage? {
        guard let perTrackLocales else { return nil }
        for locale in perTrackLocales {
            guard let trimmed = locale?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  trimmed.lowercased() != "auto" else { continue }
            return OutputLanguage(localeID: trimmed)
        }
        return nil
    }

    /// 要約 1 ステップのシグネチャ (MeetingSummarizer.summarize と同じ引数順)。
    /// summarizeAndWrite の `summarize` 引数の注入口 — 検証時はモデルに依らない
    /// スタブを渡す (エンジンの TranscriptionRun.summarize と同じ方式)
    typealias SummaryStep = (
        _ segments: [TranscriptSegment],
        _ template: MeetingTemplate,
        _ license: LicenseContext,
        _ instructions: ComposerInstructions?,
        _ language: OutputLanguage,
        _ onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> MeetingSummary

    /// 文字起こしが成功した後の後半処理: 退避書き出し → 要約 → 中止確認 →
    /// 確定サイドカー書き出し → Completion の構築 (kilde#629 — エンジン
    /// kilde-cli-swift#153 の TranscriptStash を GUI の要約経路へ適用する)。
    ///
    /// 要約 (オンデバイス LLM の map-reduce) は «文字起こし完了 → サイドカー
    /// 書き出し» の間で最も長い区間で、この道中のクラッシュ・SIGKILL・電源断は
    /// 完走済みの文字起こしをどこにも残さない。`summarize` が要求されているときは
    /// **要約の開始前に**完走済みセグメントを退避ファイル (隠しファイル
    /// `.<確定サイドカー名>.stash-<UUID>`) へ書き、後段の経路ごとに扱う:
    /// - 要約の**成功** → 確定サイドカー (要約つき) を既存の TranscriptWriter.write
    ///   (no-replace) で書いて退避を削除
    /// - 要約の**失敗** (kilde-cli-swift#151 と同じ契約 — 下の summaryNote) →
    ///   要約なしの確定を書いて退避を削除
    /// - **中止** (要約ステップの await / 書き出し直前の Task.checkCancellation() —
    ///   ともに isCancellation で集約) → 退避を削除して投げ直す。確定サイドカーも
    ///   書かれない («中止時は**確定ファイル**を書かない» — kilde-cli-swift 側
    ///   DESIGN.md §4 の新契約の維持)
    /// - **異常終了** (クラッシュ / SIGKILL / 電源断) → 削除コードが走らず退避が
    ///   残る (データ保全として意図した挙動)。次回の要約つき実行の冒頭
    ///   (TranscriptStash.recoverOrphans) が連番候補へ回復する
    ///
    /// «確定ファイルの上書き禁止» (kilde-cli-swift#36) は退避によっても壊れない —
    /// 確定は常に TranscriptWriter.write の no-replace 配置で書かれ、退避の確定への
    /// 切替は «確定を書く + 退避を削除する» の組み合わせで実現する (上書きモードは
    /// 使わない — エンジンの PR #158 と同じ判断)。
    ///
    /// `summarize` を注入できるようにしているのは、«要約の失敗 → 保存»
    /// «中止 → 退避も確定も残らない» をモデル・Apple Intelligence に依らない
    /// セルフテスト (SelfTestTranscriptStash) で決定的に検証するため
    func summarizeAndWrite(
        _ segments: [TranscriptSegment],
        job: Job,
        language: OutputLanguage? = nil,
        summarize: SummaryStep? = nil
    ) async throws -> Completion {
        // 要約ありのときは出力を .md に強制する (要約は Markdown の先頭側に載る)。
        // 退避も**同じ形式**で書く — 退避の名前は «確定サイドカーの名前» 由来で、
        // 形式をずらすと回復時の候補名が確定名と食い違う (エンジンの
        // TranscriptionRun も request.outputFormat の 1 つに揃えている)。
        // 見出しの題名 (issue #393) は録画ファイル名から復元する — サイドカーの
        // 名前も見出しも同じ stem 由来なので、経路 (パネル・通知・ライブラリ) に
        // 依らずファイル名だけで決まる
        let outputFormat = job.summaryTemplate != nil ? .markdown : job.format
        let title = Self.meetingTitle(fromRecordingName: job.recordingURL)
        // 出力言語 (issue #681)。呼び出し元から判定済みの言語が渡されなければ
        // job.localeID から決める («auto» / nil はエンジン側で端末言語へ解決)。
        // 退避・要約・確定書き出しの 3 か所に同じ値を渡し、ヘッダーと要約の言語を揃える
        let outputLanguage = language ?? Self.outputLanguage(forLocaleID: job.localeID)

        // 退避書き出し (kilde#629 — エンジン kilde-cli-swift#153)。
        var stashURL: URL?
        if job.summaryTemplate != nil {
            // 前回の異常終了で残った退避があれば、今回の退避を作る前に回復する
            // (エンジンの TranscriptionRun.summarizeAndWrite と同じ順序。作成日時順に
            // 確定サイドカーの連番候補へ no-replace 配置 — 既存の確定は上書きしない)。
            // 回復はベストエフォートで、失敗しても実行は続行する
            TranscriptStash.recoverOrphans(
                besideRecording: job.recordingURL, format: outputFormat)
            do {
                stashURL = try TranscriptStash.write(
                    segments, as: outputFormat, besideRecording: job.recordingURL,
                    title: title, language: outputLanguage)
            } catch {
                // 退避の書き出しに失敗した場合は要約に進まず失敗させる
                // (fail loud — エンジンと同じ。退避なしで要約に進むと、この変更が
                // 塞いだはずの窓が黙って再開するため)
                throw error
            }
        }
        do {
            // 要約の生成 (issue #163)。文字起こしの後に、サイドカーの**書き出しの前**に
            // 行う (エンジンの TranscriptionRun と同じ順序)。要約の生成に**失敗**しても
            // ジョブは失敗にしない — «要約が失敗しても文字起こしは残るべき» (kilde#575) を
            // エンジン (kilde-cli-swift#151 — TranscriptionRun.Outcome.completed の
            // summaryFailure) と同じ契約として GUI 側でも実装する。失敗の事実は
            // 既存の summaryNote 経路 («要約は生成できませんでした (…)» 案内) で伝える。
            // **中止したときだけ**サイドカーを書かない («中止時は確定ファイルを
            // 書かない» 契約 — issue #577 でも変えない)
            var summary: MeetingSummary?
            var summaryNote: String?
            if let template = job.summaryTemplate {
                // Apple Intelligence 無効などの環境では録画・文字起こしを成功させたまま
                // 要約だけをスキップし、理由を案内として運ぶ (issue #163 «無効な環境での案内»)
                if let reason = MeetingSummarizer.unsupportedReason {
                    // String(localized:) を明示する — 生文字列の代入は xcstrings を
                    // 引かず、en などの UI でも ja 文がそのまま通知に載るため (issue #571)
                    summaryNote = String(localized: "要約は生成できませんでした (\(reason))")
                    UsageAnalytics.summarySkipped(
                        .unsupportedEnvironment, recordingDuration: job.recordingDuration)
                } else {
                    // Pro の権利 (issue #169/#170 — 要約は第一弾 Pro 機能)。
                    // UI のロックで要約を選べるのは購入後だけなので、ここに来るのは
                    // 返金で権利を失った・購入前に有効化していた設定が残っている
                    // 場合など。文字起こしは成功させたまま要約だけスキップし、
                    // 案内で伝える (Apple Intelligence 不可の案内と同じ扱い)。
                    // エンジンのゲート (licenseRequired) はこの前段判定の最終防護
                    let license = licenseProvider()
                    if !license.allows(.summary) {
                        summaryNote = String(localized: "要約は生成できませんでした (kilde Pro の購入または購入の復元が必要です)")
                        UsageAnalytics.summarySkipped(
                            .proRequired, recordingDuration: job.recordingDuration)
                    } else if let instructions = job.summaryInstructions,
                              !instructions.isEmpty,
                              !license.allows(.customInstructions) {
                        // カスタム指示 (issue #472) は要約に加えて
                        // customInstructions の権利を要求する (エンジンの 2 段目
                        // ゲートの前段判定 — 要約自体は権利があれば続行できるが、
                        // «指示したのに指示なしで生成される» は誤変換より質が悪い
                        // ので、要約ごとスキップして案内する方針に揃える)
                        summaryNote = String(localized: "カスタム指示は使えませんでした (kilde Pro の購入または購入の復元が必要です)")
                        UsageAnalytics.summarySkipped(
                            .proRequired, recordingDuration: job.recordingDuration)
                    } else {
                        // 要約の開始・完了・失敗 (issue #456)。録画長は文字起こしの
                        // イベントと同じ区分で載せる
                        UsageAnalytics.summaryStarted(recordingDuration: job.recordingDuration)
                        setPhase(.summarizing(progress: 0), for: job)
                        try Task.checkCancellation()
                        let summaryStartedAt = Date()
                        // 要約ステップの決定 (注入があればスタブ、無ければ実物)
                        let step: SummaryStep
                        if let summarize {
                            step = summarize
                        } else {
                            step = { segs, tmpl, lic, inst, lang, onProgress in
                                try await MeetingSummarizer.summarize(
                                    transcript: segs, template: tmpl,
                                    license: lic, instructions: inst,
                                    language: lang, onProgress: onProgress)
                            }
                        }
                        do {
                            summary = try await step(
                                segments, template, license, job.summaryInstructions,
                                outputLanguage,
                                { progress in
                                    Task { @MainActor in
                                        self.setPhase(.summarizing(progress: progress), for: job)
                                    }
                                })
                        } catch {
                            // «中止» だけは従来どおり投げ直す — «中止時は確定ファイルを
                            // 書かない» 契約 (issue #577 でも変えない)。fail は
                            // CancellationError と TranscriptionError.cancelled の両方を
                            // «中止» とみなす (isCancellation と同じ表現) ので、ここでも
                            // 両方を握りつぶさない — 片方だけだと «中止したのにサイドカー
                            // が残る» になりうる (cubic レビュー指摘 — PR #585)。
                            // summarize が TranscriptionError.cancelled を投げる経路は
                            // 現状無いはずだが、fail 側の判定と同じ構造で閉じておく
                            if error is CancellationError { throw error }
                            if let transcriptionError = error as? TranscriptionError,
                               case .cancelled = transcriptionError {
                                throw error
                            }
                            // 要約だけの失敗はジョブを失敗にしない (issue #577 —
                            // «要約が失敗しても文字起こしは残るべき» (kilde#575)。
                            // エンジン kilde-cli-swift#151 と同じ契約)。文字起こしは
                            // 完了しているのでサイドカーを要約なしで保存し、事実は
                            // 既存の summaryNote 経路 («要約は生成できませんでした (…)»
                            // 案内) で伝える。理由の整形はエンジンと同じ優先順位
                            // (summaryFailureNote(of:)) — 同じ事実を CLI と GUI で
                            // 同じ文言にするため
                            summaryNote = "要約は生成できませんでした (\(Self.summaryFailureNote(of: error)))"
                            // 失敗はここで要約のイベントとして数える。throw しないので
                            // 先の fail は transcription_fail を送らない — 文字起こし
                            // 自体の成功と二重計上にならない (従来の«再送出» 指摘と同じ方針)
                            UsageAnalytics.summaryFailed(
                                error, recordingDuration: job.recordingDuration,
                                processingTime: Date().timeIntervalSince(summaryStartedAt))
                        }
                        if summary != nil {
                            UsageAnalytics.summaryCompleted(
                                recordingDuration: job.recordingDuration,
                                processingTime: Date().timeIntervalSince(summaryStartedAt))
                        }
                    }
                }
            }

            // 書き出しの直前にも«中止»を確認する (エンジンの PR kilde-cli-swift#57 と
            // 同じ指摘 — cubic レビュー指摘 PR #585)。要約の長い道中で届いた«中止»を
            // ここで拾わないと «中止したのにサイドカーが残る» になる («中止時は確定
            // ファイルを書かない» 契約)。要約の失敗 → 保存 と 中止 が重なったときは
            // 中止を優先する
            try Task.checkCancellation()

            // TranscriptWriter.write は **最後に 1 回だけ原子的に書く**
            // (一時ファイル + rename)。キャンセルでここへ届かなければサイドカーは
            // 残らない — «キャンセルで出力ファイルが残らない» の根拠
            let writtenURL = try TranscriptWriter.write(
                segments, as: outputFormat, besideRecording: job.recordingURL,
                title: title, summary: summary, language: outputLanguage)
            if let stashURL {
                // 退避を消す**前に**確定サイドカーを耐久化する (エンジンの
                // TranscriptionRun と同じ順序 — fsync は synchronizeSidecarForDurability)。
                // 耐久化できないまま退避を消すと、電源断のタイミングによっては
                // «確定も退避も無い» になりうるため、fsync 失敗時は退避を**残して**
                // 失敗にする (確定サイドカーは書けているので可視だが、退避は隠し
                // ファイルとしてバックアップに残る)
                try Self.synchronizeSidecarForDurability(at: writtenURL)
                // 確定サイドカーの書き出しに成功したので退避は用済み (kilde#629)。
                // ここで削除に失敗しても確定は残っているため、残った退避は次回の
                // 要約つき実行時に回復 (連番へ配置) されるだけにとどまる
                TranscriptStash.remove(stashURL)
            }
            return Completion(
                job: job, sidecarURL: writtenURL, summary: summary,
                summaryNote: summaryNote)
        } catch {
            // «中止» (要約ステップの await で飛んだ中止と、書き出し直前の
            // Task.checkCancellation() の両方がここに集まる)。«中止時は**確定**ファイル
            // を書かない» 契約 (kilde-cli-swift 側 DESIGN.md §4) により確定は
            // 書かれていない — **退避も削除する** (退避は «削除保証つきの一時ファイル»
            // で、残ってよいのは異常終了で削除コードが走らなかった場合だけ —
            // オーナー決定 2026-11-22)。Ctrl+C / SIGTERM / SIGHUP は
            // RecordingController / cancelAll 経由でこの Task キャンセルに集約される。
            // 中止でない例外 (確定書き出しの失敗など) では退避を**残す** — 異常終了と
            // 同じ «次回の要約つき実行時に回復» に委ねる (エンジンの TranscriptionRun
            // と同じ扱い)
            if let stashURL, Self.isCancellation(error) {
                TranscriptStash.remove(stashURL)
            }
            throw error
        }
    }

    /// «中止» の判定 — CancellationError と TranscriptionError.cancelled の両方を
    /// «中止» とみなす (fail の «中止は失敗に数えない» と summarizeAndWrite の
    /// «中止時は退避も削除» で同じ表現を使う。片方だけだと «中止したのに退避が
    /// 残る» になりうる — cubic レビュー指摘 PR #585 と同じ構造)
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let transcriptionError = error as? TranscriptionError,
           case .cancelled = transcriptionError {
            return true
        }
        return false
    }

    /// 確定サイドカーとその親ディレクトリをディスクへ押し込む (fsync)。
    /// エンジンの TranscriptWriter.synchronizeFileForDurability と同じ処理の GUI 側の
    /// 写し — エンジン側は kilde-cli-swift#153 で internal のまま (モジュール外の
    /// GUI からは呼べない) なので、«退避を消す前に確定を耐久化する» 契約だけを
    /// こちらで満たす。エンジンの API を public に広げるより、fsync の部品を
    /// API 面に晒さない方を取った。
    /// **エンジンとの一致を壊さない** — エンジンの実装 (kilde-cli-swift v0.28.0 の
    /// TranscriptWriter.swift) は `FileHandle.synchronize()` + 親ディレクトリの
    /// fsync であり、この写しも同じ構成にする。片側だけ `fcntl(F_FULLFSYNC)` に
    /// 強めたり弱めたりすると «同じ契約の 2 実装が別の耐久性を持つ» になり、
    /// どちらかを直すときにもう片方が黙って古くなる。耐久化の方式を変えるときは
    /// エンジン側の PR で先に変え、この写しを追従させる
    /// sync できない場合は transcriptSidecarWriteFailed で失敗させる
    /// (エンジンと同じ — 呼び出し側は退避を残して失敗にする)
    private static func synchronizeSidecarForDurability(at fileURL: URL) throws {
        do {
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.synchronize()
        } catch {
            throw KilError.failure(
                .transcriptSidecarWriteFailed,
                "ファイルをディスクへ反映できません: \(fileURL.path) (\(error))",
                ["path": fileURL.path])
        }
        // 親ディレクトリも fsync する — rename によるディレクトリエントリの変更は、
        // ディレクトリ自体を sync しないと電源断で消えうる
        let directoryURL = fileURL.deletingLastPathComponent()
        let descriptor = directoryURL.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            // 3 引数形式で C の open(2) を呼ぶ (2 引数は Foundation の使えない
            // 可変長オーバーロードに解決される — エンジンの TranscriptWriter と同じ構造)
            return open(path, O_RDONLY, 0)
        }
        guard descriptor >= 0 else {
            throw KilError.failure(
                .transcriptSidecarWriteFailed,
                "ディレクトリを開けません: \(directoryURL.path)",
                ["path": directoryURL.path])
        }
        defer { close(descriptor) }
        if fsync(descriptor) != 0 {
            let code = errno
            throw KilError.failure(
                .transcriptSidecarWriteFailed,
                "ディレクトリをディスクへ反映できません: \(directoryURL.path) "
                    + "(\(String(cString: strerror(code))))",
                ["path": directoryURL.path])
        }
    }

    /// モデル状態の確認から文字起こしまで (issue #221 の自動再試行の対象区間)。
    /// **1 回だけ** 自動でやり直す — «まれに -12203 で失敗し、再実行で成功する»
    /// (issue #221) をユーザーの手を借りずに通すため。録り逃しに準ずる経験になる
    /// «断続的に失敗した文字起こし» を、既定で 1 回の再試行で回復させる
    private func runRecognition(
        job: Job, localeID: String, perTrackLocales: [String?]?
    ) async throws -> [TranscriptSegment] {
        do {
            return try await recognizeOnce(
                job: job, localeID: localeID, perTrackLocales: perTrackLocales)
        } catch let error where !Task.isCancelled && Self.isTransientRetryable(error) {
            // 再試行の判定を通った失敗。**再試行の事実は統合ログと計測に残す** —
            // «自動で救われた» ことは UI に失敗表示を出さない以上、観測できる場所が
            // ないと «再現頻度の測定» (issue #221) が進まない。domain / code まで
            // (userInfo は載せない) は fail 経路と同じ方針
            Self.logger.error(
                "transcription failed transiently, retrying once: \(Self.diagnosticDetail(error, includeUserInfo: false) ?? "\(error)", privacy: .public)")
            UsageAnalytics.transcriptionRetry(recordingDuration: job.recordingDuration)
            // 即時の再試行は失敗時と同じタイミング条件を再現しうるため短い猶予を置く。
            // «再実行で成功» の実測は人の手での再実行 (秒〜分後) で、1 秒は UX と
            // 回復率の妥協案 — 根拠が出たらここを調整する
            try? await Task.sleep(for: .seconds(1))
            // 猶予中に «中止» されたら再試行に入らない — キャンセルは正規の経路
            try Task.checkCancellation()
            // 2 回目の実行は進捗 0 から始まるので表示も戻す。«進捗が巻き戻る» は
            // «自動でやり直している» の証拠としてそのまま見せる (失敗通知は出さない)
            setPhase(.transcribing(progress: 0), for: job)
            return try await recognizeOnce(
                job: job, localeID: localeID, perTrackLocales: perTrackLocales)
        }
    }

    /// モデル状態の確認・必要ならモデル取得・文字起こし本体の 1 回分。
    /// どの呼び出しも状態を持ち越さない (エンジンが実行ごとに新しい
    /// SpeechTranscriber / SpeechAnalyzer を作る) ので、再試行はこの関数を
    /// もう 1 回呼ぶだけで成立する
    private func recognizeOnce(
        job: Job, localeID: String, perTrackLocales: [String?]?
    ) async throws -> [TranscriptSegment] {
        // モデル状態を先に確認する — unsupportedLocale を文字起こし本体より
        // 先に分かりやすいエラーにするため (CLI と同じ順序)。自動判定のときは
        // トラックごとのロケールの重複除去分を確認する (CLI の TranscriptionRun
        // と同じ形)
        // nil 要素は «そのトラックを localeID (フォールバック) で書き起こす» ので、
        // 1 つでも nil があればフォールバックのモデルも確認対象に含める —
        // 含めないとフォールバック時にモデル未取得で文字起こしが落ちる
        var localesToCheck = (perTrackLocales ?? [localeID]).compactMap { $0 }
        if let perTrackLocales, localesToCheck.count < perTrackLocales.count {
            localesToCheck.append(localeID)
        }
        localesToCheck = Self.orderedUnique(localesToCheck)
        for localeToCheck in localesToCheck {
            let status = try await Transcriber.modelAssetStatus(localeIdentifier: localeToCheck)
            if !status.installed {
                // .installed 以外は取得を試みる。**.unknown も未取得扱い** —
                // エンジンの `installed` 計算プロパティ (TranscriberSync.swift) と
                // 同じ判断 «取得を試みる側に倒す»
                switch status {
                case .unsupported:
                    // installModelAsset も最終的に unsupportedLocale を投げるが、
                    // ここで先に弾くことで «ダウンロードを試みて失敗» を避ける
                    throw TranscriptionError.unsupportedLocale(localeToCheck)
                default:
                    try await Transcriber.installModelAsset(
                        localeIdentifier: localeToCheck,
                        onProgress: { [weak self] progress in
                            // onProgress は @Sendable (別スレッド) から呼ばれるため
                            // MainActor へ非同期で転送する。直接触ると競合になる
                            Task { @MainActor in
                                self?.setPhase(.preparingModel(progress: progress), for: job)
                            }
                        })
                }
            }
        }
        setPhase(.transcribing(progress: 0), for: job)
        // エンジンの SpeechAnalyzer 初期化は withTaskCancellationHandler
        // の登録前に走り、**この窓で cancel されると中止が届かず
        // CancellationError も投げずに await で止まり続ける** (実測)。
        // cancel 済みの Task が初期化に入るのをここで防ぐ — 初期化
        // 実行中に cancel された場合の残りは cancelAll 側の hung 観測
        // タイムアウトで閉じる
        try Task.checkCancellation()
        let transcriber = Transcriber(localeIdentifier: localeID)
        // speakers: nil — トラック数からエンジン側が自動判定する
        // (1 トラック / 合成 = ラベルなし、2 トラック (separate) = 0: 相手 / 1: 自分)。
        // 自動判定 (kilde#409) のときはトラックごとのロケール列を渡す —
        // nil のときは従来どおり単一ロケール (localeID) で全トラック
        if let perTrackLocales {
            return try await transcriber.transcribeWithSpeakers(
                fileURL: job.recordingURL,
                localeIdentifiers: perTrackLocales,
                onProgress: { [weak self] progress in
                    Task { @MainActor in
                        self?.setPhase(.transcribing(progress: progress), for: job)
                    }
                })
        }
        return try await transcriber.transcribeWithSpeakers(
            fileURL: job.recordingURL,
            onProgress: { [weak self] progress in
                Task { @MainActor in
                    self?.setPhase(.transcribing(progress: progress), for: job)
                }
            })
    }

    /// ロケール自動判定 (kilde#409): 録音ファイルの音声トラックごとに
    /// `LocaleAutoDetector.resolve` (kilde-cli-swift#131) でロケールを確定する。
    /// 判定不能・非対応環境・ファイル異常のどれもフォールバック (端末ロケール) に
    /// 解決される — resolve は throw しない設計。音声トラックが読めないときは
    /// フォールバック 1 要素を返し、以降の文字起こし本体が従来どおり
    /// noAudioTrack で失敗を表示する
    private static func resolveAutoLocales(recordingURL: URL, fallbackID: String) async -> [String?] {
        let asset = AVURLAsset(url: recordingURL)
        let trackCount = (try? await asset.loadTracks(withMediaType: .audio).count) ?? 0
        guard trackCount > 0 else { return [fallbackID] }
        var locales: [String?] = []
        locales.reserveCapacity(trackCount)
        for trackIndex in 0..<trackCount {
            let resolution = await LocaleAutoDetector.resolve(
                fileURL: recordingURL,
                trackIndex: trackIndex,
                deviceLocaleIdentifier: fallbackID)
            // 判定不能は **nil** に写す («このトラックは localeID (フォールバック) で
            // 書き起こす» — transcribeWithSpeakers の nil 契約)。書き起こしに使う
            // ロケール自体は判定結果と同じ (fallbackID) なので従来の挙動は変わらないが、
            // «判定できた» と «判定不能でフォールバック» を区別しないと、フォールバック
            // 自体が SpeechTranscriber 非対応のとき (issue #486) に案内付きの失敗へ
            // 分岐できなくなる
            locales.append(resolution.detected ? resolution.localeIdentifier : nil)
        }
        return locales
    }

    /// 出現順を保持したまま重複を除く (モデル確認をロケールごとに 1 回にするため。
    /// CLI の TranscriptionRun と同じ形)
    private static func orderedUnique(_ identifiers: [String]) -> [String] {
        var seen = Set<String>()
        return identifiers.filter { seen.insert($0).inserted }
    }

    /// «フォールバック (端末ロケール) が非対応» のときに、判定不能のトラックを
    /// UnsupportedDeviceLocaleError (対応言語の選択を促す案内) にするかどうかの
    /// 純関数 (issue #486)。perTrackLocales の nil 要素 = «判定不能でフォールバック»
    /// (resolveAutoLocales が写す) を見る。
    ///
    /// 合成音声での実経路テストは «判定不能» を再現できない (SpeakerTranscript.swift
    /// «無音トラックの誤検出» — 純粋な無音でも SpeechTranscriber が短いセグメントを
    /// 出すことがある実測があり、判定が undetermined にならない)。そのためこの
    /// 分岐はセルフテスト (KILDE_GUI_SELFTEST_LOCALE_GUIDANCE) でこの純関数を
    /// 直接確かめる
    nonisolated static func needsLocaleGuidance(perTrackLocales: [String?]?, fallbackSupported: Bool) -> Bool {
        !fallbackSupported && perTrackLocales?.contains(nil) == true
    }

    /// 指定ロケールが SpeechTranscriber の対応一覧に載るか (issue #486)。
    /// «端末の言語設定» の非対応フォールバックの分岐に使う。対応一覧が空の環境
    /// (macOS 26 未満・SpeechTranscriber 無効) は «対応» 扱いにして従来挙動を保つ —
    /// transcriptionAvailable のゲート (RecordingSetup) を通った実行が前提なので、
    /// 一覧照会の結果を使えない環境まで録画後の文字起こしごと落とすべきではない
    ///
    /// セルフテスト用の足場: KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE で指定した
    /// ロケールを «非対応» と見せる。実機では再現が難しい «端末言語が対応外» の経路
    /// («端末の言語設定» のフォールバック) を、この Mac (ja-JP) でも検証できるようにする
    /// ため。SelfTest の起動ゲートを通っていないときは読まない — 一般利用で
    /// 環境変数を置かれても挙動が変わらない
    static func isLocaleSupported(_ identifier: String) async -> Bool {
        if let fake = ProcessInfo.processInfo
            .environment["KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE"],
           !fake.isEmpty,
           SelfTest.isActive,
           Transcriber.normalizedBCP47(fake) == Transcriber.normalizedBCP47(identifier) {
            return false
        }
        let supported = await Transcriber.supportedLocales()
        guard !supported.isEmpty else { return true }
        return supported.contains(Transcriber.normalizedBCP47(identifier))
    }

    /// 実行する録画の保存先フォルダの security-scoped bookmark データ (issue #192)。
    ///
    /// **この機能は MAS 版 (App Store 配布、App Sandbox 有効) だけに意味がある** —
    /// sandbox extension を取り消されるのが問題なので。直接配布ビルド (非サンドボックス)
    /// では extension の仕組み自体が無いため nil を返し、実行時は従来どおり直接アクセスする
    ///
    /// 既定の ~/Movies は movies entitlement
    /// (com.apple.security.assets.movies.read-write) で常に担保されるので、
    /// bookmark を取っても取り直す機会がないだけでなく不要 — nil にして
    /// «bookmark の保持は panel 選択フォルダだけ» に絞る
    /// internal なのは録画完了通知の «文字起こし» アクション (issue #392) が
    /// **録画完了時点** (アクセスが生きている間) の bookmark を通知に持たせるため。
    /// それ以外の呼び出しは Coordinator 内部にとどめる。
    /// `nonisolated` なのは通知側が **MainActor の外** (RecordingNotifier の
    /// «MainActor を塞がない» 方針) で呼ぶため — 中身は引数の URL だけで決まる
    /// 純粋な処理で、Coordinator の状態に触れない
    nonisolated static func directoryBookmarkData(forDirectory directory: URL) -> Data? {
        #if APPSTORE
        // 保存先の正規化 (SandboxSupport.userVisibleMoviesDirectory) は symlink を
        // 解決した実パスを返すので、比較側も解決して揃える。path 文字列で比べるのは
        // getpwuid 経路の URL が appendingPathComponent(isDirectory: true) 由来の
        // 末尾 «/» を持ち、URL 同士の等価だと false になるため (冗長な bookmark
        // 1 件の無駄を避ける — start/stop は対で閉じるので害は無いが、絞る意図が
        // 読み取れる形にしておく)
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path
            != SandboxSupport.userVisibleMoviesDirectory().standardizedFileURL.path
        else { return nil }
        // 作成に失敗した場合 (entitlement の不足、まれな I/O エラー) は
        // 保護なしで続行する — 実行時のアクセス失敗は従来どおり
        // 失敗通知で可視化される (ベストエフォート)
        return try? directory.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil)
        #else
        return nil
        #endif
    }

    /// 録画完了通知の «文字起こし» アクション (issue #392) 用: この録画に
    /// **既にサイドカーがあれば**返す。ライブラリの «文字起こしを開く» (#147) と同じ
    /// 判定で、既存の文字起こしを再実行して `-2` の重複サイドカーを作らない。
    /// bookmark があれば security scope を開いてから探す — 保存先を変えて
    /// 再起動した後のタップでは、これが旧フォルダを覗く唯一の経路
    /// `nonisolated` なのは録画完了通知の応答ハンドラが **MainActor の外**
    /// (RecordingNotifier の «MainActor を塞がない» 方針。cubic レビュー指摘 —
    /// 遅いボリューム・大きいフォルダで UI を止めない) で呼ぶため。中身は
    /// 引数とファイルシステムだけで決まり、Coordinator の状態に触れない
    nonisolated static func existingSidecar(for recording: URL, directoryBookmark: Data?) -> URL? {
        let directory = recording.deletingLastPathComponent()
        var scoped: URL?
        if let data = directoryBookmark ?? directoryBookmarkData(forDirectory: directory) {
            // 解決と scope 開始は run 経路 (issue #192) と同じ形。一時的な走査なので
            // 探索が終わったらすぐ解放する
            var stale = false
            if let resolved = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale),
                resolved.startAccessingSecurityScopedResource() {
                scoped = resolved
            }
        }
        defer { scoped?.stopAccessingSecurityScopedResource() }
        // 候補は **サイドカーの拡張子だけ** に絞る — 絞らないと録画ファイル自身が
        // 同じ stem の候補になり、«既存サイドカー» として録画本体を返してしまう
        // (cubic レビュー指摘。RecordingSetup.reloadRecentRecordings と同じ絞り込み)
        let candidates = ((try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? [])
            .filter { RecordingSetup.transcriptSidecarExtensions.contains($0.pathExtension.lowercased()) }
        return RecordingSetup.transcriptSidecar(for: recording, among: candidates)
    }

    /// 録画ファイル名 `kilde-yyyyMMdd-HHmmss-<題名>.<ext>` (issue #393 のカレンダー連携が
    /// 付けた接尾辞) から題名を復元する。議事録の見出し (TranscriptWriter.write の title) に
    /// 使う — 見出しを stem 全体 (`kilde-20261022-103000-週次定例`) にすると長くて読めない
    /// ため。接尾辞の無い既定名・`-o` の別名録画は nil (TranscriptWriter が既定の stem を
    /// 見出しにする — 従来挙動)
    /// 純関数 (引数だけで決まる) なのでセルフテスト (SelfTestMeeting) が機械的に確かめる
    nonisolated static func meetingTitle(fromRecordingName recording: URL) -> String? {
        let stem = recording.deletingPathExtension().lastPathComponent
        guard stem.hasPrefix("kilde-") else { return nil }
        let afterPrefix = stem.dropFirst("kilde-".count)
        // タイムスタンプ部 (yyyyMMdd-HHmmss = 15 文字) と区切りの `-` を検証する —
        // `kilde-別名` のような手作り名を題名扱いにしない (数字の並びで判別する)
        let stamp = afterPrefix.prefix("yyyyMMdd-HHmmss".count)
        guard stamp.count == "yyyyMMdd-HHmmss".count else { return nil }
        let parts = stamp.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 8, parts[1].count == 6,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        let rest = afterPrefix.dropFirst("yyyyMMdd-HHmmss".count)
        // 区切り `-` の後に続きが無ければ接尾辞は無い
        guard rest.first == "-" else { return nil }
        let title = String(rest.dropFirst())
        return title.isEmpty ? nil : title
    }

    /// 実行の冒頭で、Job が保持する bookmark から保存先フォルダへのアクセスを
    /// 開始する (issue #192)。Job は enqueue 時 (アクセスが生きている間) に
    /// bookmark を作っているので、保存先変更で extension を解放された旧フォルダでも
    /// ここで取り直せる。失敗時はアクセスなしで続行 — 文字起こしは従来どおり
    /// 失敗し、失敗通知で可視化される
    private func startScopedAccess(for job: Job) {
        guard let data = job.directoryBookmark else { return }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &stale),
            url.startAccessingSecurityScopedResource()
        else { return }
        executingScopedURL = url
    }

    /// 現在の実行が開始した security-scoped アクセスを解放する。
    /// finish / fail / cancelAll の hung 観測から呼ぶ — 実行 1 件の終了経路は
    /// この 3 つに全て集約されており、開始したまま残す経路を作らない
    private func stopExecutingScopedAccess() {
        executingScopedURL?.stopAccessingSecurityScopedResource()
        executingScopedURL = nil
    }

    /// 進捗を反映する。**自分がまだ実行中のときだけ** — @Sendable の onProgress
    /// からの MainActor 転送は非同期なので、キャンセル後や次ジョブ開始後に古い
    /// 更新が遅れて届く。それが新しいジョブの進捗を上書きしないよう id で確認する
    private func setPhase(_ phase: RunPhase, for job: Job) {
        guard running?.id == job.id else { return }
        runPhase = phase
    }

    private func finish(
        job: Job, sidecarURL: URL, summary: MeetingSummary?, summaryNote: String?
    ) {
        guard running?.id == job.id else { return }
        // 処理時間は状態を戻す前に読む — runStartedAt はこの実行のもの
        let processingTime = takeProcessingTime()
        stopExecutingScopedAccess()
        UsageAnalytics.transcriptionCompleted(
            recordingDuration: job.recordingDuration, processingTime: processingTime)
        running = nil
        runPhase = nil
        task = nil
        // 完了したら前回の失敗表示を消す — このジョブの成功が «回復» の証拠なのに
        // 失敗が出続けると «まだ壊れている» 誤解を招く
        lastFailure = nil
        let completion = Completion(
            job: job, sidecarURL: sidecarURL, summary: summary, summaryNote: summaryNote)
        completionRevision += 1
        lastCompletion = completion
        // 通知 (issue #147) は **@Published 更新の後に** 呼ぶ — フック側が
        // coordinator の状態 (isQueuedOrRunning 等) を読んでも整合する順序にする
        onCompletion?(completion)
        pump()
    }

    /// 実行の失敗を確定させる («中止» は失敗に数えない — CancellationError と
    /// TranscriptionError.cancelled を«中止»とみなす)。要約だけの失敗は実行側で
    /// summaryNote («要約は生成できませんでした (…)») にして続行するため、ここに
    /// 届く要約まわりのエラーは«中止»だけになった (issue #577)。
    /// hung 観測で止まった実行はこの関数を通らないため、cancelAll 側で送る
    private func fail(job: Job, error: Error) {
        guard running?.id == job.id else { return }
        let processingTime = takeProcessingTime()
        stopExecutingScopedAccess()
        running = nil
        runPhase = nil
        task = nil
        // キャンセル («中止» / Task.cancel()) は失敗に数えない — ユーザーが意図して
        // 止めた正規の経路であり、«失敗しました» と見せると誤報になる。
        // 中途半端なサイドカーは TranscriptWriter が原子的に書くため残らない
        // («中止» の判定は isCancellation — summarizeAndWrite の退避削除と同じ表現)
        let cancelled = Self.isCancellation(error)
        if !cancelled {
            let detail = Self.diagnosticDetail(error, includeUserInfo: true)
            if let detail {
                // «-12203 の出自が分からない» (issue #221) を繰り返さないため、
                // domain / code を統合ログにも残す。Console.app では
                // `log show --predicate 'category == "transcription"'` で追える。
                // **ログに載せるのは domain / code の連鎖まで** — userInfo の値には
                // 録画ファイルのパスが入るおそれがあり、統合ログに public で
                // 書くのは避ける (CWE-532 / CodeRabbit 指摘)。privacy .private にすると
                // 機種内の log show でも <private> に潰れて診断にならないため、
                // 載せる値を絞る。userInfo 付きの全量は UI (選択可能表示) と
                // セルフテスト出力が担う
                Self.logger.error(
                    "transcription failed: \(Self.diagnosticDetail(error, includeUserInfo: false) ?? detail, privacy: .public)")
            }
            lastFailure = Failure(
                job: job, message: Self.describe(error), detail: detail, error: error)
        }
        // «キャンセルは失敗に数えない» (上) と同じ分類で計測のイベントも分ける
        // (issue #153)。失敗に «キャンセル» が混ざると «どこで壊れているか» の
        // 解析が誤る。hung 観測で止まった実行は fail を通らないため
        // cancelAll 側で送る
        if cancelled {
            UsageAnalytics.transcriptionCancelled(
                recordingDuration: job.recordingDuration, processingTime: processingTime)
        } else {
            UsageAnalytics.transcriptionFailed(
                error: error, recordingDuration: job.recordingDuration,
                processingTime: processingTime)
        }
        // 失敗してもキューは続ける — 1 件の失敗で後続の録画の文字起こしまで
        // 落とす理由がない。後続が無ければ pump は何もしない
        pump()
    }

    /// 現在の実行を始めてからの時間 (秒)。計測 (issue #153) 用で、runStartedAt を
    /// 消費する (nil に戻す) — finish / fail / hung 観測のどれか 1 か所でしか
    /// 読めない。nil は «時刻が取れなかった» で、その場合はパラメータを省略する
    private func takeProcessingTime() -> TimeInterval? {
        guard let started = runStartedAt else { return nil }
        runStartedAt = nil
        let duration = started.duration(to: .now)
        return Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1e18
    }

    /// エラーを表示用の 1 行にする。TranscriptionError は CustomStringConvertible で
    /// 日本語文言を持つ。AVFoundation 等の生のエラー (NSError) は localizedDescription
    /// だけだと «The operation couldn't be completed…» で終わるので、
    /// 原因を _underlyingError から掘って見せる
    private static func describe(_ error: Error) -> String {
        if let e = error as? TranscriptionError { return e.description }
        let nsError = error as NSError
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return underlying.localizedDescription
        }
        return nsError.localizedDescription
    }

    /// 断続的な文字起こし失敗のうち、自動再試行で救えるものか (issue #221)。
    ///
    /// 対象は **NSOSStatusErrorDomain の -12203** だけで、エラーの連鎖
    /// (_underlyingError) も辿る — 観測された «OSStatusエラー-12203» という文言は
    /// describe() が underlying を掘った結果かもしれず、«生の OSStatus» と
    /// «ラッパーの underlying» の 2 通りがあり得るため。
    /// -12203 は SDK ヘッダにも公開文書にも無い未文書のコードで、この経路で
    /// OSStatus ドメインを持ちうるのは Speech (SpeechAnalyzer / SpeechTranscriber)
    /// の private スタック — AVFoundation は AVFoundationErrorDomain、要約の
    /// FoundationModels は独自のエラー型、サイドカー書き出しは Cocoa ドメインで
    /// いずれも符号しない。«再実行で成功する» 観測がある一方で出自が特定できないため、
    /// **観測のあったシグネチャにだけ白リストで反応する** — 決定的な失敗まで
    /// 再試行すると長い処理を倍額払うことになる。似たコード (-12204 など) が
    /// 観測されたら fail 経路の診断記録 (issue #221 の足場) の実績をもとにここを広げる。
    /// セルフテスト (SelfTestTranscriptionRetry) がこの規則を縛る
    static func isTransientRetryable(_ error: Error) -> Bool {
        // «中止» は再試行しない — ユーザーが意図して止めた正規の経路
        if error is CancellationError { return false }
        // TranscriptionError は説明を自前で持つ決定的な失敗 (ロケール非対応、
        // モデル未取得など) — 再試行で結果は変わらない
        if error is TranscriptionError { return false }
        // 連鎖の掘り方は diagnosticDetail と同じ (実運用で 2〜3 段、上限は防御)
        var current: NSError = error as NSError
        for _ in 0..<5 {
            if current.domain == NSOSStatusErrorDomain, current.code == -12203 {
                return true
            }
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else {
                return false
            }
            current = underlying
        }
        return false
    }

    /// 要約の失敗を «エラーの種類が分かる短い理由» に整える (summaryNote の括弧内)。
    /// エンジン (kilde-cli-swift#151 の TranscriptionRun.summaryFailureReason) と
    /// 同じ優先順位に揃える — 同じ失敗の事実を CLI と GUI で同じ文言にするため:
    /// - `MeetingSummarizer.Unavailable` は事前案内 (unsupportedReason) と同じ理由を
    ///   そのまま使う («要約は生成できませんでした (…)» の既存 note と文言が揃う)
    /// - `KilError` は ja の既定文言 (description。GUI は code でローカライズできるが、
    ///   note は既存の案内と同じ ja 既定で十分)
    /// - それ以外 (Foundation Models の生エラー) は description
    /// 生エラー文は複数行・長文になりうるため**最初の 1 行に整え、長いものは «…» で
    /// 打ち切る** — 通知とライブラリの 1 行 note を壊さないため。規則の合否は
    /// セルフテスト (KILDE_GUI_SELFTEST_SUMMARY_NOTE=1、SelfTestSummaryNote) が縛る
    static func summaryFailureNote(of error: Error) -> String {
        let reason: String
        switch error {
        case let unavailable as MeetingSummarizer.Unavailable:
            reason = unavailable.reason
        case let kilError as KilError:
            reason = kilError.description
        default:
            reason = String(describing: error)
        }
        // 最初の 1 行だけ載せる (複数行エラーが note を壊さないように)。
        // 区切りは isnewline — split(separator: "\n") だと «\r\n» の \r が行末に
        // 残って通知・ライブラリの note に改行が混入する (cubic レビュー指摘 —
        // PR #585)
        let firstLine = reason
            .split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
            .first.map(String.init) ?? reason
        // 120 字は «1 行 note に収める» ための目安 (エンジンと同じ値)
        return firstLine.count > 120 ? firstLine.prefix(120) + "…" : firstLine
    }

    /// 文字起こし失敗の統合ログ。subsystem は Debug と Release でバンドル ID が
    /// 分かれている (CLAUDE.md §5-21) ため、実行中の構成そのものを使う
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.takezou621.KildeGUI",
        category: "transcription")

    /// 失敗の診断情報 (issue #221)。生の NSError は localizedDescription だけだと
    /// domain / code が落ちるため、**エラーの連鎖 (_underlyingError) に沿って
    /// domain / code / userInfo を掘って 1 行にする**。TranscriptionError は
    /// description で説明を自前で持つため nil を返す。
    ///
    /// `includeUserInfo: false` は統合ログ用 — domain / code だけを返し、
    /// パスなどが含まれうる userInfo をログに載せない (CodeRabbit 指摘 — CWE-532)。
    /// userInfo の値は打ち切る — ここは UI 表示に載るもので、フレームワークが
    /// 添付する長い文字列をそのまま出すと表示が崩れるため。
    /// **計測 (UsageAnalytics) には載せない** — userInfo にロケール ID やパスが
    /// 入るおそれがあり、計測側は «値は列挙に閉じる» 規約 (UsageAnalytics.errorKind)
    private static func diagnosticDetail(_ error: Error, includeUserInfo: Bool) -> String? {
        if error is TranscriptionError { return nil }
        // 案内付きエラー (issue #486) も説明を自前で持つ (TranscriptionError と同じ扱い) —
        // NSError 橋替えの domain / code は診断にならず、失敗表示のノイズになるだけ
        if error is UnsupportedDeviceLocaleError { return nil }
        var parts: [String] = []
        var current: NSError = error as NSError
        // 連鎖は実運用で 2〜3 段。上限は異常な連鎖 (循環は通常あり得ないが) に対する防御
        for _ in 0..<5 {
            var part = "domain=\(current.domain) code=\(current.code)"
            if includeUserInfo {
                let entries = current.userInfo
                    .filter { $0.key != NSUnderlyingErrorKey }  // 連鎖として別に掘るので重複させない
                    .sorted { $0.key < $1.key }
                    .map { key, value in "\(key)=\(trimmed(String(describing: value)))" }
                if !entries.isEmpty {
                    part += " {\(entries.joined(separator: ", "))}"
                }
            }
            parts.append(part)
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else {
                break
            }
            current = underlying
        }
        return parts.joined(separator: " / underlying: ")
    }

    /// 診断 1 値の整形。改行は空白に潰し、長い値は打ち切る (上のコメント参照)
    private static func trimmed(_ text: String) -> String {
        let flattened = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        if flattened.count <= 120 { return flattened }
        return flattened.prefix(120) + "…"
    }
}

/// «端末の言語設定» のロケールが SpeechTranscriber 非対応で、かつ録音からの言語判定も
/// できなかったときの案内付きエラー (issue #486)。TranscriptionError はエンジンの語彙
/// (kilde-cli-swift 側で閉じる) なので GUI 側で定義する。fail 経路の describe は
/// LocalizedError の errorDescription をそのまま出すため、失敗通知とライブラリの
/// «再試行» 行にこの案内文が載る。**このエラー型そのものが «言語を選んで再試行» の
/// 導線のスイッチ** でもある (TranscriptionCoordinator.Failure.offersLanguageChoice —
/// issue #697)。同じジョブの再実行では決定論的に再失敗するため、案内先は «設定» では
/// なく失敗表示のその場 (UnsupportedLocaleRetryView) にしている。計測では
/// UsageAnalytics.errorKind が専用の区分 (unsupported_device_locale) に振り分ける —
/// unsupported_locale を減らした結果 «判定でも救えなかった残り» がいくら残るかを
/// 次の月次 GA4 で読めるようにするため
struct UnsupportedDeviceLocaleError: LocalizedError, CustomStringConvertible {
    let localeIdentifier: String

    var errorDescription: String? {
        // NSError の errorDescription は案内ダイアログにそのまま出るため
        // String(localized:) で包む (生文字列だと en でも ja 文が出る — issue #571)
        String(localized: "端末の言語 (\(localeIdentifier)) は文字起こしに対応しておらず、録音からの言語判定もできませんでした。対応言語を選んで再試行してください")
    }

    var description: String {
        errorDescription ?? "unsupported device locale (\(localeIdentifier))"
    }
}

