import Foundation

/// «この録画を選んだ状態でライブラリを開く» の照合 (issue #708) の UI 無し検証。
/// 保存先が symlink 経由のパスでも、reveal 先の URL が **走査結果の entry.id と
/// 同じ URL** に寄せられること (LibraryView.revealedEntryID) を、一時ディレクトリの
/// 合成録画で確かめる。送り手は 2 経路 — Spotlight の結果 (identifier = 索引時の
/// 絶対パス) と文字起こし完了行の «コピー・書き出し» (TranscriptHandoff.revealTarget)。
/// どちらも AppDelegate.openLibrary(reveal:) → LibraryWindowController.present(reveal:)
/// を通り、選択の照合はこの関数 1 本で行う。
///
/// 一時ディレクトリ (`/var/folders/…`) は OS の symlink (/var → /private/var) を
/// 祖先に持ち、さらに利用者が作る symlink (link → real) の祖先も合成する。
/// 実録画を伴わないため録画のスロット (権限・スピーカー) を占有しない。
///
/// 使い方: `KILDE_GUI_SELFTEST_LIBRARY_REVEAL=1 <GUI>` (SelfTest.runIfRequested から配線)
@MainActor
enum SelfTestLibraryReveal {

    private static var failures = 0

    static func run() {
        let fileManager = FileManager.default
        // temporaryDirectory は /var/folders/… の表記 (OS の symlink 祖先付き)
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("kilde-selftest-reveal-\(UUID().uuidString)")
        let realSub = root.appendingPathComponent("real/sub")
        let link = root.appendingPathComponent("link")
        // 保存先は «symlink を祖先に持つフォルダ» (issue の対象)。symlink そのものを
        // 保存先にすると contentsOfDirectory が ENOTDIR で失敗することがある (実測) ため
        let linkedSub = link.appendingPathComponent("sub")
        // defer で消さない — run() は exit() で終わるため defer は走らない
        // (SelfTestSpotlight と同じ流儀)。exit の前に明示的に消す
        do {
            try fileManager.createDirectory(at: realSub, withIntermediateDirectories: true)
            try fileManager.createSymbolicLink(
                at: link, withDestinationURL: root.appendingPathComponent("real"))
        } catch {
            print("selftest: library-reveal failed to prepare temp dirs: \(error)")
            try? fileManager.removeItem(at: root)
            exit(1)
        }
        let nameA = "kilde-20261218-050000.mov"
        let nameB = "kilde-20261218-060000.mov"
        for name in [nameA, nameB] {
            fileManager.createFile(atPath: realSub.appendingPathComponent(name).path,
                                   contents: Data([0x00]))
        }

        // 走査は保存先の表記ごとに行う (利用者がどちらの表記で保存先を選んだか)
        for (label, directory) in [("symlink 経由の保存先", linkedSub), ("実フォルダの保存先", realSub)] {
            let entryIDs = (LibraryStore.scan(directory: directory) ?? []).map(\.id)
            check(entryIDs.count == 2, "\(label): 合成録画 2 件を走査できる (実際 \(entryIDs.count) 件)")
            guard let scannedA = entryIDs.first(where: { $0.lastPathComponent == nameA }) else {
                check(false, "\(label): 録画 A が一覧にある")
                continue
            }
            print("selftest: library-reveal info \(label): entry.id=\(scannedA.path)")

            // reveal 先として届きうる表記 (送り手の表記)
            let candidates: [(String, URL)] = [
                ("symlink 祖先の表記", linkedSub.appendingPathComponent(nameA)),
                ("/var の表記", realSub.appendingPathComponent(nameA)),
                ("realpath の表記", URL(fileURLWithPath: LibraryView.canonicalPath(
                    realSub.appendingPathComponent(nameA)))),
                ("一覧と同じ表記", scannedA),
            ]
            for (form, pending) in candidates {
                // 旧仕様 (URL の完全一致) の結果は情報として出す — 再現の記録
                print("selftest: library-reveal info \(label) / \(form): exactMatch=\(entryIDs.contains(pending)) pending=\(pending.path)")
                let resolved = LibraryView.revealedEntryID(for: pending, in: entryIDs)
                check(resolved == scannedA,
                      "\(label) / \(form): 一覧の entry.id に寄せて選ばれる (実際 \(resolved?.path ?? "nil"))")
            }

            // 完了行 «コピー・書き出し» の経路: revealTarget の返り値がそのまま
            // 一覧の entry.id に寄せられること (保存先は利用者が選んだ表記)
            let handoff = TranscriptHandoff.revealTarget(
                recordingURL: linkedSub.appendingPathComponent(nameA), outputDirectory: directory)
            check(handoff != nil, "\(label): 完了行の «コピー・書き出し» が出る")
            if let handoff {
                check(LibraryView.revealedEntryID(for: handoff, in: entryIDs) == scannedA,
                      "\(label): 完了行の reveal 先が一覧の entry.id に寄せられる (revealTarget=\(handoff.path))")
            }

            // 取り違えない: 同じフォルダの別録画は別の entry に寄る
            let pendingB = linkedSub.appendingPathComponent(nameB)
            let resolvedB = LibraryView.revealedEntryID(for: pendingB, in: entryIDs)
            check(resolvedB != nil && resolvedB != scannedA && resolvedB?.lastPathComponent == nameB,
                  "\(label): 別の録画 B は B の entry に寄る (実際 \(resolvedB?.path ?? "nil"))")
            // 一覧に無い URL (旧保存先・消えた録画) は nil — 呼び出し側は従来どおり
            // 選択されない状態にする
            let missing = linkedSub.appendingPathComponent("kilde-20000101-000000.mov")
            check(LibraryView.revealedEntryID(for: missing, in: entryIDs) == nil,
                  "\(label): 一覧に無い録画は nil")
            let otherFolder = root.appendingPathComponent("elsewhere/\(nameA)")
            check(LibraryView.revealedEntryID(for: otherFolder, in: entryIDs) == nil,
                  "\(label): 同名でも別フォルダの録画は nil")
        }

        // 空の一覧 (走査前・走査失敗) は nil
        check(LibraryView.revealedEntryID(for: linkedSub.appendingPathComponent(nameA), in: []) == nil,
              "空の一覧では nil")

        try? fileManager.removeItem(at: root)
        print("selftest: library-reveal checks=\(failures == 0 ? "all passed" : "\(failures) failures")")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ condition: Bool, _ label: String) {
        if condition {
            print("selftest: library-reveal OK \(label)")
        } else {
            failures += 1
            print("selftest: library-reveal FAIL \(label)")
        }
    }
}
