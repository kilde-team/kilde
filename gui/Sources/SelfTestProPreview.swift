import Foundation

/// 文字起こし完了画面の Pro 価値プレビュー行 (ProValuePreview — issue #674 / エピック #174) の
/// 判定規則のセルフテスト (KILDE_GUI_SELFTEST_PRO_PREVIEW=1)。
///
///     KILDE_GUI_SELFTEST_PRO_PREVIEW=1 KildeGUI.app/Contents/MacOS/KildeGUI
///
/// **実録画・実文字起こしを伴わない** (録画のスロットを占有しない —
/// SelfTestResultTranscribe と同じ «規則を合成入力で縛る» 方式)。
/// `ProValuePreview.shouldShow` の 4 入力の真理値を機械的に全列挙 (16 通り) して
/// 期待値 `!isUnlocked && summaryAvailable && hasCompletion && !isBusy` と突き合わせる。
/// あわせて、true になるのが 1 通りだけであること (どの入力を反転させても消える =
/// «Pro 機能を無料で見せる» 状態を作らない) と、サンプル文言が空でないことを確認する。
///
/// 全ケースが通れば終了コード 0、1 件でも外れれば 1 (SelfTestMeeting と同じ合否)。
extension SelfTest {
    @MainActor
    static func reportProValuePreviewRules() -> Never {
        var failures = 0
        func check(_ condition: Bool, _ label: String) {
            let mark = condition ? "ok" : "FAIL"
            print("selftest: pro-preview[\(mark)] \(label)")
            if !condition { failures += 1 }
        }

        // 1) 4 入力の真理値を全列挙 (2^4 = 16 通り)。期待値は規則
        //    «未購入・要約が動く環境・完了あり・実行中でない» の AND をリテラルとして
        //    固定する — 実装の式を変えると落ちる «変更検出器» として働く。規則の意図
        //    (どの入力で出す・出さないか) は 2) と 3) の名前付きチェックが担保する
        let bits = [false, true]
        var shownCases: [String] = []
        for isUnlocked in bits {
            for summaryAvailable in bits {
                for hasCompletion in bits {
                    for isBusy in bits {
                        let actual = ProValuePreview.shouldShow(
                            isUnlocked: isUnlocked, summaryAvailable: summaryAvailable,
                            hasCompletion: hasCompletion, isBusy: isBusy)
                        let expected = !isUnlocked && summaryAvailable
                            && hasCompletion && !isBusy
                        let label = "isUnlocked=\(isUnlocked) summaryAvailable=\(summaryAvailable)"
                            + " hasCompletion=\(hasCompletion) isBusy=\(isBusy)"
                        check(actual == expected, label)
                        if actual { shownCases.append(label) }
                    }
                }
            }
        }

        // 2) true になるのは «未購入・要約が動く・完了あり・待機中» の 1 通りだけ
        check(shownCases.count == 1, "exactly one input combination shows the row")
        check(ProValuePreview.shouldShow(isUnlocked: false, summaryAvailable: true,
                                         hasCompletion: true, isBusy: false),
              "unlocked=false, summary available, completed, idle → shows")

        // 3) そこから 1 つでも反転させたら消える (購入済みで出っぱなしにしない /
        //    要約が動かない環境で勧めない / 完了していないのに出さない / 実行中は出さない)
        check(!ProValuePreview.shouldShow(isUnlocked: true, summaryAvailable: true,
                                          hasCompletion: true, isBusy: false),
              "purchased → hidden")
        check(!ProValuePreview.shouldShow(isUnlocked: false, summaryAvailable: false,
                                          hasCompletion: true, isBusy: false),
              "summary unavailable → hidden")
        check(!ProValuePreview.shouldShow(isUnlocked: false, summaryAvailable: true,
                                          hasCompletion: false, isBusy: false),
              "no completion → hidden")
        check(!ProValuePreview.shouldShow(isUnlocked: false, summaryAvailable: true,
                                          hasCompletion: true, isBusy: true),
              "busy → hidden")

        // 4) サンプル文言。空だと «例を見る» が何も出さないボタンになる
        check(!ProValuePreview.summarySampleLines.isEmpty, "summary sample is not empty")
        check(ProValuePreview.summarySampleLines.count >= 2, "summary sample has 2+ lines")
        check(!ProValuePreview.questionSample.isEmpty, "question sample is not empty")
        check(!ProValuePreview.answerSample.isEmpty, "answer sample is not empty")
        // «質問:» / «回答:» のラベルもローカライズして解決する — 空だと «: 決定事項は?»
        // のようにコロンだけが頭に付く
        check(!ProValuePreview.questionLabel.isEmpty, "question label is not empty")
        check(!ProValuePreview.answerLabel.isEmpty, "answer label is not empty")

        print("selftest: pro-preview failures=\(failures)")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
