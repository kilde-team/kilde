import AppKit
import KildeCore

/// 検証用のセルフテスト (issue #18): 環境変数が指定されたときだけ、UI を操作せずに
/// GUI と同じ経路 (RecordingSetup → RecordRequest → RecordingController → Recorder) で
/// ディスプレイ 0 + システム音声を録画して終了する。
///
///     KILDE_GUI_SELFTEST_RECORD=<秒> KILDE_GUI_SELFTEST_OUTPUT=<保存先ディレクトリ> \
///         KildeGUI.app/Contents/MacOS/KildeGUI
///
/// 完了すると出力パスを stdout に出して終了コード 0、失敗なら stderr に理由を出して 1。
/// ターミナルから実行ファイルを直接起動すると TCC の画面収録権限はターミナル側のものが使われる
/// (`open` で起動したアプリとは別扱い) ため、KildeGUI 自体に権限を付けなくても検証できる。
/// 「GUI から開始した録画が CLI と同じ Recorder を通り、同等のファイルが生成される」を
/// 機械的に確かめるためのもので、通常起動では何もしない
enum SelfTest {
    /// ポップオーバーの操作 (AppDelegate から渡す)。セルフテストでしか使わない
    struct PopoverControl {
        let show: () -> Void
        let close: () -> Void
        let isShown: () -> Bool
    }

