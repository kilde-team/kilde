import Foundation
import KildeCore

/// 文字起こしサイドカー (.md) と要約の出力言語配線のセルフテスト
/// (KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE=1、kilde#681 / #688、kilde-cli-swift#159 / #161)。
///
///     KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** — 純粋関数 (`outputLanguage(forLocaleID:)` と
/// `detectedOutputLanguage(from:)`) の対応 5 ロケール (ja / en / es / ko / zh-Hans) と
/// フォールバックの対応表、および `TranscriptionCoordinator.summarizeAndWrite` へ
/// 要約ステップのスタブ (`SummaryStep`) を注入した多言語書き出しを決定的に確かめる
/// (`SelfTestTranscriptStash.swift` と同じ一時ディレクトリ + スタブ注入方式)。
///
/// 要約ステップに入るケースは `MeetingSummarizer.unsupportedReason` が nil の環境
/// (Apple Intelligence が有効な macOS 26+) が前提 — 非対応環境では要約付きケースを
/// スキップし、環境に依らない純粋関数と要約なし書き出しのケースを実行する。
/// 全ケースが通れば終了コード 0、1 件でも外れれば 1
extension SelfTest {
    /// MainActor の実行を止めずに非同期で検証を回し、終わったら終了する
    /// (`SelfTestTranscriptStash` と同じ流儀)
    static func runOutputLanguage() {
        Task { await runOutputLanguageChecks() }
    }

