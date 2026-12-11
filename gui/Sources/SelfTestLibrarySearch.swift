import Foundation
import KildeCore

/// 録画ライブラリ (issue #165) の UI 無し検証。
/// 一時ディレクトリに **合成した文字起こしサイドカー 100 件** を書き、
/// «索引構築 + 検索» の実測時間と正しさ (ヒット数・位置・大文字小文字・日本語) を確かめる。
/// issue の受け入れ条件 «100 件の文字起こしから 1 秒以内に検索» をコマンドラインから
/// 証明するためのセルフテスト。実録画を伴わないため、録画のスロット
/// (画面収録・マイクの権限、スピーカー) を占有しない — 並行する録画テストと同時に回せる
///
/// 使い方: `KILDE_GUI_SELFTEST_LIBRARY_SEARCH=1 <GUI>` (AppDelegate.runIfRequested から配線)
@MainActor
enum SelfTestLibrarySearch {

    private static var failures = 0

    /// 合成に使うセグメント数 (検証の見取り図):
    /// - セグメント 0: «Meeting notes for recording I» — «meeting notes» で全 100 件ヒット
    /// - セグメント 3: entry 42 のみ «ユニークキーワード42 …» — 1 件ヒット + 時刻一致の検証
    /// - セグメント 7: entry 0〜19 のみ «予算 discussion …» — 20 件ヒット + 日本語 2-gram
    private static let segmentCount = 10
    private static let entryCount = 100
    private static let secondsPerSegment: TimeInterval = 10