    /// セルフテスト起動か (環境変数 KILDE_GUI_SELFTEST_* の有無)。
    /// **static にする理由**: AppDelegate の stored property (`setup` の生成) は
    /// `applicationDidFinishLaunching` より先に走るため、同メソッド内で作る判定では
    /// 間に合わない。stored property の初期化からも同じ判定を使えるようにし、
    /// 定義を 1 か所にしてずれを防ぐ (RecordingSetup の移行の抑止 — cubic レビュー指摘)
    static var isActive: Bool {
        ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("KILDE_GUI_SELFTEST_") }
    }

    /// 要約付き経路 (KILDE_GUI_SELFTEST_SUMMARY=1) か。**録画を伴う実パスの
    /// セルフテスト** — StoreKit を無効化したままでも権利ありとして走らせる
    /// (MAS ビルドで pro.license が .none のままだと要約がゲートで落ちるため —
    /// CodeRabbit 指摘)。AppDelegate が licenseProvider で参照する
    static var isSummaryPath: Bool {
        ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_SUMMARY"] == "1"
    }

    /// PANEL モードで購入導線も開くか (KILDE_GUI_SELFTEST_PANEL_PRO=1 —
    /// 審査用スクリーンショット用)。ContentView がスクロール領域の高さの判定に使う
    static var isPanelPro: Bool {
        ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_PANEL_PRO"] == "1"
    }

    @MainActor
    static func runIfRequested(setup: RecordingSetup, recording: RecordingController,
                               permissions: PermissionsModel, updater: UpdaterCoordinator,
                               transcription: TranscriptionCoordinator, popover: PopoverControl) {
        let env = ProcessInfo.processInfo.environment
        // KILDE_GUI_SELFTEST_APP_AUDIO=1: «アプリの音声» (issue #364) の検証。
        // ピッカーの選択 → RecordRequest の組み立て (排他制御 — system と app は
        // 併用不可、mic は併用可) と、config.json の app: 付き保存 → 復元の往復を、
        // ConfigStore を一時ディレクトリへ差し替えて確かめる。実録画を伴わないため
        // 録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_APP_AUDIO"] == "1" {
            SelfTestAppAudio.run()
            return
        }
        // KILDE_GUI_SELFTEST_CONFIG_SAVE=1: 設定の引き継ぎ (issue #345) の検証。
        // ConfigStore の保存先を一時ディレクトリへ差し替え、«録画開始時のパネルの選択の保存 →
        // 次回起動時 (RecordingSetup.init と同じ経路) の復元» の往復を確かめる。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_CONFIG_SAVE"] == "1" {
            SelfTestConfigSave.run()
            return
        }
        // KILDE_GUI_SELFTEST_TELEMETRY=1: 利用統計・クラッシュレポートのオプトアウト設定
        // (issue #435) の検証。既定オン / オフの保存と再読込 / 起動時のゲート
        // (usageReportingPermitted) を、専用スイートで確かめる。Firebase は初期化しない。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_TELEMETRY"] == "1" {
            SelfTestTelemetry.run()
            return
        }
        // KILDE_GUI_SELFTEST_RECORDING_FAILURE=1: 録画の «失敗 / 中止» の計測
        // (issue #715) の検証。«完了へ至らなかったセッション» の種別への写像
        // (UsageAnalytics.recordingFailureKind)、«準備中の停止は cancelled» の判定
        // (RecordingFailureOutcome.classify — 通知の抑止と同じ根拠)、
        // RecordingFailureReporter の «1 セッション 1 回» を純関数として確かめる。
        // Firebase は初期化しない。実録画を伴わないため録画のスロット
        // (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_RECORDING_FAILURE"] == "1" {
            SelfTestRecordingFailure.run()
            return
        }
        // KILDE_GUI_SELFTEST_RECORDING_RECOVERY=1: 録画の失敗時の回復の案内 (issue #720)
        // の検証。種別ごとの案内文と導線 (RecordingRecoveryGuidance)、中止の表示が
        // 従来どおりであること、実際の RecordingController の失敗経路で案内が載り
        // «失敗 / 中止» の計測が 1 セッション 1 回であることを確かめる。エンジンの
        // 入力検証で止まる構成を使うため、権限ダイアログ・キャプチャを伴わない
        if env["KILDE_GUI_SELFTEST_RECORDING_RECOVERY"] == "1" {
            SelfTestRecordingRecovery.run()
            return
        }
        // KILDE_GUI_SELFTEST_PRO=1: Pro ライセンスゲート (issue #169/#170) の検証。
        // エンジンのゲート (kilde-cli-swift#135) とビルドごとの初期権利を確かめる。
        // StoreKit の実トランザクションは扱わない (実機確認)。実録画を伴わないため
        // 録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_PRO"] == "1" {
            SelfTestPro.run()
            return
        }
        // KILDE_GUI_SELFTEST_FOLLOWUP=1: フォローアップの下書き (issue #464 —
        // 第二弾 Pro) の検証。エンジンのゲート (kilde-cli-swift#137) と、議事録
        // .md からの要約復元・ボタンの可否・コピー全文の組み立てを確かめる。
        // モデル生成の実呼び出しは扱わない (Apple Intelligence が有効な実機で確認)。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_FOLLOWUP"] == "1" {
            SelfTestFollowup.run()
            return
        }
        // KILDE_GUI_SELFTEST_QA=1: 書き起こしの質問応答 (issue #540 — 第四弾 Pro)
        // の検証。エンジンのゲート (kilde-cli-swift#141) と、ボタンの可否・
        // «答えを得る» の有効条件・質問の正規化・コピー全文の組み立てを確かめる。
        // モデル生成の実呼び出しは扱わない (KILDE_GUI_SELFTEST_QA_LIVE で任意実行)。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_QA"] == "1" {
            SelfTestTranscriptQA.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_QA=1: ライブラリ横断の検索・質問応答
        // (issue #547 — 第五弾 Pro) の検証。エンジンのゲート (kilde-cli-swift#145)
        // と、ボタンの可否・«答えを得る» の有効条件・質問と検索語の正規化・
        // 録画列の写像・コピー全文の組み立てを確かめる。モデル生成の実呼び出しは
        // 扱わない (KILDE_GUI_SELFTEST_LIBRARY_QA_LIVE で任意実行)。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_QA"] == "1" {
            SelfTestLibraryQA.run()
            return
        }
        // KILDE_GUI_SELFTEST_TRANSLATE=1: 書き起こしの翻訳 (issue #564 — 第七弾 Pro)
        // の検証。エンジンのゲート (kilde-cli-swift#149) と、ボタンの可否・
        // 翻訳先の言語の既定と «最後に使った言語» の記憶を確かめる。
        // モデル生成の実呼び出しは扱わない (KILDE_GUI_SELFTEST_TRANSLATE_LIVE で
        // 任意実行)。実録画を伴わないため録画のスロット (権限・スピーカー) を
        // 占有しない
        if env["KILDE_GUI_SELFTEST_TRANSLATE"] == "1" {
            SelfTestTranslate.run()
            return
        }
        // KILDE_GUI_SELFTEST_COMPOSER_INSTRUCTIONS=1: カスタム指示 (issue #472 —
        // 第三弾 Pro) の検証。RecordingSetup 入力の写像 («実質空» = nil) と、
        // エンジンの 2 段目ゲート (kilde-cli-swift#139 — 非空の指示に
        // customInstructions の権利が無いと licenseRequired) を確かめる。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_COMPOSER_INSTRUCTIONS"] == "1" {
            SelfTestComposerInstructions.run()
            return
        }
        // KILDE_GUI_SELFTEST_SPOTLIGHT=1: Spotlight 対応 (issue #502) の検証。
        // «CSSearchableItem の生成» «差分計算» «アクティビティからの URL 復元» の
        // 純関数を合成録画で確かめる。**CSSearchableIndex には書き込まない** (実機の
        // Spotlight 索引を汚さない — 実際の検索・クリックは手動確認)。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_SPOTLIGHT"] == "1" {
            SelfTestSpotlight.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_REVEAL=1: «この録画を選んだ状態でライブラリを開く»
        // の照合 (issue #708) の検証。保存先が symlink 経由でも reveal 先が一覧の
        // entry.id の表記に寄せられることを一時ディレクトリの合成録画で確かめる
        // (SelfTestLibraryReveal.swift)。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_REVEAL"] == "1" {
            SelfTestLibraryReveal.run()
            return
        }
        // KILDE_GUI_SELFTEST_REMINDERS=1: リマインダーへの書き出し (issue #509) の検証。
        // «アクションアイテム → リマインダー項目の組み立て» «ボタンの有効条件と
        // ツールチップ» «EventKit 権限の写像» の純関数を確かめる。**実機の
        // Reminders には書き込まない** (EKReminder の生成・保存は手動確認)。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_REMINDERS"] == "1" {
            SelfTestReminders.run()
            return
        }
        // KILDE_GUI_SELFTEST_SLEEP_PREVENT=1: ディスプレイのスリープ防止 (issue #516) の
        // 検証。«映像/音声のみの判定» «取得の参照カウントと解放» «取得失敗時の挙動» を
        // 偽ドライバで確かめる。**実機のマシンはスリープさせない** (実際のスリープ抑制と
        // 解放は pmset -g assertions の手動確認)。実録画を伴わないため録画のスロット
        // (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_SLEEP_PREVENT"] == "1" {
            SelfTestSleepPrevent.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_SEARCH: ライブラリの索引構築 + 全文検索の検証
        // (issue #165)。一時ディレクトリに合成したサイドカー 100 件で実測時間を出す —
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_SEARCH"] == "1" {
            SelfTestLibrarySearch.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_EXPORT=1: ライブラリの文字起こしの持ち出しの検証
        // (issue #329 / #493)。5 形式のサイドカーを合成し、«ライブラリ表示と同じ
        // セグメント列から txt / srt / vtt を生成できる» と «クリップボードへ
        // コピーできる» を確かめる。保存パネルは出さない — UI を伴う経路は手動確認。
        // 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_EXPORT"] == "1" {
            SelfTestLibraryExport.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_IMPORT=1: ライブラリの «既存ファイルの取り込み»
        // (issue #416) の検証。一時ディレクトリで «コピー → 同一ファイルの再取り込み →
        // 一覧反映» を確かめる。ファイル選択パネル・ドロップは出さない — UI を伴う
        // 経路は手動確認。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_IMPORT"] == "1" {
            SelfTestLibraryImport.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_DELETE=1: ライブラリの «ゴミ箱へ移す»
        // (issue #523) の検証。一時ディレクトリで «伴走ファイルの収集 → ゴミ箱移動 →
        // 一覧と Spotlight の差分から消える» を確かめる。**実環境のゴミ箱は汚さない** —
        // Trasher を移動先ディレクトリへの moveItem に差し替えて検証するため、
        // FileManager.trashItem 自体とサンドボックス下の挙動、UI (確認ダイアログ・
        // プレイヤーの停止) は実機確認。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_DELETE"] == "1" {
            SelfTestLibraryDelete.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_DELETE_TRASH=1: « FileManager.trashItem を
        // 実際に呼ぶ» 検証 (issue #523)。ユーザーに見える Movies へダミー録画を
        // 1 件作り、systemTrasher (実 trashItem) でゴミ箱へ移して終わる —
        // サンドボックス (MAS ビルド) 下でのシステムの仲介を確認するための
        // モード。**ダミーファイルはゴミ箱に残る** (アプリからは戻せない) ので、
        // 実行後の復元は人手。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_DELETE_TRASH"] == "1" {
            SelfTestLibraryDelete.runRealTrashCheck()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_RENAME=1: ライブラリの «名前を変更»
        // (issue #532) の検証。一時ディレクトリで «名前の検証 → 事前の衝突検査 →
        // 録画 + サイドカー一式のリネーム → 一覧と Spotlight の差分に現れる» を
        // 確かめる。Renamer を «移動 (名前替え) のみ» の実装に差し替えるため
        // 実環境の保存先を汚さず、FileManager.moveItem 自体とサンドボックス下の
        // 挙動は KILDE_GUI_SELFTEST_LIBRARY_RENAME_REAL=1 で実検証する
        // (ゴミ箱移動の DELETE_TRASH と同じ二段構え)。UI (入力ダイアログ・
        // 選択の維持) は実機確認。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_RENAME"] == "1" {
            SelfTestLibraryRename.run()
            return
        }
        // KILDE_GUI_SELFTEST_LIBRARY_RENAME_REAL=1: «FileManager.moveItem を
        // 実際に呼ぶ» 検証 (issue #532)。ユーザーに見える Movies へダミー録画を
        // 1 件作り、systemRenamer (実 moveItem) でリネームしてから、ゴミ箱へ移して
        // 終わる — サンドボックス (MAS ビルド) 下で «movies.read-write の範囲内の
        // moveItem が通るか» を確認するためのモード。**ダミーファイルはゴミ箱に
        // 残る** (リネーム後の名前で) ので、実行後の復元は人手。実録画を伴わないため
        // 録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_LIBRARY_RENAME_REAL"] == "1" {
            SelfTestLibraryRename.runRealRenameCheck()
            return
        }
        // KILDE_GUI_SELFTEST_SETTINGS=1: «設定» ウィンドウを開いたまま約 20 秒保つ (issue #486)。
        // PANEL と同じ «外部から screencapture -x で撮る» 前提のモード。対応ロケールの
        // 動的列挙 (TranscriptionLocaleCatalog) は Settings 表示時の onAppear で
        // 取り寄せるため、«言語 Picker に実環境の対応言語が並ぶこと» を実 UI で
        // 確かめるのに使う。実録画を伴わないため録画のスロットを占有しない
        if env["KILDE_GUI_SELFTEST_SETTINGS"] == "1" {
            // LSUIElement のアプリをターミナルから起動すると非アクティブのまま。
            // openSettings が .regular へ切り替えるが、その前に activate しておく
            NSApp.activate(ignoringOtherApps: true)
            AppDelegate.shared?.openSettings()
            print("selftest: settings opened holding 20s")
            fflush(stdout)
            // Picker と同じデータ経路 (refresh → supportedLocales / installedLocales)
            // を実環境で確かめて stdout に出す — «対応言語が並ぶこと» の受け入れ条件を
            // 機械検証するため (ターミナルからの screencapture は画面収録権限が要るため
            // 画像での自動検証はしない。ウィンドウは 20 秒開くので目視でも確認できる)
            let catalog = TranscriptionLocaleCatalog()
            catalog.refresh()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                print("selftest: locale catalog loaded=\(catalog.loaded)"
                    + " device=\(catalog.deviceLocaleIdentifier)"
                    + " deviceSupported=\(catalog.deviceLocaleSupported)"
                    + " entries=\(catalog.entries.count)")
                for entry in catalog.entries {
                    print("selftest:   locale id=\(entry.id) installed=\(entry.installed) label=\(entry.label)")
                }
                print("selftest: device warning=\(catalog.selectionWarning(for: nil) ?? "(none)")")
                fflush(stdout)
            }
            Task { @MainActor in
                // 撮影・目視の猶予。メインランループは通常起動どおり回り続けるため
                // RunLoop を手で回す必要はない (PANEL の張り直しループが要らないのは
                // ウィンドウが transient でないため)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                exit(0)
            }
            return
        }
        // KILDE_GUI_SELFTEST_LOCALE_GUIDANCE=1: «端末の言語設定» の非対応フォールバック
        // の判定を確かめる (issue #486)。needsLocaleGuidance の真理値表、
        // FAKE_UNSUPPORTED_LOCALE を見る isLocaleSupported の分岐、案内文のマーカー
        // (EXPECT_FAILURE_TEXT と同じ断片) を検証する。合成音声では «判定不能» が
        // 実経路で再現できない («無音トラックの誤検出» — needsLocaleGuidance のコメント)
        // ための純関数検証。実録画・実文字起こしを伴わず録画のスロットを占有しない。
        // KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE の指定が前提
        if env["KILDE_GUI_SELFTEST_LOCALE_GUIDANCE"] == "1" {
            runLocaleGuidance()
            return
        }
        // KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY=1: 非対応端末言語の失敗から
        // «対応言語を選んで再試行» する規則を確かめる (issue #697)。Failure の種別の
        // 伝搬 / 再試行ジョブの言語差し替え (retryJob) / 言語選択を出す判定の真理値表を
        // 合成入力で縛る。実録画・実文字起こしを伴わない
        // (SelfTestUnsupportedLocaleRetry.swift)
        if env["KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY"] == "1" {
            reportUnsupportedLocaleRetryRules()
        }
        // KILDE_GUI_SELFTEST_TRANSCRIBE: 文字起こし経路の検証。値で 2 つの経路を分ける。
        // 値 1 は録画なし版 (issue #146) — 入力音声を KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT で
        // 渡し、実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない。
        // 2 以上の秒数は実録画版 (issue #150) — «録画 → 停止 → 自動文字起こし → 出力検証» の
        // 完全経路。実録画を伴うので並行する録画テストと同時に回さない。
        // 録画なし版の補助変数 (issue #486): KILDE_GUI_SELFTEST_TRANSCRIBE_LOCALE で
        // Job の localeID を上書き («nil»/«auto»/任意の値)、
        // KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE で TranscriptionCoordinator の
        // 端末ロケール対応判定を «非対応» と見せる、
        // KILDE_GUI_SELFTEST_TRANSCRIBE_EXPECT_FAILURE_TEXT で «正しく失敗する» を検証する
        if let transcribeText = env["KILDE_GUI_SELFTEST_TRANSCRIBE"] {
            if transcribeText == "1" {
                runTranscription(setup: setup, transcription: transcription)
            } else {
                // 秒数 1 は録画なし版と衝突するため実録画版では使えない (音声としても短すぎる)。
                // 無限大・過大値は Double("inf") が素通りして Task.sleep の UInt64 変換や
                // Int(秒数) で trap するので、«指定ミスは fail の契約どおり exit 1» に落とす
                guard let seconds = Double(transcribeText),
                      seconds.isFinite, seconds >= 2, seconds <= 3600 else {
                    fail("KILDE_GUI_SELFTEST_TRANSCRIBE は 1 (録画なし版) か 2〜3600 の秒数 (実録画版) で指定してください: \(transcribeText)")
                }
                runTranscribeWithRecording(
                    seconds: seconds, setup: setup, recording: recording,
                    transcription: transcription, popover: popover)
            }
            return
        }
        // KILDE_GUI_SELFTEST_SUMMARY=1: 要約付き経路 (issue #163)。TRANSCRIBE=1 と
        // 組み合わせて使う (KILDE_GUI_SELFTEST_SUMMARY=1 KILDE_GUI_SELFTEST_TRANSCRIBE=1 …)。
        // Job に summaryTemplate (.standard) を運び、サイドカー (.md に強制) に
        // «## 要約» が載ることを awaitTranscriptionResult の検査で確かめる。
        // Apple Intelligence 無効の環境ではエンジンが要約をスキップして案内を
        // Completion.summaryNote に載せるため、«要約あり» の検査は失敗になる —
        // 案内文の検査に読み替える
        if env["KILDE_GUI_SELFTEST_SUMMARY"] == "1" {
            runTranscription(setup: setup, transcription: transcription)
            return
        }
        // KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL=1: «中止» の経路を確かめる (issue #146)。
        // 実録画を伴わない。enqueue 直後に cancelAll して、
        //   - running が nil に戻る (キャンセルが処理された)
        //   - lastCompletion / lastFailure が立たない (キャンセルは失敗に数えない)
        //   - サイドカーが存在しない (write に届かない = 出力ファイルが残らない)
        // の 3 点を見る。短い音声だと cancelAll 前に文字起こしが終わる競合があるため、
        // KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT には長め (目安 30 秒) の入力を渡すこと
        if env["KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL"] == "1" {
            runTranscriptionCancel(setup: setup, transcription: transcription)
            return
        }
        // KILDE_GUI_SELFTEST_TRANSCRIBE_RETRY=1: 文字起こしの断続的な失敗 «自動再試行»
        // の判定規則を確かめる (issue #221)。実録画・実文字起こしを伴わない
        // (SelfTestTranscriptionRetry.swift)。-12203 の発生自体は断続的で再現不能なため、
        // «どのエラーを再試行の対象にするか» の規則を合成エラーで縛る
        if env["KILDE_GUI_SELFTEST_TRANSCRIBE_RETRY"] == "1" {
            reportTranscriptionRetryRules()
        }
        // KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1: 録画完了直後のパネルに出す文字起こし
        // アクションの判定規則を確かめる (issue #671)。実録画・実文字起こしを伴わない
        // (SelfTestResultTranscribe.swift)。«どの状態でボタン / 何も出さない / 非対応案内
        // のどれを出すか» の優先順位を合成入力で縛る — 環境の対応可否は引数で渡すため、
        // macOS 26 未満でも同じ結果になる
        if env["KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE"] == "1" {
            reportRecordingResultTranscriptionRules()
        }
        // KILDE_GUI_SELFTEST_PRO_PREVIEW=1: 文字起こし完了画面の Pro 価値プレビュー行を
        // 出す条件 (ProValuePreview.shouldShow — issue #174) を確かめる。4 入力の真理値を
        // 全列挙して突き合わせる (SelfTestProPreview.swift)。実録画・実文字起こしを
        // 伴わないため録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_PRO_PREVIEW"] == "1" {
            reportProValuePreviewRules()
        }
        // KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF=1: 文字起こし完了行の «コピー・書き出し»
        // 導線 (TranscriptHandoff — issue #706) を確かめる。録画が今の保存先の直下に
        // あるときだけ «その録画を選んだ状態でライブラリを開ける» (revealTarget) ことと、
        // 完了行の説明文言がライブラリの書き出し形式と揃っていることを合成入力で縛る
        // (SelfTestTranscriptHandoff.swift)。実録画・実文字起こしを伴わないため
        // 録画のスロット (権限・スピーカー) を占有しない
        if env["KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF"] == "1" {
            reportTranscriptHandoffRules()
        }
        // KILDE_GUI_SELFTEST_SUMMARY_NOTE=1: 要約の失敗を伝える note 経路 (issue #577)。
        // **実録画・実文字起こし・Apple Intelligence を伴わない** (TRANSCRIBE_RETRY と
        // 同じ規則検査。SelfTestSummaryNote.swift)。«要約が失敗しても文字起こしは
        // 残る» (kilde#575) のうち、ユーザーに届く note の文言規則を合成エラーで縛る。
        // 生成そのものの失敗はモデルに依存して決定的に引き起こせないため、ここでは
        // «どんなエラーがどんな 1 行になるか» のみを確認する
        if env["KILDE_GUI_SELFTEST_SUMMARY_NOTE"] == "1" {
            reportSummaryNoteRules()
        }
        // KILDE_GUI_SELFTEST_TRANSCRIPT_STASH=1: 要約経路の退避書き出し (kilde#629 —
        // エンジン kilde-cli-swift#153 の TranscriptStash の GUI 適用)。
        // **実録画・実文字起こしを伴わない** (SelfTestTranscriptStash.swift)。
        // 要約ステップをスタブに差し替えて «要約の道中で退避が在る» «中止時は退避も
        // 確定も残らない» «孤児退避の回復» «既存確定の上書き禁止» «退避失敗の
        // fail loud» を決定的に確かめる
        if env["KILDE_GUI_SELFTEST_TRANSCRIPT_STASH"] == "1" {
            runTranscriptStash()
            // runTranscriptStash は検査を Task で非同期に回すため即座に戻る。
            // このモードを排他的にする — 後続のセルフテスト (UPDATE の
            // exit(0) など) を走らせると検査の完了を待たずにプロセスが
            // 終わり、スタッシュの検査結果が失われる
            return
        }
        // KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE=1: サイドカーと要約の出力言語の配線
        // (kilde#681 / #688 — エンジン kilde-cli-swift#159 / #161 の OutputLanguage の GUI 適用)。
        // **実録画・実文字起こしを伴わない** (SelfTestOutputLanguage.swift)。
        // «Job.localeID → OutputLanguage»・自動判定ロケール列からの解決の純関数と、
        // 要約ステップをスタブに差し替えた summarizeAndWrite の対応 5 ロケール出力
        // (退避・要約ステップ引数・確定 .md のヘッダー言語) を決定的に確かめる
        if env["KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE"] == "1" {
            runOutputLanguage()
            return
        }
        // KILDE_GUI_SELFTEST_UPDATE=1: Sparkle 自動更新の配線と設定を確かめる (issue #122)。
        // 終了は reportUpdateSetup の中 (canCheckForUpdates の待ちがあるため)。
        // App Store ビルドには Sparkle が無い (issue #126) のでこの検証は対象外
