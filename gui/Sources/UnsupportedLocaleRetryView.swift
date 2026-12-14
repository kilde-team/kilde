import AppKit
import SwiftUI

/// 非対応端末言語による文字起こし失敗の、再試行の導線 (issue #697)。
///
/// «端末の言語設定» のロケールが SpeechTranscriber 非対応で、かつ録音からの言語判定も
/// できなかった失敗 (`TranscriptionCoordinator.Failure.offersLanguageChoice`) は、同じ
/// ジョブをそのまま再実行しても **決定論的に再失敗する** — 端末ロケールは変わらず、
/// 同一音声への判定も決定論的なため (TranscriptionCoordinator.execute のコメント)。
/// 従来の «再試行» はその再実行しかできず、案内文は «設定» を開かせるだけだった。
/// ここでは失敗表示のその場で «言語» を選び、«選んだ言語で再試行» できるようにする。
/// パネル (ContentView.transcriptionStatusView) とライブラリ (LibraryWindow.failureNotice)
/// の両方に出す **共通ビュー** — 2 か所で別々に組むと規則と文言がずれるため。
///
/// どの導線を出すかは純関数 `presentation` で決める (セルフテスト
/// KILDE_GUI_SELFTEST_UNSUPPORTED_LOCALE_RETRY が真理値表を縛る):
/// - 失敗が言語選択を offered し、対応一覧が載っている → «言語» Picker +
///   «選んだ言語で再試行»。**通常の «再試行» は出さない** — 確実に再失敗する導線を
///   二重に置かないため
/// - それ以外 → «再試行» (通常) のみ。通常の失敗は従前どおり。ロード完了後に一覧が空の
///   とき (照会失敗等) も «再試行» のみに倒す — 選べないのに選択を促さないため。
///   **ロード前は何も出さない** (body — «再試行» を一瞬出してから言語選択に差し替わると、
///   確実に再失敗する導線をちらつかせるため)
///
/// 選んだ言語は **設定に保存しない** — この失敗のその場の再試行にだけ使う (issue #697 の
/// スコープ。設定の言語は SettingsPaneView の «言語» Picker が正本)
struct UnsupportedLocaleRetryView: View {
    let failure: TranscriptionCoordinator.Failure
    /// 再試行の投入口。このビューは coordinator の **状態を読まない** (retry を呼ぶ
    /// だけ) ので ObservedObject にしない — 観測しても進捗の publish のたびに再評価
    /// されるだけで、表示は失敗 (親から渡される) と対応一覧 (catalog) だけで決まる
    let transcription: TranscriptionCoordinator

    /// 出す導線の種類
    enum Presentation: Equatable {
        /// «言語» Picker + «選んだ言語で再試行»
        case languageChoice
        /// «再試行» (通常 — 同じジョブの再実行) のみ
        case plainRetry
    }

    /// どの導線を出すか。失敗の種別は `Failure.offersLanguageChoice` (エラーの型由来) で
    /// 判定する — 案内文は見ない。hasEntries は対応一覧が載っているか
    static func presentation(
        failure: TranscriptionCoordinator.Failure, hasEntries: Bool
    ) -> Presentation {
        guard failure.offersLanguageChoice, hasEntries else { return .plainRetry }
        return .languageChoice
    }

    /// 既定で選ぶ言語: **モデル取得済みの最初の項目、無ければ先頭項目**。取得済みを
    /// 優先するのは、未取得の言語だと再試行の前にモデルのダウンロードが入るため —
    /// 失敗から立ち直る導線には一番近い道を選ぶ。一覧は ja-JP / en-US を先頭に出す
    /// (TranscriptionLocaleCatalog) ので、先頭項目は Settings の Picker と同じ並びになる
    static func defaultEntryID(in entries: [TranscriptionLocaleCatalog.Entry]) -> String? {
        (entries.first(where: \.installed) ?? entries.first)?.id
    }

