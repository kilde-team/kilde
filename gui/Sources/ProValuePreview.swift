import SwiftUI

/// 文字起こし完了画面に出す Pro の価値プレビュー (issue #174)。
///
/// 0.27.0 〜 0.61.0 の Pro アップセルは録画フォーム内のロック行 (summaryLockRow /
/// composerInstructionsLockRow) だけだった。GA4 2026-11 では `pro_upsell_view` は
/// 13〜15 名いるのに `pro_purchase_start` が 0 — «表示はされているが価値が伝わらない»
/// 状態だった。そこで、**無料機能の価値を実感した直後** (文字起こし完了) に、Pro で
/// 何が得られるかの静的な例を出す (0.62.0)。
///
/// 0.68.0 (issue #701): 0.62.0 は «例を見る» を押した人だけが例を見られた。押すまで
/// Pro が何をしてくれるか分からないため、**完了直後から例を開いた状態**で出し、
/// «文字起こしの一部 → 要約 → 質問応答» の順で辿れる実例にした (GA4 2026-12-01〜15 でも
/// `pro_upsell_view` 15 → `pro_purchase_start` 1)。訴求面 (置き場所・購入導線) は
/// 0.62.0 のまま、中身と初期状態だけを変える。
///
/// 確認できるのはここまで、という線引き:
/// - **静的なサンプルだけを出す** — 実データ・実ユーザーの文字起こしは一切読まない。
///   Pro 機能 (要約・質問応答) を無料で開放するものではない
/// - **精度を断言しない** — «出力のイメージ» と明示し、文字起こし・要約の精度を
///   保証する文言は置かない (CLAUDE.md §5 の地雷)
/// - **直接配布版では出ない** — `ProCoordinator.isUnlocked` が常に true のため
///   `shouldShow` が false になる (購入 UI が存在しない既有の条件と同じ)
enum ProValuePreview {
    /// プレビュー行を出すか。
    /// - isUnlocked: 購入済み (ProCoordinator.isUnlocked)
    /// - summaryAvailable: Apple Intelligence 等で要約が動く環境 (録画フォームの
    ///   ロック行と同じ条件 — 動かない環境で «Pro なら要約も» は買わせられない)
    /// - hasCompletion: `transcription.lastCompletion` がある (完了表示の直下に置くため)
    /// - isBusy: `transcription.isBusy` — 完了表示が消えている間は出さない
    static func shouldShow(isUnlocked: Bool, summaryAvailable: Bool,
                           hasCompletion: Bool, isBusy: Bool) -> Bool {
        !isUnlocked && summaryAvailable && hasCompletion && !isBusy
    }

    /// 完了直後に例を開いた状態で出すか。0.62.0 は閉じた状態 («例を見る» を押す必要) だったが、
    /// 押した人にしか例が届かないため true にした (issue #701)。閉じる操作は Row が持つ
    static let showsExampleInitially = true

    /// 実例サンプル。固定テキストで、文言はローカライズする (Localizable.xcstrings —
    /// en / es / ko / zh-Hans)。日付は «◯月 ◯日» のようなプレースホルダのままにする
    struct Sample {
        /// «文字起こしの一部» に見立てる 2 行。要約・質問応答の元になる入力のイメージ
        let transcriptLines: [String]
        /// 要約の出力イメージ (要点・決定事項・アクション)
        let summaryLines: [String]
        /// 質問応答の出力イメージ (質問・回答の組)。2 組 — «別の聞き方でも聞ける» ことを見せるため
        let qaPairs: [(question: String, answer: String)]
    }

    static let sample = Sample(
        transcriptLines: [
            String(localized: "「来週のリリースですが、日を決めたいです」"),
            String(localized: "「では ◯月 ◯日 にしましょう。仕様書は私が更新します」"),
        ],
        summaryLines: [
            String(localized: "要点: 今週の進捗と来週の予定を確認"),
            String(localized: "決定事項: リリース日を ◯月 ◯日 に決定"),
            String(localized: "アクション: 仕様書の更新 (担当: A さん)"),
        ],
        qaPairs: [
            (question: String(localized: "決定事項は?"),
             answer: String(localized: "リリース日を ◯月 ◯日 に決定しました")),
            (question: String(localized: "誰が何をしますか?"),
             answer: String(localized: "A さんが仕様書を更新します")),
        ])

    /// «この録画の内容ではありません» の明示。静的な例を手元の録画の結果と
    /// 誤認させないため (Pro 機能を無料で使えるわけではない)
    static let disclaimer = String(localized: "出力のイメージです (この録画の内容ではありません)")

