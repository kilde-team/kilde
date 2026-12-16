import Foundation
import KildeCore

/// 文字起こし完了行の «コピー・書き出し» 導線 (TranscriptHandoff — issue #706) の
/// 判定規則のセルフテスト (KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF=1)。
///
///     KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** (録画のスロットを占有しない —
/// SelfTestProPreview と同じ «規則を合成入力で縛る» 方式)。
/// `revealTarget` は «録画が今の保存先の直下にあるときだけ» リンク先を返す —
/// ライブラリは保存先の直下しか走査しないため (LibraryStore.scan)、別フォルダの録画では
/// «何も選ばれていない» 状態で開くだけになる。直下 / 別フォルダ / サブフォルダの
/// 3 通りに加えて、表記が揺れても同じ扱いになること (末尾 «/»・symlink — サンドボックスの
/// コンテナ内 Movies が実 ~/Movies への symlink になりうる) を一時ディレクトリで確かめる。
/// あわせて、完了行の説明文言 (固定文字列) がライブラリの書き出し形式
/// (LibraryTranscriptExport.supportedFormats) とずれていないことを確かめる — 形式の
/// 並びが変わったらここが落ちて文言の更新を促す
///
/// 全ケースが通れば終了コード 0、1 件でも外れれば 1 (SelfTestProPreview と同じ合否)。
extension SelfTest {
    @MainActor
    static func reportTranscriptHandoffRules() -> Never {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            let mark = condition ? "ok" : "FAIL"
            print("selftest: transcript-handoff[\(mark)] \(label)")
            if !condition { failures += 1 }
        }

        // 1) 一時ディレクトリに «保存先» (Movies) と «別フォルダ» (Other) を作る。
        //    link は保存先への symlink (コンテナ内 Movies → 実 ~/Movies の形)。判定は
        //    パスの比較だけだが、録画の実体も作っておく — symlink の解決は実在する
        //    経路に対して意味を持つため。exit() は defer を走らせないため、後片付けは
        //    exit の前に明示的に行う (SelfTestLibraryExport と同じ)
        let fileManager = FileManager.default
        let base = fileManager.temporaryDirectory
            .appendingPathComponent("kilde-selftest-transcript-handoff-\(UUID().uuidString)",
                                    isDirectory: true)
        let output = base.appendingPathComponent("Movies", isDirectory: true)
        let other = base.appendingPathComponent("Other", isDirectory: true)
        let subdirectory = output.appendingPathComponent("sub", isDirectory: true)
        let link = base.appendingPathComponent("Movies-link", isDirectory: true)
        do {
            for directory in [output, other, subdirectory] {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try fileManager.createSymbolicLink(at: link, withDestinationURL: output)
        } catch {
            print("selftest: transcript-handoff[FAIL] temp directory setup (\(error))")
            try? fileManager.removeItem(at: base)
            fflush(stdout)
            exit(1)
        }
        let inside = output.appendingPathComponent("kilde-20261217-100000.mov")
        let outside = other.appendingPathComponent("kilde-20261217-100000.mov")
        let nested = subdirectory.appendingPathComponent("kilde-20261217-100000.mov")
        for recording in [inside, outside, nested] {
            fileManager.createFile(atPath: recording.path, contents: Data())
        }

        // 2) 録画が今の保存先の直下にある → その録画を選んだ状態で開ける
        check(TranscriptHandoff.revealTarget(recordingURL: inside, outputDirectory: output) == inside,
              "recording directly in the output directory → revealable")
        // 3) 別フォルダ / サブフォルダ → 出さない (開いても選ばれないため)
        check(TranscriptHandoff.revealTarget(recordingURL: outside, outputDirectory: output) == nil,
              "recording in another directory → nil")
        check(TranscriptHandoff.revealTarget(recordingURL: nested, outputDirectory: output) == nil,
              "recording in a subdirectory → nil (library scans only the top level)")

        // 4) 表記の揺れ。getpwuid 経路の保存先 URL は末尾 «/» を持ち、URL 同士の等価では
        //    別物になる (LibraryView.recordingBelongsToDirectory のコメント)。symlink は
        //    保存先・録画のどちら側に付いても同じ扱いにする
        let trailingSlash = URL(fileURLWithPath: output.path + "/", isDirectory: true)
        check(trailingSlash.absoluteString.hasSuffix("/"),
              "setup: output directory URL ends with a slash")
        check(TranscriptHandoff.revealTarget(recordingURL: inside, outputDirectory: trailingSlash) == inside,
              "output directory with a trailing slash → still revealable")
        check(TranscriptHandoff.revealTarget(recordingURL: inside, outputDirectory: link) == inside,
              "output directory reached through a symlink → still revealable")
        let viaLink = link.appendingPathComponent(inside.lastPathComponent)
        check(TranscriptHandoff.revealTarget(recordingURL: viaLink, outputDirectory: output) == inside.resolvingSymlinksInPath().standardizedFileURL,
              "recording reached through a symlink → still revealable")
        check(TranscriptHandoff.revealTarget(recordingURL: outside, outputDirectory: link) == nil,
              "another directory vs symlinked output directory → nil")

        // 5) 説明文言とライブラリの書き出し形式。文言は固定文字列のため、形式の並びが
        //    txt / srt / vtt から変わったらここが落ちる (文言の更新を促す «変更検出器»)
        check(LibraryTranscriptExport.supportedFormats == [.txt, .srt, .vtt],
              "supported formats are txt, srt, vtt (in menu order)")
        let summary = TranscriptHandoff.formatsSummary
        check(!summary.isEmpty, "formats summary is not empty")
        // 文言中の形式は supportedFormats と同じ並びで現れること (形式追加時に
        // 文言が古いまま通らないよう、対応と順序の両方を縛る)
        let positions = LibraryTranscriptExport.supportedFormats.map { format in
            summary.range(of: "." + format.rawValue)?.lowerBound
        }
        check(positions.allSatisfy { $0 != nil }
              && zip(positions, positions.dropFirst()).allSatisfy { $0! < $1! },
              "formats summary mentions every supported format in menu order")
        // 完了後に消えた (改名・ゴミ箱) 録画は出さない
        let gone = output.appendingPathComponent("gone.m4a")
        check(TranscriptHandoff.revealTarget(recordingURL: gone, outputDirectory: output) == nil,
              "recording that no longer exists -> nil")

        try? fileManager.removeItem(at: base)
        print("selftest: transcript-handoff failures=\(failures)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