    static func run() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kilde-selftest-library-\(UUID().uuidString)")
        // defer で消さない — run() は必ず exit() で終わるため defer は一度も走らず、
        // 一時ディレクトリが残る (issue #331、SelfTestLibraryExport と同じ流儀)。
        // exit の前に明示的に消す
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            print("selftest: library failed to create temp dir: \(error)")
            try? FileManager.default.removeItem(at: directory)
            exit(1)
        }
        writeSyntheticSidecars(into: directory)

        // 索引構築 (走査 + パース + 2-gram 索引) の実測。LibraryStore.reload と同じ
        // «scan → LibraryIndex» の経路を通す。scan は «ディレクトリが読めない» と
        // «空» を区別する (issue #502 — nil は読めない) が、ここは存在する一時
        // ディレクトリなので nil にならず、nil なら下の件数の検証が落とす
        let buildStart = Date()
        let entries = LibraryStore.scan(directory: directory) ?? []
        let index = LibraryIndex(entries: entries)
        let buildElapsed = -buildStart.timeIntervalSinceNow

        let searchStart = Date()
        let _ = index.search("meeting notes")
        let searchElapsed = -searchStart.timeIntervalSinceNow

        print("selftest: library entries=\(entries.count) build=\(String(format: "%.3f", buildElapsed))s search=\(String(format: "%.3f", searchElapsed))s")

        // 受け入れ条件: 100 件から 1 秒以内。構築と検索を別々に判定する
        check(buildElapsed < 1.0, "索引構築が 1 秒以内 (\(String(format: "%.3f", buildElapsed))s)")
        check(searchElapsed < 1.0, "検索が 1 秒以内 (\(String(format: "%.3f", searchElapsed))s)")
        check(entries.count == entryCount, "録画 100 件を走査できる (実際 \(entries.count) 件)")

        // 新しい順 (recordedAt 降順) であること。合成は timestamp が後の録画ほど新しい
        for pair in zip(entries, entries.dropFirst()) {
            if pair.0.recordedAt < pair.1.recordedAt {
                check(false, "一覧が新しい順 \(pair.0.recordedAt) < \(pair.1.recordedAt)")
                break
            }
        }
        // 既定名 kilde-yyyyMMdd-HHmmss からの日時解析を検証する
        // (解析と合成を同じ DateFormatter 設定で行い、文字列で照合する)。
        // entries[0] は «新しい順» の先頭 = 合成で最も新しい entryCount - 1
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        // entries.first でガードする — 空配列の entries[0] は trap して
        // exit(failures) を通らず、FAIL を出さずにクラッシュする
        if let newest = entries.first {
            check(formatter.string(from: newest.recordedAt) == stamp(forEntry: entryCount - 1),
                  "録画日時が既定名から解析される (\(formatter.string(from: newest.recordedAt)))")
        } else {
            check(false, "録画日時が既定名から解析される (entries が空)")
        }

        // 形式別パース: 5 形式すべてでセグメント 10 件が読め、開始時刻も正しい。
        // 開始時刻の検証をすべての形式に広げる — «ヒットの時刻» 検証が entry 42 (md)
        // の 1 件だけだと、json/srt/vtt/txt パーサの «時刻を経過秒に戻す» 経路の
        // 回帰を見逃す。形式ごとに時刻の書き方が違うため全 entry を見る。
        // **return で抜けない** — 失敗があっても記録して最後の exit(failures) に流す
        // (run() を return すると exit せずイベントループに戻り、プロセスが生き続ける)
        var parseFailures = 0
        var startFailures = 0
        for entry in entries {
            guard let segments = entry.segments, segments.count == segmentCount else {
                parseFailures += 1
                print("selftest: library PARSE \(entry.id.lastPathComponent) segments=\(entry.segments?.count ?? -1)")
                continue
            }
            for (offset, segment) in segments.enumerated()
            where segment.start != TimeInterval(offset) * secondsPerSegment {
                startFailures += 1
                print("selftest: library START \(entry.id.lastPathComponent) seg=\(offset) start=\(segment.start)")
            }
        }
        check(parseFailures == 0, "全形式 (md/json/srt/vtt/txt) のパース (\(parseFailures) 件の失敗)")
        check(startFailures == 0, "全形式のセグメント開始時刻が経過秒 (\(startFailures) 件の不一致)")

        // «予算»: 合成 entry 0〜19 のセグメント 7 だけに書いた日本語。
        // LibrarySearchHit.entryIndex は entries 配列 (新しい順) 上の index なので、
        // 合成の古い順番号は entriesIndex(ofEntry:) で写像して比較する
        let budget = index.search("予算")
        check(budget.count == 20, "«予算» が 20 件ヒット (実際 \(budget.count) 件)")
        check(budget.allSatisfy { (0..<20).contains(entry(of: $0.entryIndex)) },
              "«予算» のヒットが合成 entry 0〜19 (実際 合成 \(Set(budget.map { entry(of: $0.entryIndex) }).sorted()))")
        check(budget.allSatisfy { $0.segmentIndex == 7 },
              "«予算» のヒットがセグメント 7")

        // «ユニークキーワード42»: 合成 entry 42 のセグメント 3 だけ。開始時刻 (3 × 10 秒) も
        // あわせて検証する — «ヒット箇所から該当時刻へ飛ぶ» の元になる値
        let unique = index.search("ユニークキーワード42")
        check(unique.count == 1, "«ユニークキーワード42» が 1 件ヒット (実際 \(unique.count) 件)")
        if let hit = unique.first {
            check(hit.entryIndex == entriesIndex(ofEntry: 42),
                  "«ユニークキーワード42» が合成 entry 42 (実際 合成 \(entry(of: hit.entryIndex)))")
            check(hit.segmentIndex == 3, "«ユニークキーワード42» がセグメント 3 (実際 \(hit.segmentIndex))")
            check(hit.start == 3 * secondsPerSegment,
                  "«ユニークキーワード42» の開始時刻が 30 秒 (実際 \(hit.start))")
        }

        // 大文字小文字の同一視 (lowercased 正規化)
        let notes = index.search("meeting notes")
        check(notes.count == entryCount, "«meeting notes» が全 100 件ヒット (実際 \(notes.count) 件)")
        check(index.search("MEETING NOTES").count == entryCount,
              "«MEETING NOTES» も同数ヒット (大文字小文字を同一視)")

        // 1 文字クエリ (2-gram を作れない → 線形走査フォールバック)
        check(index.search("予").count == 20, "1 文字クエリ «予» が 20 件ヒット")

        // 取りこぼしの無さ (空クエリ・無関係語は 0 件)
        check(index.search("   ").isEmpty, "空白のみは 0 件")
        check(index.search("存在しないキーワード").isEmpty, "無関係語は 0 件")

        // 話者の無い合成サイドカー (100 件) は従来どおり speaker nil (後方互換 — issue #566)
        check(entries.allSatisfy { entry in
            (entry.segments ?? []).allSatisfy { $0.speaker == nil }
        }, "話者の無い合成サイドカーは speaker nil (後方互換)")

        // 話者つき索引 (issue #566): 5 形式での話者復元は **別の臨時ディレクトリ** で
        // 検証する — メインの合成 (100 件) の時間計測と件数検証の前提を壊さないため
        runSpeakerIndexChecks()

        // 多言語ヘッダーの .md (issue #681 / #688): エンジンが language: .en / .es / .ko / .zhHans で
        // 書く見出し («# Transcript» / «## Summary»、«# Transcripción» / «## Resumen»、
        // «# 녹취록» / «## 요약»、«# 转录» / «## 摘要» 等) が時刻なしの見出しとして無視され、
        // セグメント本文だけが正しく復元・検索されることを別ディレクトリで確かめる
        runEnglishMarkdownChecks()
        runAdditionalLocalizedMarkdownChecks()

        try? FileManager.default.removeItem(at: directory)
        print("selftest: library failures=\(failures)")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - 合成データ

    /// 100 件のサイドカーを書く。録画本体 (.mov) は空でも良いが
    /// «録画として認識される» 経路も通すため 0 バイトで作る (データはリポジトリに
    /// 置かず一時ディレクトリ — 検証データ非コミットの契約)
    private static func writeSyntheticSidecars(into directory: URL) {
        for entryIndex in 0..<entryCount {
            let stem = "kilde-\(stamp(forEntry: entryIndex))"
            // 5 形式を配分: md 80 / json 8 / srt 4 / vtt 4 / txt 4。
            // «最近の録画» 同様に録画本体も作る (中身は空でよい)
            let format: String
            switch entryIndex {
            case 0..<80: format = "md"
            case 80..<88: format = "json"
            case 88..<92: format = "srt"
            case 92..<96: format = "vtt"
            default: format = "txt"
            }
            FileManager.default.createFile(
                atPath: directory.appendingPathComponent("\(stem).mov").path, contents: Data())
            FileManager.default.createFile(
                atPath: directory.appendingPathComponent("\(stem).\(format)").path,
                contents: sidecar(format: format, entryIndex: entryIndex).data(using: .utf8))
        }
    }

    /// 録画名の時刻部。合成 entry 0 が最も古い (scan の新しい順ソートでは末尾に来る)。
    /// 100 秒間隔で重複しない
    private static func stamp(forEntry entryIndex: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        // 解析 (LibraryStore.recordedAt) と同じローカルタイムゾーンで合成する —
        // タイムゾーンをまたぐ照合を持ち込まない
        let reference = Date(timeIntervalSince1970: 1_798_761_600) // 2027-01-01T00:00:00Z
        let date = reference.addingTimeInterval(TimeInterval(entryIndex) * 100)
        return formatter.string(from: date)
    }

    /// 合成の entryIndex (古い順) → entries 配列の index (新しい順) の写像。
    /// LibrarySearchHit.entryIndex は entries 配列上の index を指すため、
    /// 期待値は合成の番号で書き、この写像で比較する
    private static func entriesIndex(ofEntry entryIndex: Int) -> Int { entryCount - 1 - entryIndex }

    /// entries 配列の index (新しい順) → 合成の entryIndex (古い順) の逆写像
    private static func entry(of entriesIndex: Int) -> Int { entryCount - 1 - entriesIndex }

    /// entryIndex の録画のセグメント列を形式別に書き出す。TranscriptFormatter の
    /// 出力と同じ形 (サイドカー仕様) にする — 実データとの食い違いを残さないため
    private static func sidecar(format: String, entryIndex: Int) -> String {
        switch format {
        case "md": return markdownSidecar(entryIndex: entryIndex)
        case "json": return jsonSidecar(entryIndex: entryIndex)
        case "srt", "vtt": return timedSidecar(format: format, entryIndex: entryIndex)
        default: return plainSidecar(entryIndex: entryIndex)
        }
    }

    private static func text(entryIndex: Int, segmentIndex: Int) -> String {
        switch segmentIndex {
        case 0:
            return "Meeting notes for recording \(entryIndex)"
        case 3 where entryIndex == 42:
            return "ユニークキーワード42 in this segment"
        case 7 where entryIndex < 20:
            return "予算 discussion for recording \(entryIndex)"
        default:
            return "レコーディング\(entryIndex) のセグメント\(segmentIndex) 検索用のフィラーです"
        }
    }

    /// HH:MM:SS (md / txt の見出し・プレフィックス用)。subsecond を付けると
    /// srt / vtt の cue 形式 (`HH:MM:SS[,|.]mmm`) になる — TranscriptFormatter は
    /// cue を常に小数 3 桁で書くため、合成も同じ形にする
    private static func clock(seconds: TimeInterval, decimal: String = ".", subsecond: Bool = false) -> String {
        let total = Int(seconds)
        let ms = Int(round((seconds - TimeInterval(total)) * 1000))
        return String(format: "%02d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            + (subsecond ? String(format: "%@%03d", decimal, ms) : "")
    }

    private static func markdownSidecar(entryIndex: Int) -> String {
        var lines = [
            "# 文字起こし: kilde-\(stamp(forEntry: entryIndex))",
            "- 録画日時: 2027-01-01",
            "- セグメント数: \(segmentCount)",
            "",
            "## 要約",
            "合成テスト用の要約です",
            "",
        ]
        for segmentIndex in 0..<segmentCount {
            let start = TimeInterval(segmentIndex) * secondsPerSegment
            lines.append("## \(clock(seconds: start))")
            lines.append(text(entryIndex: entryIndex, segmentIndex: segmentIndex))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func jsonSidecar(entryIndex: Int) -> String {
        let segments = (0..<segmentCount).map { segmentIndex -> String in
            let start = TimeInterval(segmentIndex) * secondsPerSegment
            let end = start + secondsPerSegment - 1
            let escaped = text(entryIndex: entryIndex, segmentIndex: segmentIndex)
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "{\"start\": \(String(format: "%.3f", start)), \"end\": \(String(format: "%.3f", end)), \"text\": \"\(escaped)\"}"
        }
        return "[\n" + segments.joined(separator: ",\n") + "\n]\n"
    }

    private static func timedSidecar(format: String, entryIndex: Int) -> String {
        // srt はカンマ小数、vtt はピリオド小数 (TranscriptFormatter と同じ)
        let decimal = format == "srt" ? "," : "."
        var lines: [String] = []
        if format == "vtt" { lines.append("WEBVTT\n") }
        for segmentIndex in 0..<segmentCount {
            let start = TimeInterval(segmentIndex) * secondsPerSegment
            let end = start + secondsPerSegment - 1
            if format == "srt" { lines.append("\(segmentIndex + 1)") }
            lines.append("\(clock(seconds: start, decimal: decimal, subsecond: true)) --> \(clock(seconds: end, decimal: decimal, subsecond: true))")
            lines.append(text(entryIndex: entryIndex, segmentIndex: segmentIndex))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func plainSidecar(entryIndex: Int) -> String {
        (0..<segmentCount).map { segmentIndex -> String in
            let start = TimeInterval(segmentIndex) * secondsPerSegment
            return "[\(clock(seconds: start))] \(text(entryIndex: entryIndex, segmentIndex: segmentIndex))"
        }.joined(separator: "\n") + "\n"
    }

    private static func check(_ condition: Bool, _ label: String) {
        if condition {
            print("selftest: library OK: \(label)")
        } else {
            failures += 1
            print("selftest: library FAIL: \(label)")
        }
    }
    // MARK: - 話者つき索引 (issue #566)

    /// TranscriptFormatter が話者を書きうる 5 形式 (md / json / srt / vtt / txt) の
    /// サイドカーを **話者つきで** 合成して検証する:
    /// - «話者: » 接頭辞 (txt / srt / vtt の本文 1 行目) と «## 時刻 話者» 見出し (md)、
    ///   `"speaker"` キー (json) のどれからも話者を復元する
    /// - 復元した話者は本文から取り除く (エンジンのプロンプト行 «[時刻] 話者: 本文»
    ///   でラベルが 2 重にならないようにするため)
    /// - 話者の無いセグメントは従来どおり nil (後方互換)
    /// 形式ごとに 1 録画 × 3 セグメント (話者 «自分» / «相手» / 話者なし) を合成する。
    /// 実録画を伴わないため録画のスロットは占有しない (run() と同じ位置づけ)
    private static func runSpeakerIndexChecks() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kilde-selftest-library-speaker-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            check(false, "話者つきサイドカーの一時ディレクトリを作成できる: \(error)")
            return
        }
        // 合成の本文。形式の差を吸収して共有する (全形式で同じ 3 セグメント)
        let speakerTexts = ["予算は100万円です", "締め切りは月末です", "話者の無い従来セグメント"]
        let speakerLabels: [String?] = ["自分", "相手", nil]
        // TranscriptFormatter の出力と同じ形 (サイドカー仕様) で合成する —
        // 実データとの食い違いを残さないため (既存の合成と同じ流儀)
        let sidecars: [String: String] = [
            "md": """
            # 文字起こし: kilde-20270101-000001

            - 録画日時: 2027-01-01 00:00:01

            - セグメント数: 3

            ## 00:00:00 自分

            予算は100万円です

            ## 00:00:10 相手

            締め切りは月末です

            ## 00:00:20

            話者の無い従来セグメント
            """,
            "json": """
            [
              {"end": 9, "speaker": "自分", "start": 0, "text": "予算は100万円です"},
              {"end": 19, "speaker": "相手", "start": 10, "text": "締め切りは月末です"},
              {"end": 29, "start": 20, "text": "話者の無い従来セグメント"}
            ]
            """,
            "srt": """
            1
            00:00:00,000 --> 00:00:09,000
            自分: 予算は100万円です

            2
            00:00:10,000 --> 00:00:19,000
            相手: 締め切りは月末です

            3
            00:00:20,000 --> 00:00:29,000
            話者の無い従来セグメント
            """,
            "vtt": """
            WEBVTT

            1
            00:00:00.000 --> 00:00:09.000
            自分: 予算は100万円です

            2
            00:00:10.000 --> 00:00:19.000
            相手: 締め切りは月末です

            3
            00:00:20.000 --> 00:00:29.000
            話者の無い従来セグメント
            """,
            "txt": """
            [00:00:00] 自分: 予算は100万円です
            [00:00:10] 相手: 締め切りは月末です
            [00:00:20] 話者の無い従来セグメント
            """,
        ]
        // 既定名 kilde-yyyyMMdd-HHmmss にしない — scan の新しい順ソートは
        // recordedAt (既定名の解析 or 更新日時) に寄るため。stamp 付きの別名でも
        // «走査とパース» は同じ経路を通る (更新日時で代用される)
        // «kilde-» 接頭辞が無いと走査対象にならない (LibraryStore.scan の
        // «kilde- 接頭辞 + 対応拡張子» の条件。既定名の timestamp は無いので
        // 録画日時は更新日時で代用される — 走査とパースの経路は同じ)
        let stems: [(format: String, stem: String)] = [
            ("md", "kilde-speaker-md"), ("json", "kilde-speaker-json"),
            ("srt", "kilde-speaker-srt"), ("vtt", "kilde-speaker-vtt"),
            ("txt", "kilde-speaker-txt"),
        ]
        for item in stems {
            FileManager.default.createFile(
                atPath: directory.appendingPathComponent("\(item.stem).mov").path, contents: Data())
            FileManager.default.createFile(
                atPath: directory.appendingPathComponent("\(item.stem).\(item.format)").path,
                contents: sidecars[item.format]?.data(using: .utf8))
        }
        // «語: » 接頭辞を含む従来 (話者なし) の本文。語彙外の «注意: » は
        // 話者にしない (cubic レビュー指摘) — 本文全体が残ることを検証する。
        // 文字列を 1 つの定数にまとめるのは、合成と期待値が同じ行から
        // 出ることを保証するため (ズレると検証が通らなくなる)
        let legacyNoticeLine = "[00:00:00] 注意: 予算です"
        FileManager.default.createFile(
            atPath: directory.appendingPathComponent("kilde-legacy-notice.mov").path,
            contents: Data())
        FileManager.default.createFile(
            atPath: directory.appendingPathComponent("kilde-legacy-notice.txt").path,
            contents: (legacyNoticeLine + "\n[00:00:10] 締め切りは月末です\n")
                .data(using: .utf8))
        let entries = LibraryStore.scan(directory: directory) ?? []
        // 従来 (話者なし) の «語: » 接頭辞のサイドカー 1 件も走査対象
        check(entries.count == stems.count + 1,
              "話者つきサイドカー \(stems.count) 形式を走査できる (実際 \(entries.count) 件)")
        // キーは **録画の stem** — entry.id は録画本体 (.mov など) を指し、stem は
        // サイドカーの stem と一致する (TranscriptWriter.sidecarURL の契約)。
        // サイドカーの拡張子をキーにしないのは、txt が 2 件 (話者つき + 従来の
        // «語: » ケースに潰れて形式ごとの照合ができなくなるため (実測)
        let byStem = Dictionary(entries.compactMap { entry -> (String, LibraryEntry)? in
            let stem = entry.id.deletingPathExtension().lastPathComponent
            return (stem, entry)
        }, uniquingKeysWith: { first, _ in first })
        for item in stems {
            guard let entry = byStem[item.stem] else {
                check(false, "話者つき索引 (\(item.format)) が走査で取れる")
                continue
            }
            let segments = entry.segments ?? []
            check(segments.count == speakerTexts.count,
                  "話者つき索引 (\(item.format)) が \(speakerTexts.count) セグメント (実際 \(segments.count) 件)")
            for (offset, segment) in segments.enumerated() where offset < speakerTexts.count {
                check(segment.speaker == speakerLabels[offset],
                      "話者つき索引 (\(item.format) seg \(offset)) の話者を復元する (実際 \(segment.speaker ?? "nil"))")
                check(segment.text == speakerTexts[offset],
                      "話者つき索引 (\(item.format) seg \(offset)) の本文から話者を取り除く (実際 «\(segment.text)»)")
            }
        }
        // 検索: 話者は本文に混ざらないため «本文の語» のヒット数は形式数と
        // 一致し、«話者ラベル» は本文検索に載らない
        // 従来の «語: » 接頭辞は話者にならない — «注意: » を含む行全体が
        // 本文のまま残る (後方互換。cubic レビュー指摘の回帰検証)
        let legacySegments = entries.first {
            $0.id.deletingPathExtension().lastPathComponent == "kilde-legacy-notice"
        }
            .map { $0.segments ?? [] } ?? []
        check(legacySegments.count == 2,
              "«語: » で始まる従来サイドカーが 2 セグメント (実際 \(legacySegments.count) 件)")
        check(legacySegments.first.map { $0.speaker == nil } ?? false,
              "«注意: » の行は話者にしない (実際 \(legacySegments.first?.speaker ?? "nil"))")
        check(legacySegments.first?.text == String(legacyNoticeLine.dropFirst("[00:00:00] ".count)),
              "«注意: » の本文が欠けない (実際 «\(legacySegments.first?.text ?? "")»)")
        check(legacySegments.dropFirst().first?.speaker == nil,
              "2 番目のセグメントも話者 nil (実際 \(legacySegments.dropFirst().first?.speaker ?? "nil"))")

        let speakerIndex = LibraryIndex(entries: entries)
        let budget = speakerIndex.search("予算")
        // 従来サイドカーの «注意: 予算です» も本文に残るためヒットに数える
        check(budget.count == stems.count + 1,
              "話者つき索引で «予算» が \(stems.count) 件ヒット (実際 \(budget.count) 件)")
        check(speakerIndex.search("自分").isEmpty,
              "話者ラベルは本文検索に載らない («自分» は 0 件)")
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 多言語ヘッダーの .md (issue #681 / #688)

    /// 言語別 .md パース・検索検証の入力 1 件
    private struct LocalizedMarkdownCase {
        let label: String
        let language: OutputLanguage
        let stem: String
        let title: String
        let segments: [TranscriptSegment]
        let summary: MeetingSummary
        let expectedHeaders: [String]
        let forbiddenHeaderTokens: [String]
        let summaryTokens: [String]
        let firstBodyQuery: String
        let closingBodyQuery: String
        let forbiddenHeadingQueries: [String]
    }

    /// エンジンが `language: .en` で書き出す Markdown (`# Transcript` / `## Summary` /
    /// `### Key points` / `### Decisions` / `### Action items`) を `LibraryIndex`
    /// (`LibraryTranscriptParser.parseMarkdown`) が読んだとき:
    /// - 英語の要約見出しは時刻が取れないため従来どおり無視される
    /// - セグメントの開始時刻・話者・本文が正しく復元される
    /// - 要約の箇条書きや見出し文言がセグメント本文や検索索引に混ざらない
    /// を **パーサ本体を変えずに** 確認する (kilde#681 / kilde-cli-swift#159)
    private static func runEnglishMarkdownChecks() {
        runLocalizedMarkdownCheck(LocalizedMarkdownCase(
            label: "英語",
            language: .en,
            stem: "kilde-en-summary",
            title: "Weekly Sync",
            segments: [
                TranscriptSegment(
                    start: 0, end: 10,
                    text: "We should finalize the release schedule today.", speaker: "相手"),
                TranscriptSegment(
                    start: 10, end: 20,
                    text: "Agreed, let us target Monday morning.", speaker: "自分"),
                TranscriptSegment(
                    start: 20, end: 30,
                    text: "No speaker label on this closing note.", speaker: nil),
            ],
            summary: MeetingSummary(
                points: ["SummaryPointToken agreed on schedule"],
                decisions: ["SummaryDecisionToken ship on Monday"],
                actions: ["SummaryActionToken draft release notes"]),
            expectedHeaders: [
                "# Transcript", "- Recorded:", "- Segments:",
                "## Summary", "### Key points", "### Decisions", "### Action items",
            ],
            forbiddenHeaderTokens: [
                "## Summary", "### Key points", "### Decisions", "### Action items",
                "# Transcript", "- Recorded:", "- Segments:",
            ],
            summaryTokens: ["SummaryPointToken", "SummaryDecisionToken", "SummaryActionToken"],
            firstBodyQuery: "release schedule",
            closingBodyQuery: "closing note",
            forbiddenHeadingQueries: ["Key points", "Summary", "Transcript"]))
    }

    /// エンジンが `language: .es` / `.ko` / `.zhHans` で書き出す Markdown でも同様に
    /// セグメント復元と本文検索が動き、見出し・要約文言が本文や索引に混ざらないことを
    /// **パーサ本体を変えずに** 確認する (kilde#688 / kilde-cli-swift#161)
    private static func runAdditionalLocalizedMarkdownChecks() {
        let cases: [LocalizedMarkdownCase] = [
            LocalizedMarkdownCase(
                label: "スペイン語",
                language: .es,
                stem: "kilde-es-summary",
                title: "Reunión Semanal",
                segments: [
                    TranscriptSegment(
                        start: 0, end: 10,
                        text: "Debemos cerrar el calendario de lanzamiento hoy.", speaker: "相手"),
                    TranscriptSegment(
                        start: 10, end: 20,
                        text: "De acuerdo, apuntemos al lunes por la mañana.", speaker: "自分"),
                    TranscriptSegment(
                        start: 20, end: 30,
                        text: "Sin etiqueta de hablante en esta nota final.", speaker: nil),
                ],
                summary: MeetingSummary(
                    points: ["EsPointToken acordado sobre fechas"],
                    decisions: ["EsDecisionToken publicar el lunes"],
                    actions: ["EsActionToken redactar notas"]),
                expectedHeaders: [
                    "# Transcripción", "- Grabado:", "- Segmentos:",
                    "## Resumen", "### Puntos clave", "### Decisiones", "### Acciones",
                ],
                forbiddenHeaderTokens: [
                    "## Resumen", "### Puntos clave", "### Decisiones", "### Acciones",
                    "# Transcripción", "- Grabado:", "- Segmentos:",
                ],
                summaryTokens: ["EsPointToken", "EsDecisionToken", "EsActionToken"],
                firstBodyQuery: "calendario de lanzamiento",
                closingBodyQuery: "nota final",
                forbiddenHeadingQueries: ["Puntos clave", "Resumen", "Transcripción"]),
            LocalizedMarkdownCase(
                label: "韓国語",
                language: .ko,
                stem: "kilde-ko-summary",
                title: "주간 회의",
                segments: [
                    TranscriptSegment(
                        start: 0, end: 10,
                        text: "오늘 출시 일정을 확정해야 합니다.", speaker: "相手"),
                    TranscriptSegment(
                        start: 10, end: 20,
                        text: "좋습니다, 월요일 오전으로 맞추죠.", speaker: "自分"),
                    TranscriptSegment(
                        start: 20, end: 30,
                        text: "화자 표기가 없는 마무리 메모입니다.", speaker: nil),
                ],
                summary: MeetingSummary(
                    points: ["KoPointToken 합의 내용"],
                    decisions: ["KoDecisionToken 월요일 배포"],
                    actions: ["KoActionToken 공지 초안 작성"]),
                expectedHeaders: [
                    "# 녹취록", "- 녹화 일시:", "- 세그먼트:",
                    "## 요약", "### 핵심 요점", "### 결정 사항", "### 실행 항목",
                ],
                forbiddenHeaderTokens: [
                    "## 요약", "### 핵심 요점", "### 결정 사항", "### 실행 항목",
                    "# 녹취록", "- 녹화 일시:", "- 세그먼트:",
                ],
                summaryTokens: ["KoPointToken", "KoDecisionToken", "KoActionToken"],
                firstBodyQuery: "출시 일정",
                closingBodyQuery: "마무리 메모",
                forbiddenHeadingQueries: ["핵심 요점", "요약", "녹취록"]),
            LocalizedMarkdownCase(
                label: "簡体字中国語",
                language: .zhHans,
                stem: "kilde-zh-hans-summary",
                title: "每周例会",
                segments: [
                    TranscriptSegment(
                        start: 0, end: 10,
                        text: "今天需要确定版本发布计划。", speaker: "相手"),
                    TranscriptSegment(
                        start: 10, end: 20,
                        text: "同意，目标定在周一上午。", speaker: "自分"),
                    TranscriptSegment(
                        start: 20, end: 30,
                        text: "这条结束备注没有说话人标签。", speaker: nil),
                ],
                summary: MeetingSummary(
                    points: ["ZhPointToken 确认日程"],
                    decisions: ["ZhDecisionToken 周一上线"],
                    actions: ["ZhActionToken 起草发布说明"]),
                expectedHeaders: [
                    "# 转录", "- 录制时间:", "- 片段数:",
                    "## 摘要", "### 核心要点", "### 决定事项", "### 行动项",
                ],
                forbiddenHeaderTokens: [
                    "## 摘要", "### 核心要点", "### 决定事项", "### 行动项",
                    "# 转录", "- 录制时间:", "- 片段数:",
                ],
                summaryTokens: ["ZhPointToken", "ZhDecisionToken", "ZhActionToken"],
                firstBodyQuery: "版本发布计划",
                closingBodyQuery: "结束备注",
                forbiddenHeadingQueries: ["核心要点", "摘要", "转录"]),
        ]
        for spec in cases {
            runLocalizedMarkdownCheck(spec)
        }
    }

    private static func runLocalizedMarkdownCheck(_ spec: LocalizedMarkdownCase) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kilde-selftest-library-\(spec.stem)-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            check(false, "\(spec.label) .md 検証用の一時ディレクトリを作成できる: \(error)")
            return
        }
        let markdown = TranscriptFormatter.markdown(
            spec.segments,
            title: spec.title,
            recordedAt: Date(timeIntervalSince1970: 1_798_761_601),
            summary: spec.summary,
            language: spec.language)
        check(spec.expectedHeaders.allSatisfy { markdown.contains($0) },
              "\(spec.label) .md の合成出力に期待ヘッダーが含まれる")

        FileManager.default.createFile(
            atPath: directory.appendingPathComponent("\(spec.stem).mov").path, contents: Data())
        FileManager.default.createFile(
            atPath: directory.appendingPathComponent("\(spec.stem).md").path,
            contents: Data(markdown.utf8))

        let entries = LibraryStore.scan(directory: directory) ?? []
        check(entries.count == 1, "\(spec.label) .md サイドカー付き録画 1 件を走査できる (実際 \(entries.count) 件)")
        let segments = entries.first?.segments ?? []
        check(segments.count == spec.segments.count,
              "\(spec.label) .md から \(spec.segments.count) セグメントを復元する (実際 \(segments.count) 件)")
        for (offset, expected) in spec.segments.enumerated() where offset < segments.count {
            let actual = segments[offset]
            check(actual.start == expected.start,
                  "\(spec.label) .md seg \(offset) の開始時刻が一致する (実際 \(actual.start))")
            check(actual.speaker == expected.speaker,
                  "\(spec.label) .md seg \(offset) の話者が一致する (実際 \(actual.speaker ?? "nil"))")
            check(actual.text == expected.text,
                  "\(spec.label) .md seg \(offset) の本文が一致する (実際 «\(actual.text)»)")
        }
        let forbiddenSummaryTokens = spec.summaryTokens + spec.forbiddenHeaderTokens
        let leakedTokens = forbiddenSummaryTokens.filter { token in
            segments.contains { $0.text.contains(token) }
        }
        check(leakedTokens.isEmpty,
              "\(spec.label)ヘッダー・要約の箇条書きがセグメント本文に混ざらない (混入: \(leakedTokens))")

        let localizedIndex = LibraryIndex(entries: entries)
        let bodyHit = localizedIndex.search(spec.firstBodyQuery)
        check(bodyHit.count == 1 && bodyHit.first?.segmentIndex == 0 && bodyHit.first?.start == 0,
              "\(spec.label) .md の書き起こし本文が検索できる (ヒット \(bodyHit.count) 件)")
        let closingHit = localizedIndex.search(spec.closingBodyQuery)
        let expectedLastIndex = spec.segments.count - 1
        let expectedLastStart = spec.segments.last?.start ?? 0
        check(closingHit.count == 1 && closingHit.first?.segmentIndex == expectedLastIndex
              && closingHit.first?.start == expectedLastStart,
              "\(spec.label) .md の末尾セグメント (話者なし) が検索できる (ヒット \(closingHit.count) 件)")
        let forbiddenSearchQueries = spec.summaryTokens + spec.forbiddenHeadingQueries
        check(forbiddenSearchQueries.allSatisfy { localizedIndex.search($0).isEmpty },
              "\(spec.label)要約の箇条書き・見出しは本文検索にヒットしない")

        try? FileManager.default.removeItem(at: directory)
    }
}