#if !APPSTORE
        if env["KILDE_GUI_SELFTEST_UPDATE"] == "1" {
            reportUpdateSetup(updater: updater)
            return
        }
#else
        // MAS ビルドには Sparkle が無いので検証できない。**黙って素通ししない** —
        // 素通しすると「終了しないセルフテスト」になり、直接起動したプロセスが
        // 常駐する (検証スクリプトがハングする。cubic レビュー指摘)
        if env["KILDE_GUI_SELFTEST_UPDATE"] == "1" {
            fail("KILDE_GUI_SELFTEST_UPDATE は MAS ビルドでは使えません (Sparkle 非搭載)")
        }
#endif
        // KILDE_GUI_SELFTEST_PERMISSIONS=1: 構成ごとに「何の権限を要求するか」を出して終わる (issue #19)。
        // 実際に TCC の許可を取り消さないと確かめられない部分 (案内の見た目) は人の目に頼るしかないが、
        // 「音声のみの録音に画面収録権限を求めない」のような判定はこれで機械的に確認できる
        // KILDE_GUI_SELFTEST_MEETING=1: 会議の自動録画の検知規則と実機の観測を出して終わる。
        // 実録画を伴わない (SelfTestMeeting.swift)
        if env["KILDE_GUI_SELFTEST_MEETING"] == "1" {
            reportMeetingDetection()
        }
        // KILDE_GUI_SELFTEST_WINDOW_SERVICE=1: 収録対象ウィンドウの分類規則
        // (WindowService — issue #429) と実機の観測を出して終わる。
        // 実録画を伴わない (SelfTestWindowService.swift)
        if env["KILDE_GUI_SELFTEST_WINDOW_SERVICE"] == "1" {
            reportWindowServiceClassification()
        }
        if env["KILDE_GUI_SELFTEST_PERMISSIONS"] == "1" {
            reportPermissions(setup: setup, permissions: permissions)
            exit(0)
        }
        // KILDE_GUI_SELFTEST_REVIEW=1: 評価依頼 (issue #156) の判定規則と状態保持を
        // 実録画もシステムの評価ダイアログも伴わずに確かめて終わる
        // (ReviewPromptCoordinator.swift)
        if env["KILDE_GUI_SELFTEST_REVIEW"] == "1" {
            reportReviewRequest()
        }
        // KILDE_GUI_SELFTEST_NOTIFY=1: issue #20 の «通知・Finder 表示・最近の録画・ホットキー» を
        // UI 操作なしで確かめる。通知の配信自体は Notification Center の状態に依存して自動化
        // できないが、**kilde 側の責任範囲 (Finder に渡す URL が正しいか、一覧の走査が
        // 正しいか、ホットキーを登録できるか) は機械的に確かめられる**
        // 終了は reportNotifyTargets の中 (走査結果を待つ Task の末尾) で行う。
        // ここで exit(0) すると、走査の完了を待たずにプロセスが落ちる
        if env["KILDE_GUI_SELFTEST_NOTIFY"] == "1" {
            reportNotifyTargets(setup: setup)
            return
        }
        // KILDE_GUI_SELFTEST_PANEL=1: パネル (ポップオーバー) を開いたまま約 20 秒保つ (issue #151)。
        // 実録画を伴わない。ローカライズの «各言語で表示崩れがない» を UI 操作なしで確認するための
        // モードで、外部から screencapture -x で撮る前提。パネルは transient なので撮影中に
        // フォーカスを失うと閉じる — 張り直しループで開いた状態を維持してから自動で終了する
        if env["KILDE_GUI_SELFTEST_PANEL"] == "1" {
            // LSUIElement のアプリをターミナルから起動すると非アクティブのままで、
            // その状態では NSPopover が表示されない。明示的にアクティブ化する
            NSApp.activate(ignoringOtherApps: true)
            popover.show()
            if !popover.isShown() {
                // アクティブ化やステータス項目の生成が間に合わないことがあるので 1 回だけ待って再試行する
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                popover.show()
            }
            guard popover.isShown() else { fail("ポップオーバーを開けませんでした (isShown=false)") }
            // 文字起こしトグルをオンにする (プロセス内だけ — config は書き換えない)。
            // **show の後**に行う — showPopover 内の reloadTranscriptionSettings が
            // config から値を読み直すため、先に設定すると上書きされて消える。
            // トグルがオフだと文字起こしセクションの詳細行 (言語・形式・要約) が
            // 畳まり、スクリーンショットに撮れない (RECORD モードの «ユーザーの
            // config を書き換えず、このプロセス内だけ有効化» と同じ規約)
            setup.transcribeEnabled = true
            // KILDE_GUI_SELFTEST_PANEL_PRO=1: ロック行の購入導線も開く。MAS ビルドで
            // Pro の審査用スクリーンショットを撮るためのオプション (issue #169/#170)。
            // 未購入 (ロック) でなければ何もしない (ContentView が guard する)
            if env["KILDE_GUI_SELFTEST_PANEL_PRO"] == "1" {
                NotificationCenter.default.post(name: .kildeProPurchaseReveal, object: nil)
            }
            print("selftest: panel shown=true holding 20s")
            fflush(stdout)
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline {
                if !popover.isShown() {
                    // 別アプリがフォーカスを取ると transient の popover が閉じる。
                    // 非アクティブのままでは再表示されないので、都度アクティブ化してから張り直す
                    NSApp.activate(ignoringOtherApps: true)
                    popover.show()
                    guard popover.isShown() else {
                        fail("ポップオーバーを再度開けませんでした (isShown=false)")
                    }
                    // showPopover 内の reloadTranscriptionSettings が config の値を
                    // 読み直すため、強制した transcribeEnabled を張り直しのたびに
                    // 再適用する (cubic レビュー指摘 — 放置すると撮影の途中で
                    // 文字起こしセクションが畳まれる)
                    setup.transcribeEnabled = true
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            }
            exit(0)
        }
        guard let text = env["KILDE_GUI_SELFTEST_RECORD"] else { return }
        guard let seconds = Double(text), seconds > 0 else {
            fail("KILDE_GUI_SELFTEST_RECORD は正の秒数で指定してください: \(text)")
        }
        // KILDE_GUI_SELFTEST_RECORD_TRANSCRIBE=1: 実録画の完了 → «AppDelegate が
        // 文字起こしを自動で積む» 配線を含めて確かめる (issue #146)。TRANSCRIBE 単体では
        // 確かめられなかった «録画完了 → 自動 enqueue» の経路を実録画 1 回で通す。
        // 実録画を伴うので録画のスロット (権限・スピーカー) を占有する — 実行時の注意は
        // RECORD と同じ (docs/DEVELOPMENT.md §3)
        let expectsTranscription = env["KILDE_GUI_SELFTEST_RECORD_TRANSCRIBE"] == "1"
        if expectsTranscription {
            guard setup.transcriptionAvailable else {
                fail("この環境で Transcriber.isSupported=false です (文字起こし非対応)")
            }
            // ユーザーの config を書き換えず、このプロセス内だけ有効化する
            // (TRANSCRIBE セルフテストと同じ考え)
            setup.transcribeEnabled = true
            print("selftest: transcribeEnabled forced=true for record (config は変更しません)")
        }
        let testsPause = env["KILDE_GUI_SELFTEST_PAUSE"] == "1"
        if testsPause && (!seconds.isFinite || seconds > 3600) {
            fail("一時停止テストの KILDE_GUI_SELFTEST_RECORD は 3600 以下の秒数にしてください: \(text)")
        }
        let closesPopover = env["KILDE_GUI_SELFTEST_POPOVER"] == "close"
        if testsPause && closesPopover {
            fail("KILDE_GUI_SELFTEST_PAUSE と KILDE_GUI_SELFTEST_POPOVER=close は別々に実行してください")
        }
        applyRecordingRequest(setup, env: env)

        let options: RecordOptions
        do {
            options = try setup.makeOptions()
        } catch {
            fail("録画オプションを作れません: \(error)")
        }
        // KILDE_GUI_SELFTEST_POPOVER=close: 録画中にポップオーバーを閉じても録画が続くこと
        // (issue #18 の受け入れ条件) を確かめる。閉じた時点と終了時の出力サイズを出すので、
        // 閉じた後もファイルが伸びていれば録画が継続している
        if closesPopover {
            // LSUIElement のアプリをターミナルから起動すると非アクティブのままで、
            // その状態では NSPopover が表示されない (isShown が false のまま)。明示的にアクティブ化する
            NSApp.activate(ignoringOtherApps: true)
            popover.show()
            if !popover.isShown() {
                // アクティブ化やステータス項目の生成が間に合わないことがあるので 1 回だけ待って再試行する
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                popover.show()
            }
            guard popover.isShown() else {
                // この時点ではまだ recording.start していないため、makeOptions が確保した
                // 予約の清掃を Recorder に任せられない — 自分で片付けてから失敗する
                if let r = options.outputReservation, !r.removeIfStillReserved() {
                    FileHandle.standardError.write(
                        "WARNING: 予約した出力ファイルを削除できませんでした: \(r.url.path)\n"
                            .data(using: .utf8)!)
                }
                fail("ポップオーバーを開けませんでした (isShown=false)")
            }
            print("selftest: popover shown=true")
            fflush(stdout)
        }

        let closed = ClosedState()

        recording.whenSessionEnds {
            switch recording.phase {
            case .finished(let url):
                let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
                    .flatMap { $0 } ?? 0
                // close に失敗した場合は既に fail() が原因を出し、停止 → ファイナライズを待っている。
                // ここで先に進むと exit(0) が fail() の exit(1) を追い越し、**失敗を成功と誤判定する**。
                // ハンドラからは戻るだけにして、fail() 側の exit(1) に処理を譲る
                if closesPopover, closed.closeFailed {
                    return
                }
                if closesPopover {
                    // 「閉じた後も録画が進んだ」ことを成功条件にする。outputBytes は
                    // フレームの来ない環境では増えないので、経過時間 (progress 由来) で見る
                    guard let closedAt = closed.elapsed else {
                        fail("ポップオーバーを閉じる前に録画が終わりました")
                    }
                    guard recording.elapsed > closedAt else {
                        fail("ポップオーバーを閉じた後に録画が進んでいません (elapsed \(closedAt)s のまま)")
                    }
                    print("selftest: recording continued after close "
                        + "(elapsed \(String(format: "%.1f", closedAt))s → \(String(format: "%.1f", recording.elapsed))s)")
                }
                print("selftest: finished \(url.path) bytes=\(bytes) popoverShown=\(popover.isShown())")
                fflush(stdout)
                if expectsTranscription {
                    // 録画完了 → AppDelegate の sink が文字起こしを積む → 完了を待つ。
                    // «パネルを閉じても文字起こしが完了する» (受け入れ条件①) は、
                    // coordinator が AppDelegate 所有で popover の寿命に縛られない
                    // 構造の保証 + この経路の実機確認の両方で担保する。
                    // whenSessionEnds のハンドラは同期なので、待ちの Task を積んで戻る
                    print("selftest: waiting for transcription of \(url.lastPathComponent)")
                    fflush(stdout)
                    awaitTranscriptionResult(
                        recordingURL: url, setup: setup, transcription: transcription)
                    return
                }
                exit(0)
            case .failed(let message):
                fail("録画に失敗: \(message)")
            default:
                fail("想定外の状態で終了: \(recording.phase)")
            }
        }
        // 失敗時に停止 → ファイナライズできるよう、開始前に覚えておく
        active = recording
        recording.start(options)
        if testsPause {
            Task { @MainActor in
                let deadline = Date().addingTimeInterval(20)
                while recording.phase != .recording, Date() < deadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard recording.phase == .recording else {
                    fail("録画が始まりません (phase=\(recording.phase))")
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                recording.togglePause()
                let pauseDeadline = Date().addingTimeInterval(3)
                while recording.phase != .paused, Date() < pauseDeadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard recording.isPaused, recording.isActive else {
                    fail("一時停止へ遷移しません (phase=\(recording.phase))")
                }
                // progress は 0.5 秒周期なので、停止直後の最後の更新を待ってから比較する
                try? await Task.sleep(nanoseconds: 700_000_000)
                let pausedElapsed = recording.elapsed
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard abs(recording.elapsed - pausedElapsed) < 0.1 else {
                    fail("一時停止中に経過時間が進みました (\(pausedElapsed) → \(recording.elapsed))")
                }
                recording.togglePause()
                let resumeDeadline = Date().addingTimeInterval(3)
                while recording.phase != .recording, Date() < resumeDeadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard recording.phase == .recording, !recording.isPaused else {
                    fail("再開へ遷移しません (phase=\(recording.phase))")
                }
                let progressDeadline = Date().addingTimeInterval(max(seconds + 20, 22))
                while recording.elapsed < max(seconds, pausedElapsed + 0.5),
                      Date() < progressDeadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard recording.elapsed >= max(seconds, pausedElapsed + 0.5) else {
                    fail("再開後に経過時間が進みません (\(pausedElapsed) → \(recording.elapsed))")
                }
                print("selftest: pause/resume elapsed=\(String(format: "%.1f", pausedElapsed))s → \(String(format: "%.1f", recording.elapsed))s")
                fflush(stdout)
                recording.stop()
            }
            return
        }
        guard closesPopover else {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                recording.stop()
            }
            return
        }
        Task { @MainActor in
            // start() は .recording への遷移を待たずに返るので、実際に録画が始まってから閉じる
            let deadline = Date().addingTimeInterval(20)
            while recording.phase != .recording, Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard recording.phase == .recording else {
                fail("録画が始まりません (phase=\(recording.phase))")
            }
            // KILDE_GUI_SELFTEST_FORCE_CLOSE_FAIL=1 のときは閉じない — 「閉じられなかったときに
            // ちゃんと失敗する (exit 1)」ことを確かめるための経路 (この確認が無かったために、
            // 閉じ失敗が exit 0 になる回帰を見逃した)
            if env["KILDE_GUI_SELFTEST_FORCE_CLOSE_FAIL"] != "1" {
                popover.close()
            }
            // 閉じるのはアニメーション付きで、isShown はその間 true のままになる。
            // 固定待ちだと環境次第で取りこぼすのでポーリングで待つ
            let closeDeadline = Date().addingTimeInterval(3)
            while popover.isShown(), Date() < closeDeadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !popover.isShown() else {
                closed.closeFailed = true
                fail("ポップオーバーを閉じられませんでした (3 秒待っても isShown=true)")
            }
            closed.elapsed = recording.elapsed
            print("selftest: popover closed shown=false"
                + " elapsed=\(String(format: "%.1f", recording.elapsed))s bytes=\(recording.outputBytes)")
            fflush(stdout)
            // 閉じた後に進捗 (0.5 秒周期) が何度か来る時間を置いてから停止する
            try? await Task.sleep(nanoseconds: UInt64(max(2.0, seconds / 2) * 1_000_000_000))
            recording.stop()
        }
    }

    /// Sparkle 自動更新の検証 (KILDE_GUI_SELFTEST_UPDATE=1、issue #122)。
    ///
    /// 自動で確かめられるのはここまで、という線引きを明示しておく:
    /// - **確かめられる**: Info.plist の SUFeedURL / SUPublicEDKey / CFBundleVersion、
    ///   UpdaterCoordinator が AppDelegate に繋がって更新チェック可能になること、
    ///   録画中のインストール判定 (installAction) の全ケース
    /// - **確かめられない**: 更新のダウンロード・EdDSA 検証・インストール・再起動。
    ///   これらは Developer ID 署名同士のビルドでしか成立せず、実機 E2E は
    ///   v0.3.0 → v0.3.1 のリリースで手動確認する — ここで «通った» にしない
