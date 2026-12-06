import SwiftUI

/// 文字起こし完了画面に出す Pro の価値プレビュー (issue #174)。
///
/// 0.27.0 〜 0.61.0 の Pro アップセルは録画フォーム内のロック行 (summaryLockRow /
/// composerInstructionsLockRow) だけだった。GA4 2026-11 では `pro_upsell_view` は
/// 13〜15 名いるのに `pro_purchase_start` が 0 — «表示はされているが価値が伝わらない»
/// 状態だった。そこで、**無料機能の価値を実感した直後** (文字起こし完了) に、Pro で
/// 何が得られるかの静的な例を出す。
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

    /// 要約の出力イメージ。実データを読まない静的なサンプルで、文言はローカライズ
    /// する (Localizable.xcstrings — en / es / ko / zh-Hans)。サンプルは «例» なので
    /// 日付は «◯月 ◯日» のようなプレースホルダのままにする
    static let summarySampleLines = [
        String(localized: "要点: 今週の進捗と来週の予定を確認"),
        String(localized: "決定事項: リリース日を ◯月 ◯日 に決定"),
        String(localized: "アクション: 仕様書の更新 (担当: A さん)"),
    ]

    /// 質問応答の出力イメージ (例の質問)。summarySampleLines と同じく静的サンプル
    static let questionSample = String(localized: "決定事項は?")

    /// 質問応答の出力イメージ (例の回答)。summarySampleLines と同じく静的サンプル
    static let answerSample = String(localized: "リリース日を ◯月 ◯日 に決定しました")

    /// サンプル内の «質問» / «回答» のラベル (コロンは付けない — 結合はビューで行う)
    static let questionLabel = String(localized: "質問")
    static let answerLabel = String(localized: "回答")
}

/// Pro の価値プレビュー 1 行 (issue #174)。既定は控えめな 1 行で、«例を見る» で
/// 静的なサンプルを開閉する。購入導線は `onOpenPurchase` で親に任せる —
/// 表示位置は «録画後に文字起こし» がオンかどうかで変わるため (ContentView 参照)。
/// 表示可否は親が `ProValuePreview.shouldShow` で判定する (このビューは出すだけ)
struct ProValuePreviewRow: View {
    /// «Pro について» を押したとき (購入導線を開く)
    let onOpenPurchase: () -> Void

    /// サンプルの開閉。行が非表示になると次回は閉じた状態に戻る (@State の既定)
    @State private var showsExample = false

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
                Button("例を見る") {
                    withAnimation {
                        showsExample.toggle()
                    }
                }
                .buttonStyle(.link)
                // 展開中もラベルは同じ «例を見る» のため、開閉状態を補助技術に公開する
                .accessibilityAddTraits(showsExample ? .isSelected : [])
                .font(.caption)
            }
            if showsExample {
                exampleBox
            }
        }
    }

    /// サンプルBOX。«この録画の内容ではありません» を先頭に置く — 静的な例を
    /// 手元の録画の結果と誤認させないため (Pro 機能を無料で使えるわけではない)
    private var exampleBox: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("出力のイメージです (この録画の内容ではありません)")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(ProValuePreview.summarySampleLines.enumerated()),
                    id: \.offset) { _, line in
                Text(verbatim: line)
            }
            // verbatim を使い、結合済みの文字列をローカライズのキーとして扱わせない
            // (ラベルとサンプルはそれぞれ String(localized:) で解決済み)
            Text(verbatim: ProValuePreview.questionLabel + ": " + ProValuePreview.questionSample)
            Text(verbatim: ProValuePreview.answerLabel + ": " + ProValuePreview.answerSample)
            Button("Pro について") {
                onOpenPurchase()
            }
            .buttonStyle(.link)
            .font(.caption)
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