    /// サンプル内の «質問» / «回答» のラベル (コロンは付けない — 結合はビューで行う)
    static let questionLabel = String(localized: "質問")
    static let answerLabel = String(localized: "回答")

    /// 例の 3 つの区切り (文字起こし → 要約 → 質問応答) の見出し
    static let transcriptHeading = String(localized: "文字起こしの一部")
    static let summaryHeading = String(localized: "要約")
    static let qaHeading = String(localized: "質問応答")

    /// 購入導線の開き方。0.62.0 と同じ 2 経路を型にしたもの (ContentView が使う)。
    /// - revealLockRow: ロック行が画面にあるとき — `kildeProPurchaseReveal` でロック行まで
    ///   スクロールして開く (PANEL_PRO のセルフテストと同じ経路)
    /// - togglePanel: ロック行が無いとき — 固定位置の購入パネルを開閉する
    enum PurchaseRoute: Equatable {
        case revealLockRow, togglePanel
    }

    /// «Pro について» を押したときの導線。
    /// - lockRowOnScreen: «録画後に文字起こし» がオン、文字起こしが使え、録画中でない
    ///   (フォームのロック行が画面にある条件 — ContentView 参照)
    static func purchaseRoute(lockRowOnScreen: Bool) -> PurchaseRoute {
        lockRowOnScreen ? .revealLockRow : .togglePanel
    }
}

/// Pro の価値プレビュー行 (issue #174)。0.68.0 からは既定で例を開いて出す
/// (`ProValuePreview.showsExampleInitially`)。購入導線は `onOpenPurchase` で親に任せる —
/// 表示位置は «録画後に文字起こし» がオンかどうかで変わるため (ContentView 参照)。
/// 表示可否は親が `ProValuePreview.shouldShow` で判定する (このビューは出すだけ)
struct ProValuePreviewRow: View {
    /// «Pro について» を押したとき (購入導線を開く)
    let onOpenPurchase: () -> Void

    /// 例の開閉。行が非表示になると次回は初期状態 (開く) に戻る (@State の既定)
    @State private var showsExample = ProValuePreview.showsExampleInitially

    init(onOpenPurchase: @escaping () -> Void) {
        self.onOpenPurchase = onOpenPurchase
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.secondary)
                Text("Pro なら要約と質問応答も作れます")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(showsExample ? "例を閉じる" : "例を見る") {
                    withAnimation {
                        showsExample.toggle()
                    }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            if showsExample {
                exampleBox
            }
        }
    }

    /// 例の 1 区切り。見出しは太字にして、入力 (文字起こし) と出力 (要約・質問応答) の
    /// 区切りが一目で分かるようにする
    private func section<Content: View>(heading: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: heading)
                .bold()
            content()
        }
    }

    /// サンプルBOX。«この録画の内容ではありません» を先頭に置く — 静的な例を
    /// 手元の録画の結果と誤認させないため (Pro 機能を無料で使えるわけではない)
    private var exampleBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: ProValuePreview.disclaimer)
                .fixedSize(horizontal: false, vertical: true)
            section(heading: ProValuePreview.transcriptHeading) {
                ForEach(Array(ProValuePreview.sample.transcriptLines.enumerated()),
                        id: \.offset) { _, line in
                    Text(verbatim: line)
                }
            }
            section(heading: ProValuePreview.summaryHeading) {
                ForEach(Array(ProValuePreview.sample.summaryLines.enumerated()),
                        id: \.offset) { _, line in
                    Text(verbatim: line)
                }
            }
            section(heading: ProValuePreview.qaHeading) {
                ForEach(Array(ProValuePreview.sample.qaPairs.enumerated()),
                        id: \.offset) { _, pair in
                    // verbatim を使い、結合済みの文字列をローカライズのキーとして扱わせない
                    // (ラベルとサンプルはそれぞれ String(localized:) で解決済み)
                    Text(verbatim: ProValuePreview.questionLabel + ": " + pair.question)
                    Text(verbatim: ProValuePreview.answerLabel + ": " + pair.answer)
                }
            }
            // 0.62.0 ではリンク文字だった。例を見た直後に «次に何を押せばよいか» が
            // 分かるよう、ボタンとして示す (導線・計測は変わらない)
            Button("Pro について") {
                onOpenPurchase()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.caption)
            .padding(.top, 2)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.04)))
    }
}