    @MainActor
    private static func runOutputLanguageChecks() async -> Never {
        var failures = 0
        var skipped = 0
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kilde-selftest-output-language-\(UUID().uuidString)", isDirectory: true)

        func mark(_ ok: Bool, _ name: String, _ detail: String = "") {
            let markText = ok ? "ok" : "FAIL"
            print("selftest: output-language[\(markText)] \(name)" + (ok || detail.isEmpty ? "" : " → \(detail)"))
            if !ok { failures += 1 }
        }

        func makeWorkspace(_ stem: String) -> (directory: URL, recording: URL) {
            let directory = root.appendingPathComponent(stem, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let recording = directory.appendingPathComponent("\(stem).mp4")
            FileManager.default.createFile(atPath: recording.path, contents: Data("recording".utf8))
            return (directory, recording)
        }

        func cleanup(_ directory: URL) {
            try? FileManager.default.removeItem(at: directory)
        }

        func allNames(in directory: URL) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])) ?? [])
                .map { $0.lastPathComponent }
        }

        func stashNames(in directory: URL) -> [String] {
            allNames(in: directory).filter { $0.hasPrefix(".") && $0.contains(".stash-") }
        }

        /// `.md` の先頭から最初のタイムスタンプ見出し (`## HH:MM:SS`) の直前まで
        /// (タイトル・メタデータ・要約節の見出しと箇条書き) の行を返す。
        /// 日本語以外の出力 (en / es / ko / zh-Hans) のヘッダー行に日本語の固定文言が混ざっていないことを確かめるため
        func headerLines(of markdown: String) -> [String] {
            var result: [String] = []
            for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
                let text = String(line)
                if text.hasPrefix("## ") {
                    let rest = text.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    let firstToken = rest.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).first ?? ""
                    if LibraryTranscriptParser.parseClock(firstToken) != nil {
                        break
                    }
                }
                result.append(text)
            }
            return result
        }

        // 見出し・メタデータ行の接頭辞・完全一致で日本語固定文言の混入を検出する。
        // 単純な部分一致 ("要点" など) にしない理由: zh-Hans の "### 核心要点" は
        // 簡体字の「要点」が日本語の新字体と同じ符号点 (U+8981 U+70B9) で部分一致して
        // 誤検知するため。行構造 ("### 要点" の完全一致等) で判定することで、
        // ja 以外の全 4 言語 (en / es / ko / zh-Hans) の要約なし・要約ありの両方で
        // そのまま使える
        let forbiddenJapaneseHeaderPrefixes = ["# 文字起こし", "- 録画日時:", "- セグメント数:"]
        let forbiddenExactJapaneseHeaders = ["## 要約", "### 要点", "### 決定事項", "### アクション"]
        func leakedJapaneseHeaders(in markdown: String) -> [String] {
            let lines = headerLines(of: markdown)
            var leaked: [String] = []
            for prefix in forbiddenJapaneseHeaderPrefixes
            where lines.contains(where: { $0.hasPrefix(prefix) }) {
                leaked.append(prefix)
            }
            for exact in forbiddenExactJapaneseHeaders where lines.contains(exact) {
                leaked.append(exact)
            }
            return leaked
        }

        func makeJob(
            recording: URL,
            template: MeetingTemplate?,
            localeID: String?
        ) -> TranscriptionCoordinator.Job {
            TranscriptionCoordinator.Job(
                recordingURL: recording,
                format: .markdown,
                summaryTemplate: template,
                localeID: localeID,
                recordingDuration: nil)
        }

        // MARK: 1. 純粋関数: Job.localeID → OutputLanguage の対応表

        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "ja-JP") == .ja,
             "localeID \"ja-JP\" → .ja")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "ja") == .ja,
             "localeID \"ja\" → .ja")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "JA-jp") == .ja,
             "localeID \"JA-jp\" → .ja")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "en-US") == .en,
             "localeID \"en-US\" → .en")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "en-GB") == .en,
             "localeID \"en-GB\" → .en")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "ko-KR") == .ko,
             "localeID \"ko-KR\" → .ko")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "es-ES") == .es,
             "localeID \"es-ES\" → .es")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "es-419") == .es,
             "localeID \"es-419\" → .es")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh-Hans") == .zhHans,
             "localeID \"zh-Hans\" → .zhHans")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh-CN") == .zhHans,
             "localeID \"zh-CN\" → .zhHans")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh") == .zhHans,
             "localeID \"zh\" → .zhHans")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "fr-FR") == .en,
             "localeID \"fr-FR\" → .en (対応外フォールバック)")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh-Hant") == .en,
             "localeID \"zh-Hant\" → .en (繁体字は対応外フォールバック)")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh-TW") == .en,
             "localeID \"zh-TW\" → .en (繁体字地域は対応外フォールバック)")
        // nil / "auto" は端末言語に依存するため固定値ではなく、クラッシュせず
        // 有効な OutputLanguage に解決されること (エンジンと同じ値になること) を確認する
        let nilLang = TranscriptionCoordinator.outputLanguage(forLocaleID: nil)
        mark(OutputLanguage.allCases.contains(nilLang) && nilLang == OutputLanguage(localeID: nil),
             "localeID nil はクラッシュせず端末言語へ解決される (\(nilLang))")
        let autoLang = TranscriptionCoordinator.outputLanguage(forLocaleID: "auto")
        mark(OutputLanguage.allCases.contains(autoLang) && autoLang == OutputLanguage(localeID: "auto"),
             "localeID \"auto\" はクラッシュせず端末言語へ解決される (\(autoLang))")
        let blankLang = TranscriptionCoordinator.outputLanguage(forLocaleID: "   ")
        mark(OutputLanguage.allCases.contains(blankLang) && blankLang == OutputLanguage(localeID: "   "),
             "localeID 空白のみはクラッシュせず端末言語へ解決される (\(blankLang))")

        // MARK: 2. 純粋関数: 自動判定の perTrackLocales → OutputLanguage?

        mark(TranscriptionCoordinator.detectedOutputLanguage(from: nil) == nil,
             "detectedOutputLanguage(nil) → nil")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: []) == nil,
             "detectedOutputLanguage([]) → nil")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: [nil, nil]) == nil,
             "detectedOutputLanguage([nil, nil]) → nil")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["en-US"]) == .en,
             "detectedOutputLanguage([\"en-US\"]) → .en")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: [nil, "en-US"]) == .en,
             "detectedOutputLanguage([nil, \"en-US\"]) → .en (先頭の非 nil)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["en-US", "ja-JP"]) == .en,
             "detectedOutputLanguage([\"en-US\", \"ja-JP\"]) → .en (先頭優先)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["ja-JP", "en-US"]) == .ja,
             "detectedOutputLanguage([\"ja-JP\", \"en-US\"]) → .ja (先頭優先)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["ko-KR"]) == .ko,
             "detectedOutputLanguage([\"ko-KR\"]) → .ko")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["es-419"]) == .es,
             "detectedOutputLanguage([\"es-419\"]) → .es")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["zh-Hans"]) == .zhHans,
             "detectedOutputLanguage([\"zh-Hans\"]) → .zhHans")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["fr-FR"]) == .en,
             "detectedOutputLanguage([\"fr-FR\"]) → .en (対応外フォールバック)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["zh-Hant"]) == .en,
             "detectedOutputLanguage([\"zh-Hant\"]) → .en (繁体字は対応外フォールバック)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["", "   ", "auto"]) == nil,
             "detectedOutputLanguage([\"\", \"   \", \"auto\"]) → nil (非具体値は読み飛ばす)")
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["   ", "auto", "en-US"]) == .en,
             "detectedOutputLanguage([\"   \", \"auto\", \"en-US\"]) → .en (先頭の具体値)")

        let enSegments = [
            TranscriptSegment(start: 0, end: 1.0, text: "Let us review the Q4 roadmap.", speaker: nil),
            TranscriptSegment(start: 1.0, end: 2.0, text: "The launch is scheduled for Friday.", speaker: nil),
        ]
        let jaSegments = [
            TranscriptSegment(start: 0, end: 1.0, text: "来週のリリース計画を確認します。", speaker: nil),
            TranscriptSegment(start: 1.0, end: 2.0, text: "金曜日の公開を予定しています。", speaker: nil),
        ]
        let enStubSummary = MeetingSummary(
            points: ["Reviewed the Q4 roadmap"],
            decisions: ["Launch on Friday"],
            actions: ["Prepare the announcement"])
        let jaStubSummary = MeetingSummary(
            points: ["来週のリリース計画を確認した"],
            decisions: ["金曜日に公開する"],
            actions: ["告知文を準備する"])
        let koSegments = [
            TranscriptSegment(start: 0, end: 1.0, text: "다음 주 출시 일정을 확인하겠습니다.", speaker: nil),
            TranscriptSegment(start: 1.0, end: 2.0, text: "금요일 배포를 목표로 진행합니다.", speaker: nil),
        ]
        let esSegments = [
            TranscriptSegment(start: 0, end: 1.0, text: "Revisemos el calendario de lanzamiento de la próxima semana.", speaker: nil),
            TranscriptSegment(start: 1.0, end: 2.0, text: "El lanzamiento está previsto para el viernes.", speaker: nil),
        ]
        let zhHansSegments = [
            TranscriptSegment(start: 0, end: 1.0, text: "我们来确认下周的发布计划。", speaker: nil),
            TranscriptSegment(start: 1.0, end: 2.0, text: "预计在周五正式上线。", speaker: nil),
        ]
        let koStubSummary = MeetingSummary(
            points: ["다음 주 출시 일정을 확인함"],
            decisions: ["금요일에 배포하기로 결정"],
            actions: ["공지 문구를 준비"])
        let zhHansStubSummary = MeetingSummary(
            points: ["确认了下周的发布计划"],
            decisions: ["定于周五上线"],
            actions: ["准备发布公告"])
        let esStubSummary = MeetingSummary(
            points: ["Se revisó el calendario de lanzamiento"],
            decisions: ["Lanzar el viernes"],
            actions: ["Preparar el anuncio"])

        // MARK: 3. summarizeAndWrite (要約なし — 環境非依存で常に実行)

        do {
            let (directory, recording) = makeWorkspace("lang-en-no-summary")
            let coordinator = TranscriptionCoordinator()
            var thrown: Error?
            var sidecarURL: URL?
            do {
                let completion = try await coordinator.summarizeAndWrite(
                    enSegments, job: makeJob(recording: recording, template: nil, localeID: "en-US"))
                sidecarURL = completion.sidecarURL
            } catch {
                thrown = error
            }
            mark(thrown == nil, "en (要約なし) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
            let content = sidecarURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            mark(content.contains("# Transcript") && content.contains("- Recorded:") && content.contains("- Segments:"),
                 "en (要約なし) の .md が英語ヘッダーで書かれる", "content: \(content.prefix(200))")
            let leaked = leakedJapaneseHeaders(in: content)
            mark(leaked.isEmpty, "en (要約なし) のヘッダー行に日本語が無い", "leaked: \(leaked)")
            cleanup(directory)
        }

        do {
            let (directory, recording) = makeWorkspace("lang-ja-no-summary")
            let coordinator = TranscriptionCoordinator()
            var thrown: Error?
            var sidecarURL: URL?
            do {
                let completion = try await coordinator.summarizeAndWrite(
                    jaSegments, job: makeJob(recording: recording, template: nil, localeID: "ja-JP"))
                sidecarURL = completion.sidecarURL
            } catch {
                thrown = error
            }
            mark(thrown == nil, "ja (要約なし) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
            let content = sidecarURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            mark(content.contains("# 文字起こし") && content.contains("- 録画日時:") && content.contains("- セグメント数:"),
                 "ja (要約なし) の .md が従来どおり日本語ヘッダーで書かれる", "content: \(content.prefix(200))")
            cleanup(directory)
        }

        do {
            let (directory, recording) = makeWorkspace("lang-ko-no-summary")
            let coordinator = TranscriptionCoordinator()
            var thrown: Error?
            var sidecarURL: URL?
            do {
                let completion = try await coordinator.summarizeAndWrite(
                    koSegments, job: makeJob(recording: recording, template: nil, localeID: "ko-KR"))
                sidecarURL = completion.sidecarURL
            } catch {
                thrown = error
            }
            mark(thrown == nil, "ko (要約なし) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
            let content = sidecarURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            mark(content.contains("# 녹취록") && content.contains("- 녹화 일시:") && content.contains("- 세그먼트:"),
                 "ko (要約なし) の .md が韓国語ヘッダーで書かれる", "content: \(content.prefix(200))")
            let leaked = leakedJapaneseHeaders(in: content)
            mark(leaked.isEmpty, "ko (要約なし) のヘッダー行に日本語が無い", "leaked: \(leaked)")
            cleanup(directory)
        }

        do {
            let (directory, recording) = makeWorkspace("lang-es-no-summary")
            let coordinator = TranscriptionCoordinator()
            var thrown: Error?
            var sidecarURL: URL?
            do {
                let completion = try await coordinator.summarizeAndWrite(
                    esSegments, job: makeJob(recording: recording, template: nil, localeID: "es-ES"))
                sidecarURL = completion.sidecarURL
            } catch {
                thrown = error
            }
            mark(thrown == nil, "es (要約なし) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
            let content = sidecarURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            mark(content.contains("# Transcripción") && content.contains("- Grabado:") && content.contains("- Segmentos:"),
                 "es (要約なし) の .md がスペイン語ヘッダーで書かれる", "content: \(content.prefix(200))")
            let leaked = leakedJapaneseHeaders(in: content)
            mark(leaked.isEmpty, "es (要約なし) のヘッダー行に日本語が無い", "leaked: \(leaked)")
            cleanup(directory)
        }

        do {
            let (directory, recording) = makeWorkspace("lang-zh-hans-no-summary")
            let coordinator = TranscriptionCoordinator()
            var thrown: Error?
            var sidecarURL: URL?
            do {
                let completion = try await coordinator.summarizeAndWrite(
                    zhHansSegments, job: makeJob(recording: recording, template: nil, localeID: "zh-Hans"))
                sidecarURL = completion.sidecarURL
            } catch {
                thrown = error
            }
            mark(thrown == nil, "zh-Hans (要約なし) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
            let content = sidecarURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            mark(content.contains("# 转录") && content.contains("- 录制时间:") && content.contains("- 片段数:"),
                 "zh-Hans (要約なし) の .md が簡体字中国語ヘッダーで書かれる", "content: \(content.prefix(200))")
            let leaked = leakedJapaneseHeaders(in: content)
            mark(leaked.isEmpty, "zh-Hans (要約なし) のヘッダー行に日本語が無い", "leaked: \(leaked)")
            cleanup(directory)
        }

        // zh-Hans 要約見出し («### 核心要点» «### 决定事项» «### 行动项») と
        // ja 要約見出し («### 要点» «### 決定事項» «### アクション») が混ざらず、
        // かつ leakedJapaneseHeaders が «### 核心要点» を誤検知せず ja だけを検知することを
        // Apple Intelligence の有無に依らず確かめる
        do {
            let zhSummaryMarkdown = TranscriptFormatter.markdown(
                zhHansSegments,
                title: "Weekly",
                recordedAt: Date(timeIntervalSince1970: 1_798_761_601),
                summary: zhHansStubSummary,
                language: .zhHans)
            mark(zhSummaryMarkdown.contains("# 转录") && zhSummaryMarkdown.contains("## 摘要")
                 && zhSummaryMarkdown.contains("### 核心要点")
                 && zhSummaryMarkdown.contains("### 决定事项")
                 && zhSummaryMarkdown.contains("### 行动项"),
                 "zh-Hans (要約あり整形) が簡体字中国語の要約見出しで書かれる",
                 "content: \(zhSummaryMarkdown.prefix(300))")
            let zhLeaked = leakedJapaneseHeaders(in: zhSummaryMarkdown)
            mark(zhLeaked.isEmpty,
                 "zh-Hans の要約見出し («核心要点» «决定事项» «行动项») に日本語見出しが混ざらず誤検知もしない",
                 "leaked: \(zhLeaked)")
            let jaSummaryMarkdown = TranscriptFormatter.markdown(
                jaSegments,
                title: "Weekly",
                recordedAt: Date(timeIntervalSince1970: 1_798_761_601),
                summary: jaStubSummary,
                language: .ja)
            let jaDetected = Set(leakedJapaneseHeaders(in: jaSummaryMarkdown))
            mark(jaDetected.isSuperset(of: ["## 要約", "### 要点", "### 決定事項", "### アクション"]),
                 "leakedJapaneseHeaders が日本語要約見出しを確実に検知する",
                 "detected: \(jaDetected.sorted())")
        }

        // MARK: 4. summarizeAndWrite + 要約スタブ注入 (en / ja / ko / auto 判定上書き)

        let canRunSummaryStep = MeetingSummarizer.unsupportedReason == nil
        if canRunSummaryStep {
            // スタブ (nonisolated async) から受け取った言語と道中の退避内容を運ぶ箱
            final class Observed: @unchecked Sendable {
                var language: OutputLanguage?
                var stashContent: String?
            }

            func readSingleStash(in path: String) -> String? {
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
                    .filter { $0.hasPrefix(".") && $0.contains(".stash-") }
                guard let name = names.first else { return nil }
                let url = URL(fileURLWithPath: path).appendingPathComponent(name)
                return try? String(contentsOf: url, encoding: .utf8)
            }

            // 4a. en の job ("en-US") → 退避・要約ステップ・確定 .md すべて英語
            do {
                let (directory, recording) = makeWorkspace("lang-en-summary")
                let parentPath = directory.path
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    observed.stashContent = readSingleStash(in: parentPath)
                    return enStubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        enSegments,
                        job: makeJob(recording: recording, template: .standard, localeID: "en-US"),
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil, "en (要約あり) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
                mark(completion?.summary != nil && completion?.summaryNote == nil,
                     "en (要約あり) は要約付きで完了する", "completion: \(String(describing: completion))")
                mark(observed.language == .en, "en job では要約ステップへ .en が渡る",
                     "observed: \(String(describing: observed.language))")
                let stash = observed.stashContent ?? ""
                mark(stash.contains("# Transcript") && leakedJapaneseHeaders(in: stash).isEmpty,
                     "en job の退避ファイルも英語ヘッダーで日本語を含まない", "stash: \(stash.prefix(200))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                mark(content.contains("# Transcript") && content.contains("## Summary")
                     && content.contains("### Key points") && content.contains("### Decisions")
                     && content.contains("### Action items"),
                     "en job の .md に # Transcript と ## Summary (各節) が含まれる",
                     "content: \(content.prefix(300))")
                let leaked = leakedJapaneseHeaders(in: content)
                mark(leaked.isEmpty, "en job のヘッダー行に日本語 («文字起こし» «要約» «録画日時» 等) が無い",
                     "leaked: \(leaked)")
                mark(stashNames(in: directory).isEmpty, "en job の完了後に退避が残らない",
                     "remaining: \(stashNames(in: directory))")
                cleanup(directory)
            }

            // 4b. ja の job ("ja-JP") → 従来どおり日本語 (# 文字起こし / ## 要約)
            do {
                let (directory, recording) = makeWorkspace("lang-ja-summary")
                let parentPath = directory.path
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    observed.stashContent = readSingleStash(in: parentPath)
                    return jaStubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        jaSegments,
                        job: makeJob(recording: recording, template: .standard, localeID: "ja-JP"),
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil, "ja (要約あり) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
                mark(completion?.summary != nil && completion?.summaryNote == nil,
                     "ja (要約あり) は要約付きで完了する", "completion: \(String(describing: completion))")
                mark(observed.language == .ja, "ja job では要約ステップへ .ja が渡る",
                     "observed: \(String(describing: observed.language))")
                let stash = observed.stashContent ?? ""
                mark(stash.contains("# 文字起こし"), "ja job の退避ファイルが従来どおり日本語ヘッダー",
                     "stash: \(stash.prefix(200))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                mark(content.contains("# 文字起こし") && content.contains("## 要約")
                     && content.contains("### 要点") && content.contains("### 決定事項")
                     && content.contains("### アクション"),
                     "ja job の .md が従来どおり # 文字起こし / ## 要約 である",
                     "content: \(content.prefix(300))")
                mark(stashNames(in: directory).isEmpty, "ja job の完了後に退避が残らない",
                     "remaining: \(stashNames(in: directory))")
                cleanup(directory)
            }

            // 4c. auto の job に自動判定の language を明示渡ししたとき (execute の経路と同じ):
            //     端末言語に依らず渡された language (.en / .ja) が使われる
            do {
                let (directory, recording) = makeWorkspace("lang-auto-override-en")
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    return enStubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        enSegments,
                        job: makeJob(recording: recording, template: .standard, localeID: "auto"),
                        language: .en,
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil && observed.language == .en,
                     "auto job + 明示 language: .en は要約ステップへ .en を渡す",
                     "thrown: \(String(describing: thrown)), observed: \(String(describing: observed.language))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                mark(content.contains("# Transcript") && content.contains("## Summary")
                     && leakedJapaneseHeaders(in: content).isEmpty,
                     "auto job + 明示 language: .en の .md が英語ヘッダーで日本語を含まない",
                     "content: \(content.prefix(300))")
                cleanup(directory)
            }

            do {
                let (directory, recording) = makeWorkspace("lang-auto-override-ja")
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    return jaStubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        jaSegments,
                        job: makeJob(recording: recording, template: .standard, localeID: "auto"),
                        language: .ja,
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil && observed.language == .ja,
                     "auto job + 明示 language: .ja は要約ステップへ .ja を渡す",
                     "thrown: \(String(describing: thrown)), observed: \(String(describing: observed.language))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                mark(content.contains("# 文字起こし") && content.contains("## 要約"),
                     "auto job + 明示 language: .ja の .md が日本語ヘッダーである",
                     "content: \(content.prefix(300))")
                cleanup(directory)
            }

            // 4d. ko の job ("ko-KR") → 退避・要約ステップ・確定 .md すべて韓国語
            do {
                let (directory, recording) = makeWorkspace("lang-ko-summary")
                let parentPath = directory.path
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    observed.stashContent = readSingleStash(in: parentPath)
                    return koStubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        koSegments,
                        job: makeJob(recording: recording, template: .standard, localeID: "ko-KR"),
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil, "ko (要約あり) の summarizeAndWrite が成功する", "error: \(String(describing: thrown))")
                mark(completion?.summary != nil && completion?.summaryNote == nil,
                     "ko (要約あり) は要約付きで完了する", "completion: \(String(describing: completion))")
                mark(observed.language == .ko, "ko job では要約ステップへ .ko が渡る",
                     "observed: \(String(describing: observed.language))")
                let stash = observed.stashContent ?? ""
                mark(stash.contains("# 녹취록") && stash.contains("- 녹화 일시:") && stash.contains("- 세그먼트:")
                     && leakedJapaneseHeaders(in: stash).isEmpty,
                     "ko job の退避ファイルも韓国語ヘッダーで日本語を含まない", "stash: \(stash.prefix(200))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                mark(content.contains("# 녹취록") && content.contains("- 녹화 일시:") && content.contains("- 세그먼트:")
                     && content.contains("## 요약") && content.contains("### 핵심 요점")
                     && content.contains("### 결정 사항") && content.contains("### 실행 항목"),
                     "ko job の .md に # 녹취록 と ## 요약 (各節) が含まれる",
                     "content: \(content.prefix(300))")
                let leaked = leakedJapaneseHeaders(in: content)
                mark(leaked.isEmpty, "ko job のヘッダー行に日本語 («# 文字起こし» «## 要約» 等) が無い",
                     "leaked: \(leaked)")
                mark(stashNames(in: directory).isEmpty, "ko job の完了後に退避が残らない",
                     "remaining: \(stashNames(in: directory))")
                cleanup(directory)
            }

            // 4e. es / zh-Hans の job — 4d (ko) と同じ検証を表で回す。退避・要約ステップ・
            //     確定 .md のすべてで選択言語が渡ること (要約ステップへ誤った言語を渡す
            //     回帰と、要約付きサイドカーの退避・確定処理の回帰を拾う)
            struct StubCase {
                let name: String
                let language: OutputLanguage
                let localeID: String
                let segments: [TranscriptSegment]
                let summary: MeetingSummary
                let headers: [String]
            }
            let stubCases = [
                StubCase(
                    name: "es", language: .es, localeID: "es-ES", segments: esSegments,
                    summary: esStubSummary,
                    headers: ["# Transcripción", "- Grabado:", "- Segmentos:", "## Resumen",
                              "### Puntos clave", "### Decisiones", "### Acciones"]),
                StubCase(
                    name: "zh-Hans", language: .zhHans, localeID: "zh-Hans", segments: zhHansSegments,
                    summary: zhHansStubSummary,
                    headers: ["# 转录", "- 录制时间:", "- 片段数:", "## 摘要",
                              "### 核心要点", "### 决定事项", "### 行动项"]),
            ]
            for stubCase in stubCases {
                let (directory, recording) = makeWorkspace("lang-\(stubCase.name)-summary")
                let parentPath = directory.path
                let coordinator = TranscriptionCoordinator()
                coordinator.licenseProvider = { LicenseContext(entitlement: .macAppStore) }
                let observed = Observed()
                let stubSummary = stubCase.summary
                let step: TranscriptionCoordinator.SummaryStep = { _, _, _, _, lang, _ in
                    observed.language = lang
                    observed.stashContent = readSingleStash(in: parentPath)
                    return stubSummary
                }
                var completion: TranscriptionCoordinator.Completion?
                var thrown: Error?
                do {
                    completion = try await coordinator.summarizeAndWrite(
                        stubCase.segments,
                        job: makeJob(recording: recording, template: .standard, localeID: stubCase.localeID),
                        summarize: step)
                } catch {
                    thrown = error
                }
                mark(thrown == nil, "\(stubCase.name) (要約あり) の summarizeAndWrite が成功する",
                     "error: \(String(describing: thrown))")
                mark(completion?.summary != nil && completion?.summaryNote == nil,
                     "\(stubCase.name) (要約あり) は要約付きで完了する",
                     "completion: \(String(describing: completion))")
                mark(observed.language == stubCase.language,
                     "\(stubCase.name) job では要約ステップへ \(stubCase.language) が渡る",
                     "observed: \(String(describing: observed.language))")
                let stash = observed.stashContent ?? ""
                mark(stash.contains(stubCase.headers[0]) && leakedJapaneseHeaders(in: stash).isEmpty,
                     "\(stubCase.name) job の退避ファイルも選択言語のヘッダーで日本語を含まない",
                     "stash: \(stash.prefix(200))")
                let content = completion.flatMap { try? String(contentsOf: $0.sidecarURL, encoding: .utf8) } ?? ""
                let missing = stubCase.headers.filter { !content.contains($0) }
                mark(missing.isEmpty, "\(stubCase.name) job の .md に全ヘッダーが含まれる",
                     "missing: \(missing), content: \(content.prefix(300))")
                let leaked = leakedJapaneseHeaders(in: content)
                mark(leaked.isEmpty, "\(stubCase.name) job のヘッダー行に日本語 («# 文字起こし» «## 要約» 等) が無い",
                     "leaked: \(leaked)")
                mark(stashNames(in: directory).isEmpty, "\(stubCase.name) job の完了後に退避が残らない",
                     "remaining: \(stashNames(in: directory))")
                cleanup(directory)
            }
        } else {
            skipped += 1
            print("selftest: output-language[skip] 要約スタブ注入のケース (MeetingSummarizer 非対応環境: \(MeetingSummarizer.unsupportedReason ?? "-"))")
        }

        cleanup(root)
        print("selftest: output-language failures=\(failures) skipped=\(skipped)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