    /// 対応言語の一覧。Settings の «言語» Picker と同じ取り寄せ (issue #486)。失敗表示は
    /// パネルとライブラリのそれぞれに出るので、Settings が持つインスタンスとは別に
    /// このビューが持つ
    @StateObject private var catalog = TranscriptionLocaleCatalog()
    /// 利用者が選んだ言語 (catalog.entries の id)。nil は «未選択» で、既定
    /// (`defaultEntryID`) に解決される
    @State private var pickedID: String?

    private var hasEntries: Bool { !catalog.entries.isEmpty }

    /// «選んだ言語» として投入する id。未選択、または選んだ項目が一覧から消えたとき
    /// (再取得で一覧が変わった等) は既定に解決する — Picker の選択が tag に載っていない
    /// と «何も選ばれていない» 状態で表示が空白になるため、常に一覧内の id を返す
    private var selectedEntryID: String? {
        if let pickedID, catalog.entries.contains(where: { $0.id == pickedID }) {
            return pickedID
        }
        return Self.defaultEntryID(in: catalog.entries)
    }

    /// Picker の選択 Binding。読み出しは常に解決済みの id (上のコメント)
    private var selection: Binding<String> {
        Binding(
            get: { selectedEntryID ?? "" },
            set: { pickedID = $0 })
    }

    var body: some View {
        // onAppear は根に置く — 一覧のロード完了で導線が空表示から «言語» 選択つき
        // へ切り替わるときに、取り寄せをやり直させないため
        VStack(alignment: .leading, spacing: 4) {
            // 一覧のロード前は何も出さない — «再試行» (同じジョブの再実行) を一瞬出してから
            // 言語選択に差し替わると、確実に再失敗する導線をちらつかせることになるため
            if failure.offersLanguageChoice && !catalog.loaded {
                EmptyView()
            } else {
                switch Self.presentation(failure: failure, hasEntries: hasEntries) {
                case .languageChoice:
                    Picker("言語", selection: selection) {
                        ForEach(catalog.entries) { entry in
                            // «未取得» の接尾は連結だと xcstrings を引かない (生文字列は
                            // LocalizedStringKey にならない) ので String(localized:) で案内語
                            // だけをローカライズする (issue #571 — SettingsPaneView の «言語»
                            // Picker と同じ組み方)
                            Text(entry.installed
                                 ? entry.label
                                 : entry.label + " (" + String(localized: "未取得") + ")")
                                .tag(entry.id)
                        }
                    }
                    .pickerStyle(.menu)
                    // ポップアップの本体は .font ではなく controlSize に従うため、周囲の
                    // (.font(.caption) の) 失敗文言とリンクボタンに合わせて小さくする
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("選んだ言語で再試行") {
                        // この導線が出ている = 一覧が載っている = 選択は必ず解決できる。
                        // 解決できないときは投入しない (空のロケールでジョブを実行させない)
                        if let id = selectedEntryID {
                            transcription.retry(failure, localeID: id)
                        }
                    }
                    .buttonStyle(.link)
                case .plainRetry:
                    Button("再試行") { transcription.retry(failure) }
                        .buttonStyle(.link)
                }
            }
        }
        .font(.caption)
        .onAppear { catalog.refresh() }
        // パネル (NSPopover) とライブラリウィンドウは NSHostingController を再利用するため、
        // 閉じて開き直しても onAppear は再発火しない。他所で言語モデルを取得したあとの
        // «未取得» 表示の更新と、初回ロードが空だった場合の再取得を、Settings と同じ
        // «アプリが active に戻ったとき» に済ませる (SettingsPaneView の onReceive と同じ)
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in
            catalog.refresh()
        }
        // 別の失敗 (別の録画) に差し替わったら選択を引き継がない — ライブラリで同じ種別の
        // 失敗を持つ録画 A → B へ切り替わったとき、ビューの同一性が保たれるため
        .onChange(of: failure.id) { _, _ in
            pickedID = nil
            catalog.refresh()
        }
    }
}