#if !APPSTORE
    @MainActor
    private static func reportUpdateSetup(updater: UpdaterCoordinator) {
        let info = Bundle.main.infoDictionary ?? [:]
        let feedURL = info["SUFeedURL"] as? String ?? ""
        print("selftest: SUFeedURL=\(feedURL)")
        // **完全一致で検証する** — hasPrefix/hasSuffix の緩い形式チェックだと、ホストや
        // パスの打ち間違い (appcast を別リポジトリに置く等) が通ってしまう。latest の
        // 固定 URL は Release を作るたびに appcast の場所が変わらないという SUFeedURL の
        // 契約の一部なので、ここで崩れていないことを機械的に保証する
        guard feedURL == "https://github.com/kilde-team/kilde/releases/latest/download/appcast.xml" else {
            fail("SUFeedURL が GitHub Releases の appcast.xml 固定 URL と一致しません: \(feedURL)")
        }
        let publicEDKey = info["SUPublicEDKey"] as? String ?? ""
        print("selftest: SUPublicEDKey=\(publicEDKey.isEmpty ? "(空)" : publicEDKey)")
        guard !publicEDKey.isEmpty else {
            fail("SUPublicEDKey が空です (EdDSA 公開鍵が Info.plist にありません)")
        }
        let build = info["CFBundleVersion"] as? String ?? ""
        print("selftest: CFBundleVersion=\(build)")
        guard !build.isEmpty else {
            fail("CFBundleVersion が空です (sparkle:version の比較に使うため必須)")
        }

        // AppDelegate の配線も確認する — ポップオーバーのボタンが押す先と
        // 同じインスタンスかどうか (delegate 経由で別物になる退行を見張る)
        let delegate = AppDelegate.shared
        print("selftest: delegate=\(delegate == nil ? "nil" : "ok")"
            + " updaterOwned=\(delegate.map { $0.updater === updater } ?? false)")
        guard let delegate, delegate.updater === updater else {
            fail("AppDelegate が別の UpdaterCoordinator を持っています (配線を確認してください)")
        }

        // canCheckForUpdates は Sparkle の初期化が終わると true になる。KVO 由来の
        // 同期更新なので RunLoop を回して待てる (Swift Concurrency の待ちではない)
        let deadline = Date().addingTimeInterval(5)
        while !updater.canCheckForUpdates, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        print("selftest: canCheckForUpdates=\(updater.canCheckForUpdates)")
        guard updater.canCheckForUpdates else {
            fail("updater が更新チェック可能になりませんでした (Sparkle の初期化に失敗?)")
        }

        // installAction の全ケース (録画中 / 通知待ち / 待機中 / 両方)。実際に録画を
        // 始めずに判定だけを確かめる — 停止 → ファイナライズ → 再起動のつなぎ目は
        // UpdateInstallGate が applicationShouldTerminate と同じパターンで書いている
        let cases: [(String, Bool, Bool, UpdaterCoordinator.InstallAction)] = [
            ("録画中", true, false, .afterStop),
            ("通知待ち", false, true, .afterNotification),
            ("待機中", false, false, .immediate),
            ("録画中+通知待ち", true, true, .afterStop),
        ]
        for (name, active, awaiting, expected) in cases {
            let actual = UpdaterCoordinator.installAction(isActive: active, awaitingNotification: awaiting)
            guard actual == expected else {
                fail("installAction(\(name)) が \(actual)、期待は \(expected)")
            }
            print("selftest: installAction[\(name)]=\(actual)")
        }
        fflush(stdout)
        exit(0)
    }
