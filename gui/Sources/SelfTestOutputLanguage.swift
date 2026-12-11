import Foundation
import KildeCore

/// 文字起こしサイドカー (.md) と要約の出力言語配線のセルフテスト
/// (KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE=1、kilde#681 / kilde-cli-swift#159)。
///
///     KILDE_GUI_SELFTEST_OUTPUT_LANGUAGE=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** — 純粋関数 (`outputLanguage(forLocaleID:)` と
/// `detectedOutputLanguage(from:)`) の対応表と、`TranscriptionCoordinator.summarizeAndWrite`
/// へ要約ステップのスタブ (`SummaryStep`) を注入した en / ja 書き出しを決定的に確かめる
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
        /// 英語出力のヘッダー行に日本語の固定文言が混ざっていないことを確かめるため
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

        let forbiddenJapaneseHeaders = ["文字起こし", "要約", "録画日時", "セグメント数", "要点", "決定事項", "アクション"]
        func leakedJapaneseHeaders(in markdown: String) -> [String] {
            let headers = headerLines(of: markdown).joined(separator: "\n")
            return forbiddenJapaneseHeaders.filter { headers.contains($0) }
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
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "ko-KR") == .en,
             "localeID \"ko-KR\" → .en")
        mark(TranscriptionCoordinator.outputLanguage(forLocaleID: "zh-Hans") == .en,
             "localeID \"zh-Hans\" → .en")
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
        mark(TranscriptionCoordinator.detectedOutputLanguage(from: ["ko-KR"]) == .en,
             "detectedOutputLanguage([\"ko-KR\"]) → .en")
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

        // MARK: 4. summarizeAndWrite + 要約スタブ注入 (en / ja / auto 判定上書き)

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