#endif

    /// 権限の判定結果を構成ごとに出す (KILDE_GUI_SELFTEST_PERMISSIONS=1)。
    /// 判定は PermissionsModel が CLI の `kilde doctor` と同じ Permissions を使って行う
    @MainActor
    private static func reportPermissions(setup: RecordingSetup, permissions: PermissionsModel) {
        permissions.refresh()
        print("selftest: screen=\(permissions.screenGranted) mic=\(permissions.micStatus)")
        let cases: [(String, (inout RecordRequest) -> Void)] = [
            ("画面 + システム音声", {
                $0.target = .display(index: 0); $0.captureSystemAudio = true
                $0.captureMic = false; $0.inputDevices = []
            }),
            ("画面 + マイク", {
                $0.target = .display(index: 0); $0.captureSystemAudio = false
                $0.captureMic = true; $0.inputDevices = []
            }),
            ("音声のみ + システム音声", {
                $0.target = .audioOnly; $0.captureSystemAudio = true
                $0.captureMic = false; $0.inputDevices = []
            }),
            ("音声のみ + マイクのみ", {
                $0.target = .audioOnly; $0.captureSystemAudio = false
                $0.captureMic = true; $0.inputDevices = []
            }),
            ("音声のみ + 入力デバイス指定", {
                $0.target = .audioOnly; $0.captureSystemAudio = false
                $0.captureMic = false; $0.inputDevices = ["BlackHole 2ch"]
            }),
        ]
        for (name, mutate) in cases {
            var request = setup.request
            mutate(&request)
            let missing = permissions.missing(for: request)
            let missingText = missing.isEmpty
                ? "なし"
                : missing.map { String(describing: $0) }.joined(separator: ",")
            print("selftest: [\(name)] needsScreen=\(PermissionsModel.needsScreen(request))"
                + " needsMic=\(PermissionsModel.needsMic(request)) missing=\(missingText)")
        }
        fflush(stdout)
    }

    /// issue #20 の検証 (KILDE_GUI_SELFTEST_NOTIFY=1)。
    ///
    /// 自動で確かめられるのはここまで、という線引きを明示しておく:
    /// - **確かめられる**: 最近の録画の走査結果、Finder に渡す URL、存在しないファイルの
    ///   フォールバック先、ホットキーを Carbon に登録できるか
    /// - **確かめられない**: 通知バナーが実際に出るか (Notification Center の状態と TCC 次第)、
    ///   バナーのクリックで Finder が前面に出るか、他アプリ前面でのキー押下が届くか。
    ///   これらは人の目と手が要る — PR に手順として書き、ここで «通った» ことにしない
    @MainActor
    private static func reportNotifyTargets(setup: RecordingSetup) {
        if let dir = ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_OUTPUT"] {
            // シンボリックリンクを解決しておく — /var は /private/var へのリンクなので、
            // 解決しないと «列挙で得た URL (解決済み)» と «環境変数から作った URL» が
            // 同じディレクトリを指しているのに別の文字列になり、検証側で比較できない
            setup.request.outputDirectory = URL(fileURLWithPath: dir, isDirectory: true)
                .resolvingSymlinksInPath()
            Self.plantRecentRecordingFixtures(in: setup.request.outputDirectory)
        }
        print("selftest: outputDirectory=\(setup.request.outputDirectory.path)")

        // ホットキーは **AppDelegate が起動時に登録した結果**を報告する。
        //
        // ここで自前の `HotkeyMonitor` を作ってはいけない — `AppDelegate` が
        // `applicationDidFinishLaunching` で同じキーを登録済みで、Carbon の
        // 排他登録 (`kEventHotKeyExclusive`) は**同一プロセス内でも二重登録を拒む**ため、
        // 必ず失敗する。実際それで T21 が落ちた。
        //
        // 解決の経路 (設定ファイル → `HotkeySettings.resolve`) も `AppDelegate` が
        // 通っているので、登録できていること自体がその経路の検証になる
        // **throw と nil を潰さない。** `try?` でまとめると「設定に hotkey が無い」と
        // 「設定はあるが解釈できない」が同じ nil になり、後者を «未設定» として
        // 成功扱いにしてしまう (検証していないのに成功と報告しない、という方針に反する)
        let resolved: String?
        do {
            resolved = try HotkeySettings.resolve(explicit: nil, config: setup.config)
        } catch {
            print("selftest: hotkeyResolved=invalid error=\(error)")
            fflush(stdout)
            fail("設定の hotkey を解釈できません: \(error)")
        }
        print("selftest: hotkeyResolved=\(resolved ?? "none")")
        print("selftest: configPath=\(ConfigStore.fileURL.path)")
        print("selftest: configHotkey=\(setup.config.hotkey ?? "(なし)")")
        // registeredHotkey が nil のとき、原因は «登録失敗» とは限らない。
        // AppDelegate に届いていない / setup が別インスタンス / 呼ばれる順序、の
        // どれかを切り分けられるようにしておく
        let delegate = AppDelegate.shared
        print("selftest: delegate=\(delegate == nil ? "nil" : "ok")"
            + " sameSetup=\(delegate.map { $0.debugUsesSameSetup(setup) } ?? false)")
        let registered = delegate?.registeredHotkey
        if let registered {
            // **解決値と一致するかまで見る。** 非 nil というだけでは «古い登録が
            // 残っている» 場合も成功になり、設定を反映できていない退行を見逃す
            if registered != resolved {
                print("selftest: hotkeyRegistered=true source=\(registered)"
                    + " (解決値 \(resolved ?? "none") と一致しません)")
                fflush(stdout)
                fail("登録されたホットキー (\(registered)) が設定の解決結果"
                    + " (\(resolved ?? "none")) と一致しません")
            }
            print("selftest: hotkeyRegistered=true source=\(registered)")
        } else {
            // 失敗の理由は AppDelegate が notice に入れている。出さないと
            // «登録できなかった» としか分からず、原因の切り分けができない。
            //
            // **print して続行してはいけない** — 走査のタイムアウトを fail() にしたのと
            // 同じ理由で、検証していない (できていない) のに exit(0) で «成功» と
            // 報告することになる
            print("selftest: hotkeyRegistered=false resolved=\(resolved ?? "none")"
                + " notice=\(setup.notice ?? "(なし)")")
            fflush(stdout)
            // **«設定が無いから登録されていない» と «登録に失敗した» を分ける。**
            // 前者で「登録できませんでした」と exit 1 にすると、設定なしで手動実行
            // したときに原因を取り違える
            if resolved == nil {
                print("selftest: hotkeyUnset=true (設定に hotkey が無いので登録対象なし)")
                fflush(stdout)
            } else {
                fail("ホットキーを登録できませんでした (resolved=\(resolved!))")
            }
        }

        // 最近の録画の走査。結果は Task 経由で MainActor に届くので、**RunLoop を回しても
        // 届かない** — RunLoop.main.run(until:) は Swift Concurrency の main executor に
        // 積まれたタスクを実行しない。既存の待機 (popover.isShown / recording.isActive) が
        // RunLoop で成立しているのは、そちらが同期的に更新される状態を見ているため。
        // ここは await で待ってから出力し、終了もその中で行う
        setup.reloadRecentRecordings()
        Task { @MainActor in
            // 走査の «完了» を待つ。結果が空かどうかで判定すると、本当に 0 件の
            // ディレクトリでも 5 秒待たされ、しかも «未完了» と区別できない
            let deadline = Date().addingTimeInterval(5)
            while !setup.recentScanFinished, Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            print("selftest: scanFinished=\(setup.recentScanFinished)")
            print("selftest: recentCount=\(setup.recentRecordings.count)")
            for item in setup.recentRecordings {
                print("selftest: recent=\(item.url.lastPathComponent)"
                    + " transcript=\(item.transcriptURL.map { $0.lastPathComponent } ?? "(なし)")")
            }

            // 設置した 4 パターンが «期待のサイドカー判定» に一致するか (issue #147)。
            // KILDE_GUI_SELFTEST_OUTPUT が指定されたときだけ設置する —
            // ユーザーの実ディレクトリに検証用ファイルを残さないため
            if ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_OUTPUT"] != nil {
                let expected: [String: String?] = [
                    // 既定名のサイドカー
                    "kilde-selftest-take1.mov": "kilde-selftest-take1.md",
                    // 連番退避 (TranscriptWriter.write が既定名を避けて作る形)
                    "kilde-selftest-take2.mov": "kilde-selftest-take2-2.md",
                    // サイドカー無し
                    "kilde-selftest-take3.mov": nil,
                    // 非数字接尾辞は «退避» と誤判定させない
                    "kilde-selftest-take4.mov": nil,
                ]
                let byName = Dictionary(uniqueKeysWithValues: setup.recentRecordings.map {
                    ($0.url.lastPathComponent, $0.transcriptURL?.lastPathComponent)
                })
                for (recording, expectedSidecar) in expected {
                    guard let actual = byName[recording] else {
                        print("selftest: transcriptMatch=false reason=recordingMissing"
                            + " \(recording)")
                        fflush(stdout)
                        fail("最近の録画に \(recording) が現れません"
                            + " (走査のフィルタか limit が退行している可能性)")
                        continue
                    }
                    let ok = actual == expectedSidecar
                    print("selftest: transcriptMatch=\(ok) \(recording)"
                        + " expect=\(expectedSidecar ?? "(なし)")"
                        + " actual=\(actual ?? "(なし)")")
                    if !ok {
                        fail("\(recording) のサイドカー判定が期待と一致しません"
                            + " (expect=\(expectedSidecar ?? "nil") actual=\(actual ?? "nil"))")
                    }
                }
            }

            // Finder に渡す URL は **実装本体 (RecordingNotifier.revealTarget) に決めさせる**。
            // ここで分岐を書き写すと、実装が退行してもこの検証は通ってしまう
            if let first = setup.recentRecordings.first {
                let target = RecordingNotifier.revealTarget(for: first.url)
                print("selftest: revealTarget=\(target.url.path)"
                    + " select=\(target == .select(first.url))")
            }
            // 欠損ファイルの URL は **列挙で得た URL から作る** — outputDirectory は
            // 環境変数の文字列由来で /tmp のままだが、列挙結果は解決済みの
            // /private/tmp を返す。同じディレクトリなのに文字列が違うので、
            // 基準を揃えないと検証側で比較できない
            let baseDirectory = setup.recentRecordings.first?.url.deletingLastPathComponent()
                ?? setup.request.outputDirectory
            let missing = baseDirectory.appendingPathComponent("kilde-does-not-exist.mov")
            let fallback = RecordingNotifier.revealTarget(for: missing)
            print("selftest: revealFallback=\(fallback.url.path)"
                + " select=\(fallback == .select(missing))")
            fflush(stdout)
            // 走査が終わらないまま時間切れになったら **失敗として終える**。
            // exit(0) にすると、検証していないのに «成功» と報告することになる
            // (T21 は stdout も見るが、終了コードだけを見る手動実行が誤判定する)
            guard setup.recentScanFinished else {
                fail("最近の録画の走査が 5 秒で完了しませんでした")
            }
            exit(0)
        }
    }

    /// «最近の録画» のサイドカー検出を確かめるための 4 パターンを
    /// KILDE_GUI_SELFTEST_OUTPUT のディレクトリに置く (issue #147)。
    ///
    /// **KILDE_GUI_SELFTEST_OUTPUT が指定されたときだけ** 呼ぶ — ユーザーの実
    /// ディレクトリに検証用のファイルを残さないため。走査は中身を見ない
    /// (拡張子と `kilde-` 接頭辞で拾う) ので、録画の中身は空でよい。
    /// サイドカーの中身も走査では読まれないが、«開く» で手動確認したときに
    /// 何のファイルか分かるように 1 行入れておく
    @MainActor
    private static func plantRecentRecordingFixtures(in directory: URL) {
        // (録画ファイル, サイドカー) の組。サイドカー名が検出ロジックの入力になる
        let fixtures: [(recording: String, sidecar: String?)] = [
            ("kilde-selftest-take1.mov", "kilde-selftest-take1.md"),      // 既定名
            ("kilde-selftest-take2.mov", "kilde-selftest-take2-2.md"),    // 連番退避
            ("kilde-selftest-take3.mov", nil),                            // サイドカー無し
            // 非数字の接尾辞 — «退避» と誤判定してはいけない
            ("kilde-selftest-take4.mov", "kilde-selftest-take4-note.md"),
        ]
        let previous = Date(timeIntervalSinceNow: -60)
        for fixture in fixtures {
            let recording = directory.appendingPathComponent(fixture.recording)
            do {
                try Data().write(to: recording, options: .atomic)
                // 更新日時を実時刻より過去 (60 秒前) にする — 走査は新しい方から
                // recentLimit (5) 件に切るので、直前に録った実録画と競合しても
                // 実録画を優先させる。一覧から漏れたら
                // transcriptMatch=false reason=recordingMissing で失敗になるので、
                // 漏れは黙って成功にならない
                try FileManager.default.setAttributes(
                    [.modificationDate: previous], ofItemAtPath: recording.path)
            } catch {
                fail("検証用の録画ファイルを作成できません (\(fixture.recording)): \(error)")
            }
            if let sidecar = fixture.sidecar {
                let body = "# selftest \(fixture.recording)\n"
                do {
                    try body.data(using: .utf8)?.write(
                        to: directory.appendingPathComponent(sidecar), options: .atomic)
                } catch {
                    fail("検証用のサイドカーを作成できません (\(sidecar)): \(error)")
                }
            }
        }
        print("selftest: fixturesPlanted=4 in=\(directory.path)")
        fflush(stdout)
    }

    /// «端末の言語設定» の非対応フォールバックの判定検証 (issue #486)。
    /// 合成音声では «判定不能» を実経路で再現できない («無音トラックの誤検出» —
    /// needsLocaleGuidance のコメント参照) ため、純関数の真理値表と対応判定の分岐、
    /// 案内文のマーカーを直接確かめる。KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE の
    /// 指定が前提 (その値を «非対応» と判定すべきことを見る)
    private static func runLocaleGuidance() {
        // 1) 純関数 (needsLocaleGuidance) の真理値表。nil 要素 = «判定不能で
        //    フォールバック» を 1 つでも含み、かつフォールバックが非対応のときだけ案内
        let table: [([String?]?, Bool, Bool)] = [
            (["ja-jp"], true, false),       // 判定済みのみ → 案内不要
            ([nil], true, false),           // 判定不能でもフォールバック対応 → 案内不要
            (["ja-jp"], false, false),      // フォールバック非対応だが判定は成功 → 案内不要
            ([nil], false, true),           // 判定不能 + フォールバック非対応 → 案内
            (["ja-jp", nil], false, true),  // 混在 (1 トラックだけ判定不能) → 案内
            (nil, false, false),            // 自動判定なし (単一ロケール経路) → 案内不要
            (nil, true, false),
        ]
        for (locales, fallbackSupported, expected) in table {
            let actual = TranscriptionCoordinator.needsLocaleGuidance(
                perTrackLocales: locales, fallbackSupported: fallbackSupported)
            guard actual == expected else {
                fail("needsLocaleGuidance の判定が期待と違います: locales=\(String(describing: locales))"
                    + " fallbackSupported=\(fallbackSupported) 期待=\(expected) 実際=\(actual)")
            }
        }
        print("selftest: needsLocaleGuidance truth table ok (\(table.count) cases)")
        guard let fake = ProcessInfo.processInfo
            .environment["KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE"], !fake.isEmpty else {
            fail("KILDE_GUI_SELFTEST_FAKE_UNSUPPORTED_LOCALE を指定してください (このモードの前提)")
        }
        Task { @MainActor in
            // 2) isLocaleSupported の分岐。fake に指定したロケールは «非対応»、
            //    対応一覧の «fake 以外» は «対応» と判定されるべき。一覧が空の環境
            //    (文字起こし非対応) は «対応» 扱いに倒す契約 — true を期待する
            let fakeNormalized = Transcriber.normalizedBCP47(fake)
            let fakeResult = await TranscriptionCoordinator.isLocaleSupported(fakeNormalized)
            guard fakeResult == false else {
                fail("isLocaleSupported(fake=\(fakeNormalized)) が false になりませんでした")
            }
            let supported = await Transcriber.supportedLocales()
            let other = supported.first {
                Transcriber.normalizedBCP47($0) != fakeNormalized
            } ?? "en-US"
            let otherResult = await TranscriptionCoordinator.isLocaleSupported(other)
            guard otherResult == true else {
                fail("isLocaleSupported(\(other)) が true になりませんでした")
            }
            // 3) 案内文のマーカー。EXPECT_FAILURE_TEXT で使う断片が errorDescription に
            //    含まれることを見る — 案内文を変えたときにテストの部分列が空振りするのを防ぐ。
            //    案内文はローカライズされるようになった (issue #571) ので、言語非依存の
            //    条件は «非空で identifier を含む» までにし、ja 断片の照合は実行言語が
            //    ja のときだけ行う (EXPECT_FAILURE_TEXT の既定断片は ja 文。開発機は
            //    ja 前提なので drift 検出の効力は落とさない — cubic レビュー指摘)
            let error = UnsupportedDeviceLocaleError(localeIdentifier: fakeNormalized)
            let description = error.errorDescription
            guard let description, !description.isEmpty, description.contains(fakeNormalized) else {
                fail("UnsupportedDeviceLocaleError の案内文が空か identifier «\(fakeNormalized)» を含みません: \(error.description)")
            }
            if Locale.preferredLanguages.first?.hasPrefix("ja") == true {
                let marker = "録音からの言語判定もできませんでした"
                guard description.contains(marker) else {
                    fail("UnsupportedDeviceLocaleError の案内文にマーカー «\(marker)» がありません: \(error.description)")
                }
            }
            print("selftest: locale guidance ok (fake=\(fakeNormalized), other=\(other), marker ok)")
            fflush(stdout)
            exit(0)
        }
    }

    /// 文字起こし経路の検証 (KILDE_GUI_SELFTEST_TRANSCRIBE=1、issue #146)。
    ///
    ///     KILDE_GUI_SELFTEST_TRANSCRIBE=1 \
    ///         KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT=<音声ファイル> KildeGUI.app/Contents/MacOS/KildeGUI
    ///
    /// GUI 本体と同じ経路 (RecordingSetup の文字起こし設定 → TranscriptionCoordinator.Job →
    /// enqueue → モデル状態確認 → 必要ならモデル取得 → 文字起こし → サイドカー書き出し) を
    /// UI 操作なしで通す。入力は録画ファイルとして用意した音声 (say + afconvert で自作) を
    /// «録画の完了物» として渡す — エンジンの transcribeWithSpeakers はファイルを読むだけなので
    /// 録画である必要はない
    ///
    /// 自動で確かめられるのはここまで、という線引き:
    /// - **確かめられる**: enqueue → 完了 (lastCompletion) までのパイプライン、
    ///   サイドカーが録画ファイルの隣に書かれること (受け入れ条件②の «録画ファイルは残る» 側)
    /// - **確かめられない**: «録画完了 → 自動 enqueue» の配線 (実録画が要るため —
    ///   KILDE_GUI_SELFTEST_RECORD との組み合わせは手動確認に頼る)、オフラインでの
    ///   モデル取得失敗と再試行 (ネットワークの再現が要る。コード上は録画完了の sink から
    ///   切り離されているため、失敗しても録画機能に影響しない構造で担保)
    @MainActor
    private static func runTranscription(setup: RecordingSetup, transcription: TranscriptionCoordinator) {
        let env = ProcessInfo.processInfo.environment
        guard let input = env["KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT"], !input.isEmpty else {
            fail("KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT で音声ファイルを指定してください")
        }
        let inputURL = URL(fileURLWithPath: input)
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            fail("入力音声が存在しません: \(inputURL.path)")
        }
        // エンジンがこの環境で文字起こしに対応しているか。非対応環境では
        // «モデル取得に失敗» のような分かりにくい形ではなく、ここではっきり落とす
        guard setup.transcriptionAvailable else {
            fail("この環境で Transcriber.isSupported=false です (文字起こし非対応)")
        }
        // transcribeEnabled はユーザー設定 (~/.kilde/config.json) 由来で既定無効。
        // セルフテストは «設定を変えずに経路だけ» を確かめたいので、ここで強制有効にする
        // (RECORD が setup.request を直接弄るのと同じ考え)。ユーザーの config は書き換えない
        if !setup.transcribeEnabled {
            setup.transcribeEnabled = true
            print("selftest: transcribeEnabled forced=true (config は変更しません)")
        }
        // 書き出し先の検査 (issue #164): env で指定されたフォルダを setup に直接設定する。
        // AppDelegate の onCompletion が setup.exportDirectory を読むため、env を
        // 見るだけでは書き出しが走らない (transcribeEnabled の強制と同じ流儀)
        if let exportDir = ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_EXPORT_DIR"] {
            setup.exportDirectory = URL(fileURLWithPath: exportDir, isDirectory: true)
            print("selftest: exportDirectory forced=\(exportDir)")
        }
        // KILDE_GUI_SELFTEST_TRANSCRIBE_LOCALE (issue #486): Job へ渡す localeID の上書き。
        // «nil» / «端末» は端末の言語設定 (nil) を、«auto» は録音からの判定を、
        // それ以外はその値をそのまま Job に渡す。setup (config) には触れない —
        // «設定を変えずに経路だけ» の方針を保つため。未指定なら従来どおり
        // setup.transcriptLocale (config 由来) を使う
        let localeOverride = env["KILDE_GUI_SELFTEST_TRANSCRIBE_LOCALE"]
        let jobLocaleID: String?
        if let override = localeOverride {
            jobLocaleID = (override == "nil" || override == "端末") ? nil : override
        } else {
            jobLocaleID = setup.transcriptLocale
        }
        if localeOverride != nil {
            print("selftest: transcriptLocale forced=\(jobLocaleID.map { "'\($0)'" } ?? "nil (端末の言語設定)")")
        }
        // KILDE_GUI_SELFTEST_SUMMARY=1 (issue #163): 要約付きで走らせる。
        // 要約は Markdown の先頭側に載るため、出力形式は .md に強制される
        // (TranscriptionCoordinator の契約)
        let withSummary = ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_SUMMARY"] == "1"
        let outputFormat: TranscriptOutputFormat = withSummary ? .markdown : setup.transcriptFormat
        let sidecar = TranscriptWriter.sidecarURL(forRecording: inputURL, format: outputFormat)
        // 前回実行の残骸があると «書かれた» と誤判定するので先に消す
        try? FileManager.default.removeItem(at: sidecar)
        print("selftest: transcribe input=\(inputURL.lastPathComponent)"
            + " format=\(outputFormat)"
            + " summary=\(withSummary ? "on (standard)" : "off")"
            + " locale=\(jobLocaleID.map { "'\($0)'" } ?? "nil (端末の言語設定)")")
        print("selftest: expect sidecar=\(sidecar.path)")
        fflush(stdout)
        // 本体と同じ «録画完了時のスナップショット» の形で Job を作る
        transcription.enqueue(TranscriptionCoordinator.Job(
            recordingURL: inputURL,
            format: outputFormat,
            summaryTemplate: withSummary ? .standard : nil,
            localeID: jobLocaleID,
            recordingDuration: nil))
        // lastCompletion / lastFailure の更新は Swift Concurrency で届くため
        // RunLoop.main.run では観測できない (reportNotifyTargets のコメントと同じ理由) —
        // await で待つ。完了時の終了処理 (サイドカー検査と exit) は
        // awaitTranscriptionResult に共通化 (RECORD_TRANSCRIBE と同じ経路)
        awaitTranscriptionResult(recordingURL: inputURL, setup: setup, transcription: transcription)
    }

    /// 文字起こし 1 件の完了 (lastCompletion / lastFailure) を待ち、サイドカーの
    /// 存在と非空を確かめてから exit(0) する。TRANSCRIBE (入力音声を直接 enqueue) と
    /// RECORD_TRANSCRIBE (実録画の完了 → AppDelegate の sink が自動で enqueue) の
    /// 両方から使う — «録画が終わった後にどちらの経路で積まれても同じ検査を通る»
    /// ことを意図した共通化
    ///
    /// 初回は言語モデルの取得 (数GB 級) が入ることがあるので上限は長めに取る。
    /// 10 秒ごとに段階と進捗を出す — «止まっている» のと «進んでいる» を
    /// 外から区別できるようにするため
    @MainActor
    private static func awaitTranscriptionResult(
        recordingURL: URL, setup: RecordingSetup, transcription: TranscriptionCoordinator) {
        Task { @MainActor in
            let deadline = Date().addingTimeInterval(600)
            var lastReport = Date()
            while transcription.lastCompletion == nil, transcription.lastFailure == nil,
                  Date() < deadline {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if Date().timeIntervalSince(lastReport) >= 10 {
                    print("selftest: waiting phase=\(transcriptPhaseText(transcription.runPhase))"
                        + " queue=\(transcription.queue.count)")
                    fflush(stdout)
                    lastReport = Date()
                }
            }
            if let failure = transcription.lastFailure {
                // KILDE_GUI_SELFTEST_TRANSCRIBE_EXPECT_FAILURE_TEXT (issue #486):
                // «正しく失敗する» ことを確かめる検証。lastFailure.message に指定部分列が
                // 含まれていれば合格 (exit 0) — 通常経路の «失敗 = テスト失敗» を、
                // 期待した失敗だけ反転させる。部分列は案内文の固有の断片を渡す
                // («録音からの言語判定もできませんでした» — UnsupportedDeviceLocaleError)
                let expectFailureText = ProcessInfo.processInfo
                    .environment["KILDE_GUI_SELFTEST_TRANSCRIBE_EXPECT_FAILURE_TEXT"]
                if let expectFailureText, !expectFailureText.isEmpty {
                    if failure.message.contains(expectFailureText) {
                        print("selftest: expected failure observed (contains \"\(expectFailureText)\")")
                        fflush(stdout)
                        exit(0)
                    }
                    fail("失敗メッセージが期待と異なります。期待=\(expectFailureText) 実際=\(failure.message)")
                }
                fail("文字起こしが失敗: \(failure.message)\(failure.detail.map { " [\($0)]" } ?? "")")
            }
            guard let completion = transcription.lastCompletion else {
                fail("文字起こしが 10 分で完了しませんでした (モデル取得が進んでいない?)")
            }
            // «失敗を期待» していたのに完了した場合も不合格 (issue #486) —
            // 反転検証が «成功で誤って通る» のを防ぐ
            if let expectFailureText = ProcessInfo.processInfo
                   .environment["KILDE_GUI_SELFTEST_TRANSCRIBE_EXPECT_FAILURE_TEXT"],
               !expectFailureText.isEmpty {
                fail("失敗を期待しましたが文字起こしは成功しました (期待=\(expectFailureText))")
            }
            // 書き出し先は TranscriptWriter の契約 (録画ファイルの隣) どおりか、
            // 存在するか、空でないかを見る。存在チェックだけだと別の場所に書いても
            // 通ってしまうので、期待パスと比較する (/tmp → /private/tmp の
            // symlink ゆらぎは両辺を解決して吸収する)。空ファイルなら «書けた» と
            // 偽る経路がないか確かめられない
            // SUMMARY=1 のときは .md 強制 (TranscriptionCoordinator の契約) を
            // 期待値側にも反映する
            let withSummary = ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_SUMMARY"] == "1"
            let expectedFormat: TranscriptOutputFormat = withSummary ? .markdown : setup.transcriptFormat
            let expectedSidecar = TranscriptWriter.sidecarURL(
                forRecording: recordingURL, format: expectedFormat)
            guard completion.sidecarURL.resolvingSymlinksInPath().path
                    == expectedSidecar.resolvingSymlinksInPath().path else {
                fail("サイドカーの書き出し先が期待と違います: "
                    + "\(completion.sidecarURL.path) (期待 \(expectedSidecar.path))")
            }
            guard FileManager.default.fileExists(atPath: completion.sidecarURL.path) else {
                fail("サイドカーが存在しません: \(completion.sidecarURL.path)")
            }
            let bytes = (try? FileManager.default.attributesOfItem(
                atPath: completion.sidecarURL.path)[.size] as? Int).flatMap { $0 } ?? 0
            guard bytes > 0 else {
                fail("サイドカーが空です: \(completion.sidecarURL.path)")
            }
            print("selftest: transcribed segments->\(completion.sidecarURL.lastPathComponent)"
                + " bytes=\(bytes) job=\(completion.job.recordingURL.lastPathComponent)")
            // 書き出し先の検査 (issue #164)。KILDE_GUI_SELFTEST_EXPORT_DIR が
            // 設定されているときは、AppDelegate の onCompletion 経由で .md が
            // 複製され、frontmatter を持っていることを確かめる
            if let exportDir = ProcessInfo.processInfo.environment["KILDE_GUI_SELFTEST_EXPORT_DIR"],
               completion.sidecarURL.pathExtension.lowercased() == "md" {
                let exported = URL(fileURLWithPath: exportDir, isDirectory: true)
                    .appendingPathComponent(completion.sidecarURL.lastPathComponent)
                let deadline = Date().addingTimeInterval(10)
                while !FileManager.default.fileExists(atPath: exported.path), Date() < deadline {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
                guard let text = try? String(contentsOf: exported, encoding: .utf8) else {
                    fail("議事録が書き出されていません: \(exported.path)")
                }
                guard text.hasPrefix("---\ntitle:") else {
                    fail("書き出した議事録に frontmatter がありません: \(exported.path)")
                }
                print("selftest: export confirmed file=\(exported.lastPathComponent)")
            }
            if withSummary {
                // 要約付き経路 (issue #163): «## 要約» がサイドカーに載っていること。
                // スキップ理由 (Apple Intelligence 無効など) があればそれ自体を失敗にする —
                // «案内が出て要約が無い» はこの環境では期待した経路ではない
                if let note = completion.summaryNote {
                    fail("要約がスキップされた: \(note)")
                }
                guard completion.summary != nil else {
                    fail("要約がサイドカーに反映されていません (summary == nil)")
                }
                let text = (try? String(contentsOf: completion.sidecarURL, encoding: .utf8)) ?? ""
                let trimmedLocale = completion.job.localeID?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                func summaryHeading(for language: OutputLanguage) -> String {
                    switch language {
                    case .ja: return "## 要約"
                    case .en: return "## Summary"
                    case .es: return "## Resumen"
                    case .ko: return "## 요약"
                    case .zhHans: return "## 摘要"
                    }
                }
                if trimmedLocale.isEmpty || trimmedLocale.lowercased() == "auto" {
                    // 端末言語・自動判定では出力言語が対応 5 ロケールのいずれにもなりうるため、
                    // エンジンの parseSummary で全出力言語の要約節を判定する (issue #681 / #688)
                    guard TranscriptFormatter.parseSummary(fromMarkdown: text) != nil else {
                        fail("サイドカーに要約節がありません: \(completion.sidecarURL.path)")
                    }
                    let matchedHeading = OutputLanguage.allCases
                        .map(summaryHeading(for:))
                        .first(where: { text.contains($0) })
                    let label = matchedHeading.map { String($0.dropFirst(3)) } ?? "parsed"
                    print("selftest: summary sections=\(label) confirmed")
                } else {
                    let expectedHeading = summaryHeading(
                        for: TranscriptionCoordinator.outputLanguage(
                            forLocaleID: completion.job.localeID))
                    guard text.contains(expectedHeading) else {
                        fail("サイドカーに «\(expectedHeading)» がありません: \(completion.sidecarURL.path)")
                    }
                    print("selftest: summary sections=\(expectedHeading.dropFirst(3)) confirmed")
                }
            }
            fflush(stdout)
            exit(0)
        }
    }

    /// «中止» 経路の検証 (KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL=1、issue #146 の
    /// 受け入れ条件② «キャンセルで出力ファイルが残らず、録画ファイルは残る»)。
    ///
    ///     KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL=1 \
    ///         KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT=<長めの音声> KildeGUI.app/Contents/MacOS/KildeGUI
    ///
    /// enqueue 直後に cancelAll して、(1) running が nil に戻る、(2) lastCompletion /
    /// lastFailure が立たない、(3) サイドカーが残らない、の 3 点を見る。
    /// «キャンセルは失敗に数えない» 設計の回帰をここで落とす。
    /// «直後» を選ぶのは最悪ケースのため — エンジンの SpeechAnalyzer 初期化は
    /// キャンセル通知窓の外で走るので、この窓での中止は Task が hung しうる
    /// (実測)。hung は cancelAll 側の観測タイムアウト (5 秒) で UI 状態が
    /// 戻るため、このテストはその復帰経路も通る。進行中の中止 (onCancel 経由) は
    /// エンジン側で実測済み (kilde-cli-swift SpeechTranscriberEngine のコメント)
    @MainActor
    private static func runTranscriptionCancel(setup: RecordingSetup, transcription: TranscriptionCoordinator) {
        let env = ProcessInfo.processInfo.environment
        guard let input = env["KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT"], !input.isEmpty else {
            fail("KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT で音声ファイルを指定してください")
        }
        let inputURL = URL(fileURLWithPath: input)
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            fail("入力音声が存在しません: \(inputURL.path)")
        }
        guard setup.transcriptionAvailable else {
            fail("この環境で Transcriber.isSupported=false です (文字起こし非対応)")
        }
        // runTranscription と同じ «設定を変えずに経路だけ» の方針
        if !setup.transcribeEnabled {
            setup.transcribeEnabled = true
            print("selftest: transcribeEnabled forced=true (config は変更しません)")
        }
        let sidecar = TranscriptWriter.sidecarURL(forRecording: inputURL, format: setup.transcriptFormat)
        try? FileManager.default.removeItem(at: sidecar)
        print("selftest: transcribe-cancel input=\(inputURL.lastPathComponent)")
        print("selftest: expect no sidecar=\(sidecar.path)")
        fflush(stdout)
        transcription.enqueue(TranscriptionCoordinator.Job(
            recordingURL: inputURL,
            format: setup.transcriptFormat,
            summaryTemplate: nil,
            localeID: setup.transcriptLocale,
            recordingDuration: nil))
        transcription.cancelAll()
        Task { @MainActor in
            // cancelAll は running を即 nil にしない設計 («止まっている途中» を
            // UI に見せる) ので、catch 経由で空になるのを待つ
            let deadline = Date().addingTimeInterval(60)
            while transcription.running != nil, Date() < deadline {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard transcription.running == nil else {
                fail("cancelAll 後 60 秒で running が空になりません (キャンセルが届いていない?)")
            }
            if transcription.lastCompletion != nil {
                fail("キャンセル後に lastCompletion が立っています (中止したのに完了扱い)")
            }
            if transcription.lastFailure != nil {
                fail("キャンセル後に lastFailure が立っています (キャンセルが失敗に数えられている)")
            }
            if FileManager.default.fileExists(atPath: sidecar.path) {
                fail("キャンセル後にサイドカーが残っています: \(sidecar.path)")
            }
            print("selftest: cancelled cleanly (no completion, no failure, no sidecar)")
            fflush(stdout)
            exit(0)
        }
    }

    /// «録画 → 停止 → 自動文字起こし → 出力検証» の完全経路
    /// (KILDE_GUI_SELFTEST_TRANSCRIBE=<秒>、issue #150)。
    ///
    ///     KILDE_GUI_SELFTEST_TRANSCRIBE=<秒> KILDE_GUI_SELFTEST_OUTPUT=<保存先ディレクトリ> \
    ///         KILDE_GUI_SELFTEST_AUDIO=device:BlackHole 2ch \
    ///         [KILDE_GUI_SELFTEST_POPOVER=close] KildeGUI.app/Contents/MacOS/KildeGUI
    ///
    /// #146 の録画なし版 (値が 1) と違い、**実録画を伴う**。録画中に say で作った
    /// テスト音声を再生し、停止後の «録画完了 → 自動 enqueue» (AppDelegate の配線) を
    /// 経て、サイドカーに «喋った内容のキーワード» が乗るまでを機械的に確かめる。
    /// KILDE_GUI_SELFTEST_POPOVER=close を重ねると、**パネルを閉じた状態でも**
    /// 録画も文字起こしも完了すること (TranscriptionCoordinator は AppDelegate 持ちで
    /// パネルに寿命がない) を検証する
    ///
    /// 実録画のため録画のスロット (権限・既定出力) を占有する — 並行する録画テスト
    /// (KILDE_GUI_SELFTEST_RECORD、kilde-cli-swift 側の統合テスト) と同時に回さない
    @MainActor
    private static func runTranscribeWithRecording(
        seconds: Double, setup: RecordingSetup, recording: RecordingController,
        transcription: TranscriptionCoordinator, popover: PopoverControl) {
        let env = ProcessInfo.processInfo.environment
        guard setup.transcriptionAvailable else {
            fail("この環境で Transcriber.isSupported=false です (文字起こし非対応)")
        }
        // 喋らせる文章と検索するキーワード。SpeechTranscriber の認識精度は環境次第なので
        // «全部一致» を要求せず、1 語でも乗っていれば成功とする (0 語は «無音» か
        // «認識失敗» で、どちらも «文字起こしが動いた» の証明にならない)
        let speechText = "これはマイクテストの録画です。テスト、テスト。以上です。"
        let keywords = ["テスト", "マイク", "録画"]
        // テスト音声は録画の前に作っておく。say と afplay は «既定出力デバイス» から鳴るので、
        // 内蔵スピーカーが使えない環境 (クラムシェル) では既定出力を BlackHole に向けて、
        // KILDE_GUI_SELFTEST_AUDIO=device:BlackHole 2ch で拾う (docs/DEVELOPMENT.md §3)
        let voice = env["KILDE_GUI_SELFTEST_SPEECH_VOICE"] ?? "Kyoko"
        let speechURL = makeSpeechSample(text: speechText, voice: voice)
        applyRecordingRequest(setup, env: env)
        let options: RecordOptions
        do {
            options = try setup.makeOptions()
        } catch {
            fail("録画オプションを作れません: \(error)")
        }
        // transcribeEnabled はユーザー設定 (~/.kilde/config.json) 由来で既定無効。
        // «録画完了 → 自動 enqueue» の配線 (AppDelegate の sink) はこの値を見るため、
        // 録画なし版と同じくメモリ上で強制有効にする (config は書き換えない)
        if !setup.transcribeEnabled {
            setup.transcribeEnabled = true
            print("selftest: transcribeEnabled forced=true (config は変更しません)")
        }
        // キーワード照合は日本語固定のため、認識言語もメモリ上で ja-JP に寄せる。
        // «ja 以外の言語設定だと 1 語も一致しない» 偽陰性を、端末設定に頼らず潰すため
        // («設定を変えずに経路だけ» の方針どおり config は書き換えない)
        if setup.transcriptLocale != "ja-JP" {
            setup.transcriptLocale = "ja-JP"
            print("selftest: transcriptLocale forced=ja-JP (config は変更しません)")
        }
        let format = setup.transcriptFormat
        let closesPopover = env["KILDE_GUI_SELFTEST_POPOVER"] == "close"
        if closesPopover {
            // RECORD 版と同じ: LSUIElement のアプリをターミナルから起動すると
            // 非アクティブのままで NSPopover が出ないので、明示的にアクティブ化してから開く
            NSApp.activate(ignoringOtherApps: true)
            popover.show()
            if !popover.isShown() {
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                popover.show()
            }
            guard popover.isShown() else {
                // この時点ではまだ recording.start していないため、makeOptions が確保した
                // 予約の清掃を Recorder に任せられない — 自分で片付けてから失敗する
                if let r = options.outputReservation, !r.removeIfStillReserved() {
                    FileHandle.standardError.write(
                        "WARNING: 予約した出力ファイルを削除できませんでした: \(r.url.path)\n"
                            .data(using: .utf8)!)
                }
                fail("ポップオーバーを開けませんでした (isShown=false)")
            }
            print("selftest: popover shown=true")
            fflush(stdout)
        }

        let closed = ClosedState()

        recording.whenSessionEnds {
            switch recording.phase {
            case .finished(let url):
                // close に失敗した場合は既に fail() が原因を出し、停止 → ファイナライズを
                // 待っている (RECORD 版と同じ譲り)。ここで先へ進むと exit(1) を追い越し、
                // 失敗を成功と誤判定する
                if closesPopover, closed.closeFailed {
                    return
                }
                if closesPopover {
                    guard let closedAt = closed.elapsed else {
                        fail("ポップオーバーを閉じる前に録画が終わりました")
                    }
                    guard recording.elapsed > closedAt else {
                        fail("ポップオーバーを閉じた後に録画が進んでいません (elapsed \(closedAt)s のまま)")
                    }
                    print("selftest: recording continued after close "
                        + "(elapsed \(String(format: "%.1f", closedAt))s → \(String(format: "%.1f", recording.elapsed))s)")
                }
                let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
                    .flatMap { $0 } ?? 0
                print("selftest: finished \(url.path) bytes=\(bytes) — waiting for transcription…")
                fflush(stdout)
                // ここでは exit しない — 文字起こしの完了まで待つ Task が検証と exit を担う
            case .failed(let message):
                fail("録画に失敗: \(message)")
            default:
                fail("想定外の状態で終了: \(recording.phase)")
            }
        }
        // 失敗時に停止 → ファイナライズできるよう、開始前に覚えておく
        active = recording
        recording.start(options)
        Task { @MainActor in
            // start() は .recording への遷移を待たずに返る。«録画が確実に進んだ状態» で
            // 音を鳴らすため、遷移を待ってから再生する
            let deadline = Date().addingTimeInterval(20)
            while recording.phase != .recording, Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard recording.phase == .recording else {
                fail("録画が始まりません (phase=\(recording.phase))")
            }
            if closesPopover {
                popover.close()
                // 閉じるのはアニメーション付きで、isShown はその間 true のまま (RECORD 版と同じ)
                let closeDeadline = Date().addingTimeInterval(3)
                while popover.isShown(), Date() < closeDeadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard !popover.isShown() else {
                    closed.closeFailed = true
                    fail("ポップオーバーを閉じられませんでした (3 秒待っても isShown=true)")
                }
                closed.elapsed = recording.elapsed
                print("selftest: popover closed shown=false"
                    + " elapsed=\(String(format: "%.1f", recording.elapsed))s bytes=\(recording.outputBytes)")
                fflush(stdout)
            }
            // テスト音声を鳴らす (録画進行中)。再生完了は待たない — 音が出ている間も
            // 録画が回り続けることが本経路の狙い
            guard playAudio(speechURL) else {
                fail("テスト音声を再生できませんでした (/usr/bin/afplay)")
            }
            print("selftest: playing \(speechURL.lastPathComponent) during recording")
            fflush(stdout)
            // 指定秒数録画を続けてから停止する。秒数は音声の長さより十分長く取る
            // (目安は docs/DEVELOPMENT.md §3)
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            recording.stop()
        }
        Task { @MainActor in
            // 1) 録画の完了を待つ (failed / 想定外は whenSessionEnds 側が fail で落とす)
            let recordDeadline = Date().addingTimeInterval(seconds + 60)
            var finishedURL: URL?
            while finishedURL == nil, Date() < recordDeadline {
                if case .finished(let url) = recording.phase {
                    finishedURL = url
                    break
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard let recordingURL = finishedURL else {
                fail("録画が \(Int(seconds + 60)) 秒で終わりませんでした (phase=\(recording.phase))")
            }
            // 2) «録画完了 → 自動 enqueue» (AppDelegate の sink)。#146 の録画なし版では
            // 確かめられなかった部分 — 実録画があって初めて通る経路
            let enqueueDeadline = Date().addingTimeInterval(15)
            while !transcription.isBusy, transcription.lastCompletion == nil,
                  transcription.lastFailure == nil, Date() < enqueueDeadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            // すぐ死んだジョブは «始まらない» ではなく «始まって失敗した» — 誤診しない
            if let failure = transcription.lastFailure {
                fail("文字起こしが失敗: \(failure.message)\(failure.detail.map { " [\($0)]" } ?? "")")
            }
            guard transcription.isBusy || transcription.lastCompletion != nil else {
                fail("録画完了後に文字起こしが始まりません"
                    + " (transcribeEnabled=\(setup.transcribeEnabled)"
                    + " available=\(setup.transcriptionAvailable))")
            }
            print("selftest: transcription enqueued after recording finished"
                + " (\(recordingURL.lastPathComponent))")
            fflush(stdout)
            // 3) 完了を待つ。上限は録画なし版と同じ 10 分 — 初回は言語モデルの取得
            // (数GB 級) が入ることがあるため
            let doneDeadline = Date().addingTimeInterval(600)
            var lastReport = Date()
            while transcription.lastCompletion == nil, transcription.lastFailure == nil,
                  Date() < doneDeadline {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if Date().timeIntervalSince(lastReport) >= 10 {
                    print("selftest: waiting phase=\(transcriptPhaseText(transcription.runPhase))"
                        + " queue=\(transcription.queue.count)")
                    fflush(stdout)
                    lastReport = Date()
                }
            }
            if let failure = transcription.lastFailure {
                fail("文字起こしが失敗: \(failure.message)\(failure.detail.map { " [\($0)]" } ?? "")")
            }
            guard let completion = transcription.lastCompletion else {
                fail("文字起こしが 10 分で完了しませんでした (モデル取得が進んでいない?)")
            }
            // 4) 出力検証。録画ファイルとサイドカーの両方が存在して空でないこと。
            // 書き出し先が TranscriptWriter の契約 (録画ファイルの隣) どおりかも見る
            let expectedSidecar = TranscriptWriter.sidecarURL(forRecording: recordingURL, format: format)
            guard completion.sidecarURL == expectedSidecar else {
                fail("サイドカーの位置が契約と違います: \(completion.sidecarURL.path)"
                    + " (期待: \(expectedSidecar.path))")
            }
            guard FileManager.default.fileExists(atPath: expectedSidecar.path) else {
                fail("サイドカーが存在しません: \(expectedSidecar.path)")
            }
            let bytes = (try? FileManager.default.attributesOfItem(
                atPath: expectedSidecar.path)[.size] as? Int).flatMap { $0 } ?? 0
            guard bytes > 0 else {
                fail("サイドカーが空です: \(expectedSidecar.path)")
            }
            let recordingBytes = (try? FileManager.default.attributesOfItem(
                atPath: recordingURL.path)[.size] as? Int).flatMap { $0 } ?? 0
            // 空の録画は «消灯・ロック中に実行した» 症状 (SCK がフレームを出さない) と
            // 音声入力が死んでいる症状を区別する目印になるので、ここで落とす
            guard recordingBytes > 0 else {
                fail("録画ファイルが空です: \(recordingURL.path)"
                    + " (消灯・ロック中に実行していないか確認してください)")
            }
            // 喋った内容のキーワードが乗っていること。«1 語でも一致» を PASS にする
            // (0 語なら無音か認識失敗で、文字起こしが内容を拾った証明にならない)
            let text = (try? String(contentsOf: expectedSidecar, encoding: .utf8)) ?? ""
            let normalized = normalizeForMatch(text)
            let matched = keywords.filter { normalized.contains(normalizeForMatch($0)) }
            guard !matched.isEmpty else {
                fail("サイドカーにキーワードが 1 つも見つかりませんでした"
                    + " (\(keywords.joined(separator: "/"))) 先頭: \(text.prefix(200))")
            }
            // «パネルを閉じた状態でも完了» の確認 (POPOVER=close 時)。閉じた直後に
            // isShown=false をポーリングで確認済みだが、«完了まで閉じたまま» も含めて
            // 見る (途中で表示が復活する退行を拾う)
            let popoverShownAtEnd = popover.isShown()
            if closesPopover, popoverShownAtEnd {
                fail("文字起こし完了時にポップオーバーが再表示されています")
            }
            print("selftest: transcribed sidecar=\(expectedSidecar.lastPathComponent)"
                + " bytes=\(bytes) keywords=\(matched.joined(separator: ","))"
                + " popoverShown=\(popoverShownAtEnd)"
                + " recordingBytes=\(recordingBytes)")
            fflush(stdout)
            // fail() は «停止 → ファイナライズ待ち» で RunLoop をポンプしている間に、この
            // Task («成功待ち») を先へ進めてしまう。closeFailed の譲りは whenSessionEnds 側に
            // しかないので、«失敗宣言のあとの成功報告» にならないよう exit の直前で確認する
            if isFailing {
                exit(1)
            }
            cleanupSpeech()
            exit(0)
        }
    }

    /// 録画の対象と音声を環境変数から RecordRequest に当てはめる
    /// (KILDE_GUI_SELFTEST_RECORD と実録画版 TRANSCRIBE の共通部分)。
    /// KILDE_GUI_SELFTEST_AUDIO: system (既定) / none / device:<UID or 名前> / app:<bundleID or 名前>。
    /// none は音声出力が使えない環境 (既定出力が鳴らないデバイスだと SCK の音声開始が -3818 で
    /// 失敗する) でも GUI → Recorder の経路を確かめるため。device: は BlackHole ループバックの
    /// ようにスピーカーを介さずに信号を入れて検証するため (既定の出力デバイスを変えずに済む)。
    /// app: は Audio Process Tap の経路 (macOS 15+、issue #364) を GUI と同じ
    /// RecordRequest.appSources から通すため — tap の生成は録画開始時にしか起こらないので、
    /// サンドボックス (MAS ビルド) での実測もこの経路で行う
    @MainActor
    private static func applyRecordingRequest(_ setup: RecordingSetup, env: [String: String]) {
        if let dir = env["KILDE_GUI_SELFTEST_OUTPUT"] {
            setup.request.outputDirectory = URL(fileURLWithPath: dir, isDirectory: true)
        }
        setup.request.target = .display(index: 0)
        setup.request.captureMic = false
        setup.request.inputDevices = []
        setup.request.appSources = []
        switch env["KILDE_GUI_SELFTEST_AUDIO"] ?? "system" {
        case "system":
            setup.request.captureSystemAudio = true
        case "none":
            setup.request.captureSystemAudio = false
        case let value where value.hasPrefix("device:"):
            setup.request.captureSystemAudio = false
            setup.request.inputDevices = [String(value.dropFirst("device:".count))]
        case let value where value.hasPrefix("app:"):
            // エンジン契約 (app と system は併用不可) に合わせて system を外す。
            // GUI の排他制御 (ContentView の音声セクション) と同じ向きの操作
            setup.request.captureSystemAudio = false
            setup.request.appSources = [String(value.dropFirst("app:".count))]
        case let other:
            // app: は bundleID のほかに名前の部分一致も受ける (エンジンの解決と同じ)
            fail("KILDE_GUI_SELFTEST_AUDIO は system / none / device:<名前> / app:<bundleID または名前> を指定してください: \(other)")
        }
    }

    /// say でテスト音声を作る。実在の会議音声や第三者の音声は使わない
    /// (AGENTS.md §6 — 検証用の音声はリポジトリに置かないので一時ディレクトリへ出す)
    private static func makeSpeechSample(text: String, voice: String) -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("kilde-selftest-speech-\(UUID().uuidString.prefix(8)).aiff")
        try? FileManager.default.removeItem(at: url)
        // 生成の成否にかかわらずこの関数がもつパスを先に登録する — say 失敗の fail()
        // から cleanupSpeech() が作りかけのファイルを片付けられるように
        // (playAudio まで届く前に失敗すると、誰も speechSampleURL を設定しなかった)
        MainActor.assumeIsolated { speechSampleURL = url }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", voice, "-o", url.path, text]
        do {
            try say.run()
        } catch {
            fail("テスト音声を作れません (/usr/bin/say の起動に失敗): \(error)")
        }
        say.waitUntilExit()
        guard say.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) else {
            fail("テスト音声を作れません (say 終了コード \(say.terminationStatus)。"
                + "KILDE_GUI_SELFTEST_SPEECH_VOICE=\(voice) が無い環境の可能性)")
        }
        return url
    }

    /// afplay と say の後片付け。**exit は子プロセスを殺さない**ので、鳴りっぱなしと
    /// 一時ファイルの残留は自分で止める (fail 経路と成功 exit の両方から呼ぶ)
    @MainActor
    private static func cleanupSpeech() {
        if let player = speechPlayer, player.isRunning {
            player.terminate()
        }
        speechPlayer = nil
        if let url = speechSampleURL {
            try? FileManager.default.removeItem(at: url)
            speechSampleURL = nil
        }
    }

    /// afplay で音声を再生する (起動だけして完了は待たない — «録画が回っている間に
    /// 音が出る» ことが目的)。プロセスと音声ファイルは cleanupSpeech() が片付ける
    private static func playAudio(_ url: URL) -> Bool {
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [url.path]
        do {
            try player.run()
        } catch {
            return false
        }
        MainActor.assumeIsolated {
            speechPlayer = player
        }
        return true
    }

    /// 実行段階の 1 行表記 (待ちループの定期ログに使う)
    private static func transcriptPhaseText(_ phase: TranscriptionCoordinator.RunPhase?) -> String {
        switch phase {
        case .preparingModel(let progress):
            return "preparingModel(\(Int(progress * 100))%)"
        case .detectingLocale:
            return "detectingLocale"
        case .transcribing(let progress):
            return "transcribing(\(Int(progress * 100))%)"
        case .summarizing(let progress):
            return "summarizing(\(Int(progress * 100))%)"
        case nil:
            return "nil"
        }
    }

    /// キーワード照合のための正規化 — 句読点・空白・改行を落とし小文字へ統一する。
    /// «マイクテストの録画です。» から «テスト» «録画» を探すとき、認識結果の
    /// 区切り方 (句点・読点の有無) を吸収するため
    private static func normalizeForMatch(_ text: String) -> String {
        let dropped: Set<Character> = ["、", "。", ",", ".", "\n", "\r", " ", "\u{3000}", "!", "?"]
        return text.lowercased().filter { !dropped.contains($0) }
    }

    /// ポップオーバーを閉じた時点の経過時間 (閉じる側と終了側のクロージャで共有する)
    @MainActor
    private final class ClosedState {
        var elapsed: TimeInterval?
        /// 閉じる操作が効かなかった (診断メッセージを取り違えないために持つ)
        var closeFailed = false
    }

    /// 実行中のセッション。失敗時に停止 → ファイナライズしてから終わるために持つ
    @MainActor private static var active: RecordingController?

    /// 一度でも fail() に入ったら立つ。fail() は RunLoop をポンプしながらファイナライズを
    /// 待つので、その間にほかの Task («成功待ち» や «録画開始待ち») が進行し、
    /// «失敗宣言のあとの成功報告» や fail() の再入 (二重のエラー報告と競合する
    /// 後片付け) が起こりうる — このフラグで両方を防ぐ
    @MainActor private static var isFailing = false

    /// 鳴らし中の afplay と say で作ったテスト音声 (cleanupSpeech が後片付けする)
    @MainActor private static var speechPlayer: Process?
    @MainActor private static var speechSampleURL: URL?

    /// 失敗して終了する。録画中なら停止してファイナライズを待つ — そのまま exit すると
    /// 書きかけのファイルが残り、`kilde inspect` が "Cannot Open" (-11829) になる
    private static func fail(_ message: String) -> Never {
        // 再入ガード。下の RunLoop ポンプの間にほかの Task が fail() に到達しても、
        // 2 つ目以降は報告も後片付けもせず、最初の経路の exit(1) に任せる
        if MainActor.assumeIsolated({ isFailing }) {
            exit(1)
        }
        MainActor.assumeIsolated { isFailing = true }
        FileHandle.standardError.write("selftest: \(message)\n".data(using: .utf8)!)
        // fail() は常にメインスレッドから呼ばれる。MainActor 隔離のプロパティに触るので
        // 参照はすべて assumeIsolated の中で行う
        let wasActive = MainActor.assumeIsolated { () -> Bool in
            cleanupSpeech()
            guard let recording = active, recording.isActive else { return false }
            recording.stop()
            return true
        }
        if wasActive {
            // ファイナライズの完了を待つ (待てなければあきらめて終了する)
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline, MainActor.assumeIsolated({ active?.isActive ?? false }) {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
        }
        exit(1)
    }
}
