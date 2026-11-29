# 定着 KPI の定義と月次ダッシュボード (issue #159)

フェーズ 2 (#161) の出口条件 «月間アクティブ (録画完了) 1,000 人・App Store の
評価 30 件» を測るための定義と手順。**数値の正本は Firebase コンソールと
App Store Connect で、このファイルは定義・手順・月次台帳**。ASC のメタデータ
変更前後の計測台帳は別ファイルの
[appstore/metadata/metrics.md](appstore/metadata/metrics.md) (issue #160)。

## KPI の定義

| # | 指標 | 定義 | 見る場所 | 目標 |
|---|---|---|---|---|
| 1 | 月間録画完了ユーザー数 | 過去 30 日に `recording_complete` を 1 回以上送ったユーザー数 | Firebase コンソール → アナリティクス → イベント → `recording_complete` (ユーザー数) | **1,000** (#161 の出口条件) |
| 2 | 定着率 (録画完了 3 回以上のユーザー率) | ユーザー プロパティ `recordings_bucket` が `3_5` / `6_9` / `10_plus` のユーザーの割合。**分母は `recordings_bucket` が設定されたユーザー全体** (アプリを起動したことがあるユーザー。0 回のユーザーは `0` に入る)。分母は `(not set)` 行を除く値の行合計で数える (分布は «ユーザー × 値» の行 — «計測の限界» 参照。cubic レビュー指摘で明記) | Firebase コンソール → ユーザー プロパティ → `recordings_bucket` の分布 | 未定 — ベースラインを 3 か月取ってから決める |
| 3 | 文字起こし利用率 | 過去 30 日に `transcription_complete` を送ったユーザー数 ÷ 同じ窓で `recording_complete` を送ったユーザー数 | Firebase コンソール → イベントのユーザー数 (両イベント) | 未定 (同上) |
| 4 | App Store の評価数 | MAS 版の評価 (レーティング) の累計件数 | App Store Connect → 分析 (概要の App Store 評価) と「評価とレビュー」(星別の件数) | **30** (#161 の出口条件) |
| 5 | チャネル別の内訳 | `recording_complete` の `channel` パラメータとユーザー プロパティ `distribution_channel` (`mas` / `direct`) の分布 | Firebase コンソール (イベントのパラメータ / ユーザー プロパティ) | 目標なし (参考値) |
| 6 | Pro 転換ファネル (参考) | `pro_upsell_view` → `pro_purchase_start` → `pro_unlocked` の各ユーザー数 (0.27.0 以降。**エピック #174 の出口条件 «有料転換 2%» の正本は ASC の IAP 販売数 ÷ DL** — GA4 側はアプリ内ファネルの相対的な離脱を読むために使う) | Firebase コンソール → イベント (各イベントのユーザー数) | **2%** (#174 の出口条件。判定は ASC 側で) |
| 7 | Pro 機能の利用 (参考) | `summary_complete` を 1 回以上送ったユーザー数 ÷ 同じ窓で `transcription_complete` を送ったユーザー数 (0.27.0 以降。要約は Pro の本体機能で、転換後の価値を測る基礎)。0.28.0 からは第二弾 Pro «フォローアップの下書き» の `followup_complete` ユーザー数も同じ窓で記録する。0.29.0 の第三弾 Pro «カスタム指示» は既存の `summary_*` / `followup_*` に乗る。0.38.0 からは第四弾 Pro «書き起こしの質問応答» の `qa_complete` ユーザー数も同じ窓で記録する。0.39.0 からは第五弾 Pro «ライブラリ横断の質問応答» の `library_qa_complete` ユーザー数も同じ窓で記録する。0.40.0 からは第六弾 Pro «質問応答の連続対話» の `qa_chat_complete` ユーザー数も同じ窓で記録する。0.41.0 からは第七弾 Pro «書き起こしの翻訳» の `translation_complete` ユーザー数も同じ窓で記録する (登録済みディメンションのみの規約 — issue #456。`qa_*` / `library_qa_*` / `qa_chat_*` / `translation_*` のパラメータも `processing_time` と `error_kind` のみ) | Firebase コンソール → イベント (各イベントのユーザー数) | 未定 (指標 3 と同じくベースライン取得後) |

## 送っているイベントとユーザー プロパティ

実装は `gui/Sources/UsageAnalytics.swift`。**セルフテストと Debug 構成では
送らない** (AppDelegate.sendsUsageToFirebase、issue #219)。

- イベント: `app_open`、`recording_complete` (パラメータ: `recording_length`、
  `channel`)、`transcription_start` / `transcription_complete` / `transcription_fail` /
  `transcription_cancel` / `transcription_retry` (パラメータ: `recording_length`、
  `processing_time`、`error_kind`)、`summary_start` / `summary_complete` /
  `summary_fail` / `summary_skip` (0.27.0〜。パラメータは文字起こしと同じ
  `recording_length`・`processing_time`・`error_kind`)、`followup_start` /
  `followup_complete` / `followup_fail` (0.28.0〜。第二弾 Pro «フォローアップの
  下書き› の利用。パラメータは `processing_time`・`error_kind`)、
  `qa_start` / `qa_complete` / `qa_fail` (0.38.0〜。第四弾 Pro «書き起こしの
  質問応答» の利用。パラメータは `followup_*` と同じ `processing_time`・
  `error_kind` — 新しいカスタム ディメンションは不要)、
  `library_qa_start` / `library_qa_complete` / `library_qa_fail` (0.39.0〜。
  第五弾 Pro «ライブラリ横断の質問応答» の利用。パラメータは `qa_*` と同じ
  `processing_time`・`error_kind` — 新しいカスタム ディメンションは不要)、
  `qa_chat_start` / `qa_chat_complete` / `qa_chat_fail` (0.40.0〜。第六弾 Pro
  «質問応答の連続対話» の利用 — **追質問だけ**を数え、初問は `qa_*` /
  `library_qa_*` が数える。両シート (単一録画・ライブラリ横断) 共通のイベント名 —
  «どのシートか» は初問のイベントで分かる。パラメータは `qa_*` と同じ
  `processing_time`・`error_kind`。`qa_chat_fail` の `error_kind` は両シートの
  コード (`qa.*` / `libraryQA.*`) を写像する)、
  `translation_start` / `translation_complete` / `translation_fail` (0.41.0〜。
  第七弾 Pro «書き起こしの翻訳» の利用。パラメータは `qa_*` と同じ
  `processing_time`・`error_kind` — 新しいカスタム ディメンションは不要。
  `translation_fail` の `error_kind` は **`translateErrorKind` の列挙が正本**
  (`license_required` / `empty_transcript` / `unsupported_environment` /
  `cancelled` / `engine_error` / `model_error` — 翻訳には «質問» が無いため
  `qaErrorKind` のうち `empty_question` は発生しない部分集合。語彙そのものは
  登録済みディメンションの `error_kind` に使える値だけ)、
  `pro_upsell_view` /
  `pro_purchase_start` / `pro_purchase_cancel` / `pro_purchase_pending` /
  `pro_purchase_fail` / `pro_unlocked` / `pro_restore_fail` (0.27.0〜。**MAS 版のみ
  発火** — 直接配布版は Pro 無料開放で購入 UI が存在しないため。パラメータは
  `error_kind` のみ)、`transcript_export` / `transcript_copy` (0.32.0〜。
  ライブラリでの文字起こしの持ち出し — «どの形式で書き出されたか» と «コピーの
  単位» を見る。パラメータは `format` (`txt` / `srt` / `vtt`) と `kind`
  (`whole` / `segment`)。**どちらも新しいパラメータのため GA4 のカスタム
  ディメンション登録が必要** — 2026-11-27 に登録済み (下の «実施記録»)。
  **登録は過去のイベントに遡及しない**ため、内訳は登録以降に発生したイベントが
  対象 (下の «計測定義一覧» の «format / kind 内訳の制約»))、
  `spotlight_open` (0.33.0〜。Spotlight の結果からアプリを開いた —
  «Spotlight という入口が使われているか» を見る。**パラメータなし**のため
  カスタム ディメンション登録は不要。どの録画を開いたかは «名前やパスを送らない»
  契約により載せない)、`reminder_export` (0.34.0〜。要約のアクションアイテムを
  リマインダーへ書き出した — «要約をタスク管理に流す導線が使われているか» を
  見る。**パラメータなし**のためカスタム ディメンション登録は不要 (spotlight_open
  と同じ)。項目の文面・件数・どの録画からかは «名前やパスを送らない» と
  «値は列挙に閉じる» の両契約により載せない)
- **Pro / 要約系のパラメータは登録済みディメンション (`error_kind` /
  `recording_length` / `processing_time`) のみを使う** (issue #456) — 新しい
  カスタム定義の登録は不要。`pro_unlocked` は権利の false→true 遷移だけで
  発火し、起動時の初回判定で «既に購入済み» だった場合 (再インストール等) は
  数えない
- ユーザー プロパティ: `distribution_channel` (`mas` / `direct`)、
  `recordings_bucket` (`0` / `1` / `2` / `3_5` / `6_9` / `10_plus` — 端末内で数えた
  累計録画完了回数の区分。`0` は «まだ録っていない» で、起動した全ユーザーが
  分布に入る)

プライバシーの制約 (PRIVACY.md «収集する情報»): 区分値のみで、録画の内容・
ファイル名・保存先・生の秒数・生の回数は送らない。

## 初回セットアップ (Firebase コンソール。1 回だけ)

コンソールでカスタム定義を登録する (**登録しないとパラメータ・プロパティの
値別の内訳がレポートに出ない** — 未登録のまま見られるのは直近 30 分の値だけ)。

1. Firebase コンソール → アナリティクス → カスタム定義
2. ユーザー プロパティとして `distribution_channel` と `recordings_bucket` を登録
3. カスタム ディメンション (イベント スコープ) として `channel`、`recording_length`、
   `processing_time`、`error_kind` を登録
4. 0.32.0 追加分: カスタム ディメンション (イベント スコープ) として `format`
   (`transcript_export` の書き出し形式) と `kind` (`transcript_copy` のコピー単位) を
   登録する。**2026-11-27 に登録済み** (Data API のメタデータで `customEvent:format` /
   `customEvent:kind` を確認 — PR #645。下の «実施記録» の表)。2026-11-05 時点では
   未登録で、コンソール作業は ASC の CSV エクスポートと同じく人間の作業のため
   依頼者に依頼していた (issue #493 の完了報告に記載)。登録の前提条件は下の
   «検知用イベントの経緯» と同じ: GA4 は端末から受信済みのパラメータしか選べない
   ため、0.32.0 の配布ビルドが 1 件以上イベントを送る必要がある。**登録は過去の
   イベントに遡及しない** — 内訳が取れるのは登録以降に発生したイベントだけ
   (下の «計測定義一覧» の «format / kind 内訳の制約»)

### 実施記録 (2026-09-28 〜 09-29 に最初の 6 件、2026-11-27 に `format` / `kind` の 2 件 — 計 8 件)

GA4 プロパティ `555463514` に **8 件すべて登録済み** (最初の 6 件は 2026-09-28 〜 09-29、
`format` / `kind` の 2 件は 2026-11-27 — PR #645):

| 表示名 | スコープ | 対象 | 登録日 |
|---|---|---|---|
| Distribution channel | ユーザー | `distribution_channel` | 2026-09-28 |
| Recordings bucket | ユーザー | `recordings_bucket` | 2026-09-28 |
| Recording length | イベント | `recording_length` | 2026-09-28 |
| Processing time | イベント | `processing_time` | 2026-09-28 |
| Channel | イベント | `channel` | 2026-09-29 |
| Error kind | イベント | `error_kind` | 2026-09-29 |
| (表示名の記録なし — PR #645 に記載が無い) | イベント | `format` (`transcript_export` の書き出し形式) | 2026-11-27 |
| (表示名の記録なし — PR #645 に記載が無い) | イベント | `kind` (`transcript_copy` のコピー単位) | 2026-11-27 |

**検知用イベントの経緯** (同じ作業をするときの注意): `channel` と `error_kind` は
0.8.2 以降の配布ビルドが初送信のため、GA4 の UI は **端末から受信済みの
パラメータしか選べない**。そこで Measurement Protocol で検知用イベント
(`custom_definition_setup`、両パラメータを含む) を送ったが、**2026-09-28 午前の
初回送信は GA4 に届いていなかった** — Firebase MP は未知の `app_instance_id` に
対して 2xx を返した上で黙って破棄する (イベント一覧に現れないことで判明)。
同日夜、インストール済み MAS 版アプリのコンテナから実在の `app_instance_id`
を取得して再送し、リアルタイム レポートで到達を確認。**パラメータがカスタム
定義の選択肢に現れたのは到達から約 19 時間後 (2026-09-29 15 時頃)**。実在の
インスタンス ID を使うため合成データ 1 件は開発者の端末に帰属するが、月次の
数値に影響しない規模。`app_instance_id` はアプリコンテナの
`Application Support/Google/Measurement/com.google.gmp.measurement.plist` の
`/google/measurement/app_instance_id` から取得する (**32 桁 16 進・ハイフン無し**。
`/debug/mp/collect` で形式を検証してから `/mp/collect` へ送ること)。

**API secret `issue159-setup` は 2026-09-29 に削除済み** (2 件の登録確認後)。

Admin API での事前登録は試みたが不可だった — カスタム定義の作成に必要な
OAuth スコープは `analytics.edit` だが、gcloud / OAuth Playground が使う共有
OAuth クライアントはこのスコープについて Google の審査を通っておらず
(401 `disabled_client`)、自分で OAuth クライアントを登録・審査するコストに
見合わない。将来やり直すときは独自クライアントの登録から始めること
(cubic レビュー指摘でスコープ名の誤記 `analytics.admin` を `analytics.edit` に修正)。

## IAP 販売数と DL の月次台帳 (エピック #174 の判定材料)

Pro 転換率 «有料転換 2%» (issue #174 の出口条件) の正本は «ASC の IAP 販売数 ÷ DL»
(指標 6 参照)。その転記先をここに新設した (issue #598、2026-11-19)。
転記手順と #174 出口条件の判定欄を issue #635 (2026-11-24) で整備した。

### 取得方法 (ASC API の Sales Report。手動エクスポート不要)

**App Store Connect API** の Sales Report を使う (`asc-submit` リポジトリの
`asc_submit.auth.make_token` で JWT を作り `salesReports` を呼ぶ):

```
GET https://api.appstoreconnect.apple.com/v1/salesReports
  ?filter[frequency]=DAILY&filter[reportType]=SALES&filter[reportSubType]=SUMMARY
  &filter[vendorNumber]=85006198&filter[reportDate]=YYYY-MM-DD
Accept: application/a-gzip
```

- 日次 TSV (gzip) が返る。**kilde 関連の行だけを抜く**: SKU `kilde-mas` と
  IAP の Product Type Identifier **IA1 / IA1-M / FI1 / FI1-M** (SKU に `kilde.` が付く行のみを
  対象にするため、同じベンダー番号の別アプリの行は混入しない。接尾辞 `-M` は Mac、
  接尾辞無しの `IA1` は iOS — kilde は MAS のみなので現状観測されるのは `IA1-M`。
  `FI1` も Mac の IAP 区分のひとつで、無料/有料を表すものではない — 現状の kilde では
  未観測だが、フィルタに含めて将来の集計漏れを防ぐ。`FI1-M` は `scripts/metrics/fetch_asc_metrics.py` の `SALES_TYPES` に漏れ防止で含まれる区分 — issue #646 の突合で本書をスクリプトに揃えた)。DL 系で観測される区分は **F1 = 無料アプリの DL トランザクション**
  (初回 DL の代理指標)、**F3 = 無料アプリの再 DL トランザクション** (kilde-mas の行で
  実在を確認)、**F7 = 無料アプリのアップデート**。ASC 分析の
  «初回ダウンロード (ユニークデバイス)» とは定義が異なる近似値 — トレンド用
- IAP の行は `Units` (個数) と `Customer Price` / `Developer Proceeds` を持つ。
  **`Developer Proceeds` の通貨は行の `Currency of Proceeds` で読む** (常に USD では
  ない。USD 換算の合計が必要な場合は通貨ごとに分けてから明示的な変換を行う)。
  レポートは **地域ごとに翌日 5am PT まで**
  に配信される (JP はそのあと)。月次の転記は翌月初に «前月の末日分が揃ってから» 行う
  (GA4 月次の手順と同じタイミングでよい)
- 2026-11-19 時点で ASC 分析 (App Analytics) API のレポート生成を
  `analyticsReportRequests` で開始済み — «表示 / ページ閲覧» 系の指標は生成後に
  [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の週次表へ転記する

### 対象 IAP

| Product ID | 種別 | 内容 |
|---|---|---|
| `kilde.pro` | 非消耗型 | kilde.pro (買い切り ¥2,800)。MAS 版のみ。2026-10-28 販売開始 |
| `kilde.tip.small` / `kilde.tip.medium` / `kilde.tip.large` | 消耗型 | 応援チップ (issue #171)。2026-10-20 販売開始 |

### 転記手順 (issue #635、2026-11-24 整備)

1 行を記入するときは次の 4 点を揃える。**取得できた数字だけを書く** — 取得できない
値は «未記入 (ASC 転記待ち)» など理由つきで空欄にし、推測値・無断の換算値を
書かない (metrics-ledger-ops スキル §4 «データなし・判定不可» のルール)。

1. **取得元**: 販売数・売上は **ASC API の Sales Report** (上の «取得方法»。
   SKU 別に `Units` と `Developer Proceeds` を数え、売上は `Currency of Proceeds`
   ごとに分けて記す)。初回 DL は **ASC 分析 («初回ダウンロード») が正本**で、
   CSV エクスポートを要する取得はオーナー作業のため «未記入 (ASC 転記待ち)» と
   明記して先に進める。代理指標の **F1 (Sales Report)** はトレンド読み用の列として
   **継続して記入する** (issue #598 の経緯どおり) — 正本 «初回ダウンロード» を
   取得できた月も F1 列を正本値で差し替えず、**«気づき» に正本値を併記する**
   (F1 で置き換えると分母の定義が月ごとに混ざる。判定欄の分母は常に
   ASC 分析 «初回ダウンロード» で統一 — metrics-ledger-ops スキル §3)
2. **集計窓**: 販売列・初回 DL 列・転換率は **すべて当月 (前月 1 日〜末日) の値**で
   揃える (販売だけを累計にすると転換率の分母と分子の窓がずれる。累計を見たいときは
   «気づき» に併記する)。**時間基準は太平洋時間 (PT)** — Sales Report も ASC 分析の
   レポート日も PT 基準のため、JST で窓を切ると 1 日ずれる (metrics-ledger-ops
   スキル §3)。確定は **翌月初** («前月の末日分が揃ってから»。レポートは地域ごとに
   翌日 5am PT までの配信)
3. **記入日**: 行を書いた日を «記入日» 列に残す (追試できるようにするため —
   metrics-ledger-ops スキル §5)。窓が未確定のうちに書いた行は «暫定» と明記し、
   翌月初の確定時に**同じ行を上書きして**確定する (月ごとに 1 行を保つ)
4. **母数が小さいときの読み方 (pooled 規約)**: 判定に使う初回 DL 母数 (分母の正本は
   ASC 分析 «初回ダウンロード»。正本が «未記入 (ASC 転記待ち)» の間は判定自体が
   未成立) が **100 件未満のうちは、その月の転換率を #174 の判定に使わない**
   (1 件の動きで率が大きく動く)。率そのものは **Pro 販売開始を起点にした
   pooled (累計) 比**を参考値として «気づき» に併記し、判定欄 (下の
   «#174 出口条件の判定欄») は «判定不可» とする。**pooled の窓も «集計窓» と
   同じく PT で切る** — 0.26.0 の公開は 2026-10-27T22:27:41Z (= PT 10-27 の午後) で
   厳密な開始は **PT 10-27** (PT 10-27 の日は公開前の数時間を含む — «気づき» に
   注記する。既録の累計値は issue #598 が PT reportDate の 10-28〜 で数えた実測で、
   次回確定時に開始を PT 10-27 に揃え直す)。母数が **100 件以上**になってから
   当月窓の率で «達成 / 未達成» を判定する (判定の分母は常に ASC 分析
   «初回ダウンロード» — F1 比はトレンド値で判定には使わない)

### 月次台帳

| 月 (当月窓) | 記入日 | kilde.pro 販売 | チップ販売 small / medium / large (計) | 売上 (Developer Proceeds, 通貨別) | 初回 DL (当月) | 転換率 (pro ÷ 初回 DL, 当月) | 気づき |
|---|---|---|---|---|---|---|---|
| 2026-11 | 2026-11-26 (**暫定** — 翌 12 月初に確定上書き。11-19 付の行を同じ行の上書きで更新) | 1 | 0 / 0 / 0 (計 0) | USD 15.29 (kilde.pro 1 件のみ。チップの売上は 0) | 正本 (ASC 分析 «初回ダウンロード»): **未記入 (ASC 転記待ち — CSV エクスポートはオーナー作業)**。代理 F1: 28 件 (PT reportDate 11-01〜24。**11-25 はレポート未配信、11-26〜30 は未到来**) | 3.6% (1/28、F1 代理分母)。**判定不可 — 正本分母 (ASC 分析) が未取得** (母数が 100 未満かどうかは正本値でしか確認できない — F1 の 28 件は代理指標で、判定の母数には使わない («転記手順» 1・4))。pooled 参考: 1/30 = 3.3% (F1 の PT 10-28〜11-24 累計) | **初の有料転換** — kilde.pro が 2026-11-15 (PT) に米国ストアで 1 件 (Customer Price $17.99 / `Currency of Proceeds` USD の $15.29、issue #598 が 11-19 に検知。今回の再取得でも 1 件のまま)。チップは 0 件。出典: ASC API Sales Report (日次 SUMMARY、PT reportDate)、2026-11-26 05:20 JST 取得 (issue #642)。配信済みで F1 = 0 の日 (11-02・11-05・11-06・11-12・11-20) は 0 件として数え、未配信 (11-25 以降) とは区別した。参考: F3 (再 DL 代理) 0 件、F7 (アップデート) 221 件。窓が未確定のため確定値は 12 月初の上書きで揃える。判定欄は下の «#174 出口条件の判定欄» |

**計測の注意**: F1 はトランザクション単位のため «MAS 初回 DL» の真の分母は
ASC 分析側 («初回ダウンロード») で置き換える。GA4 の `pro_unlocked` と突合すると
きは «pro_unlocked は権利の false→true 遷移のみ» (上の «送っているイベント» 参照)
のため、再インストール分が Sales Report の F1 に乗っても pro_unlocked に乗らない
ズレが生じる — 月次の気づきに併記する。

### #174 出口条件の判定欄 («有料転換 2%» — ASC の kilde.pro 販売数 ÷ MAS 初回 DL)

#174 本文の «IAP 販売数» は、この判定では **kilde.pro の販売数**を指す
(チップ `kilde.tip.*` は寄付で Pro 転換ではないため分子に数えない)。
分母は ASC 分析 «初回ダウンロード» (正本 — «転記手順» 1)。
判定は «転記手順» の 4 (pooled 規約) に従い、**母数 ≥ 100 になるまでは
«判定不可» で更新し続ける** — 率が 2% を上回っていても判定としては書かない。

| 判定日 | 判定 | 根拠 (母数と出典) |
|---|---|---|
| 2026-11-24 | **判定不可 (正本分母未取得)** | 判定に使う正本分母 (ASC 分析 «初回ダウンロード») が CSV エクスポートを要するため «未記入 (ASC 転記待ち)» で、率の判定自体が未成立。参考 (判定には使わない — «転記手順» 1・4): 代理指標 F1 は当月 18 件 (2026-11-01〜17 PT reportDate、Sales Report 実測 2026-11-19、issue #598 — 11-18 以降はレポート未配信で暫定)、Pro 販売開始窓の累計 20 件で、いずれも «転記手順» 4 の母数要件 (≥ 100) に届かない 2 桁。次の判定は 2026-12 月初 (11 月分の確定時) に正本分母の取得を合わせて行う |
| (2026-12 月初 — 11 月分の確定時に記入。**対象期間: PT 2026-11-01〜11-30**) | **判定不可 (正本分母未取得)** | **判定の前提** — 分子: kilde.pro の当月 Sales Report (チップは数えない)。分母: ASC 分析 «初回ダウンロード» の当月合計 (**母数 ≥ 100 になってから «達成 / 未達成» を書く**)。**判定不可となる条件**: ① 正本分母が «未記入 (ASC 転記待ち)» (現状どおり — CSV エクスポートはオーナー作業)、② 母数 < 100 (**正本値で確認できた場合に限って適用** — F1 が 100 未満でも正本母数が 100 未満とは言えない)、③ Sales Report が月の全日に配信していない (暫定行の間)。現時点の参考 (判定には使わない — «転記手順» 1・4): kilde.pro 1 件、代理指標 F1 は 28 件 (11-01〜24 PT、2026-11-26 取得。トレンド値で、母数要件 (≥ 100) の充足は正本値で確認する)、当月比 3.6% (1/28)・pooled 3.3% (1/30) はいずれも参考値。器は 0.53.0 (issue #642) で具体化 — 実測値による判定は 2026-12 月初に行う |

## 月次の振り返り手順 (毎月 1 回。月初の第 1 月曜を推奨)

前月分のレポートが確定してから行う (ユーザー プロパティの反映は数時間〜
1 日遅れるため、1 日の朝にやると前月末分が欠ける恐れがある)。
GA4 と台帳の締め全体の順序は下の «月次締めチェックリスト» を参照 (issue #639)。
指標ごとの定義・取得元・集計窓・時間基準は «計測定義一覧 (台帳間突合 — issue #646)»
が正 (GA4 Data API は 2026-11-27 に疎通 — issue #611)。

1. 録画完了ユーザー数と文字起こし利用率 (指標 1・3): GA4 Data API
   (`scripts/metrics/fetch_ga4_metrics.py` — 2026-11-27 に疎通、issue #611) で
   `recording_complete` と `transcription_complete` のユーザー数を取る。Data API が
   使えないときは Firebase コンソール → イベントでユーザー数を読む (コンソール UI の
   既定は過去 30 日 — «気づき» に «コンソール手動読み取り» と窓を明記)。**窓は 2 つ** —
   月次台帳の行には**暦月 (前月 1 日〜末日)**、#161 判定には**過去 30 日** (Data API の
   既定窓)。«計測定義一覧» の規則 1・4
2. ユーザー プロパティ (指標 2・5): 同じ窓で `recordings_bucket` と
   `distribution_channel` の分布を取る。定着率は **`(not set)` 行を除く全値の行合計を
   分母に** `3_5` / `6_9` / `10_plus` の合計の割合として記録する (指標 2。分布は
   «ユーザー × 値» の行 — «計測の限界» 参照。Data API の分布も同じで行合計は
   ユニークではない — «気づき» に totalUsers を併記する)。`distribution_channel` の
   分布 (mas / direct) を記録する (指標 5)
3. Pro ファネル (`pro_upsell_view` / `pro_purchase_start` / `pro_unlocked`) のユーザー数を
   記録する (指標 6。**転換率そのものは ASC の IAP 販売数 ÷ DL が正本** — GA4 は
   アプリ内の離脱点を見る参考値)。Pro 機能の利用 (`summary_complete` と
   `transcription_complete` のユーザー数とその比、0.28.0 以降は `followup_complete` の
   ユーザー数も) も記録する (指標 7。0.38.0 からは `qa_complete`、0.40.0 からは
   `qa_chat_complete`、0.41.0 からは `translation_complete` のユーザー数も)
4. App Store Connect: 評価の累計件数と平均を記録する (指標 4)。あわせて
   ASC API の Sales Report で前月の IAP 販売数と F1 を取得し、下の
   «IAP 販売数と DL の月次台帳» に «転記手順» に従って 1 行追記する
   (issue #598、2026-11-19 から。暫定行がある月は追記ではなく確定上書き)
5. [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の
   ASC 週次台帳が埋まっていれば、その月の初回 DL 合計を台帳の「気づき」に添える
   (#160 の計測と混ぜすぎない — リンクするだけでもよい)。週次判断シート (GA4 欄を含む —
   issue #611) を併せて見るときは «月次締めチェックリスト» の
   «月次振り返りのドライラン» の手順 C で生成する (出力先 `dist/metrics/` — コミットしない)
6. 下の台帳の当月行に記入し (行が既にあれば追記せず更新する)、前月との差分と
   気づきを書く
7. 出口条件から遠ざかっている場合は、対処の issue を起票する
   (施策の候補はロードマップの #157 / #158 など)

## 月次締めチェックリスト (月末〜月初の締め順序 — issue #639、2026-11 月次から運用)

月初の振り返り (上の «月次の振り返り手順»。エピック #161 / #174 の必須確認) の
**前に**、前月分の台帳をこの順序で締める。原則は «取得できた数字だけを書く» —
取得できない項目は理由つきで «未記入 (取得待ち)» / «未取得» と明記して先に
進める (未取得を締めのブロックにしない。下の «未取得項目の扱い (共通規約)»)。

| # | 項目 | 取得元 | 集計窓 | 記入先 | 未取得時の扱い |
|---|---|---|---|---|---|
| 1 | IAP 販売数月次台帳の当月行 (kilde.pro・チップ別・売上・F1) | ASC API の Sales Report (このファイルの «IAP 販売数と DL の月次台帳» → «取得方法»。自動取得可 — レポートは地域ごとに翌日 5am PT まで配信。`fetch_asc_metrics.py sales` を手で走らせるときは «月次振り返りのドライラン» の手順 A を参照 — **鍵は `ASC_KEY_FILE`** (asc-submit の `ASC_KEY_PATH` とは別名)・`--csv` は一時ファイルに付ける) | 当月 1 日〜末日 (PT 基準) | «IAP 販売数と DL の月次台帳» の当月行 (暫定行は翌月初に «転記手順» どおり確定上書き) | «未記入 (Sales Report 未取得)» + 未配信の日付を «気づき» に明記。**レポート配信済みで該当日の行が無い日は 0 件として記入**し、«未配信 / 取得失敗» とは区別する |
| 2 | 初回 DL の正本 (ASC 分析 «初回ダウンロード») | ASC 分析 UI の CSV エクスポート (オーナー作業) | 当月 1 日〜末日 (PT 基準 — «転記手順» 2) | 同台帳 «気づき» に正本値を併記 (**«初回 DL (当月)» 列は F1 を維持** — «転記手順» 1 の «F1 列を正本値で差し替えない» ルール) | «未記入 (ASC 転記待ち)» — この間は #174 の判定自体が未成立 («転記手順» 4) |
| 3 | GA4 月次行 (録画完了ユーザー・定着率・文字起こし利用率・mas/direct の内訳) | GA4 Data API (読み取り用 SA + `scripts/metrics/fetch_ga4_metrics.py` — 2026-11-27 に疎通、issue #611。2026-11-30 時点で main に未マージのため issue #611 の worktree から実行 — PR #645 と同じ経路。鍵の渡し方は «月次振り返りのドライラン» の手順 B)。使えないときは Firebase コンソールの手動読み取り («月次の振り返り手順» 1〜3) | **暦月 (前月 1 日〜末日)** — 窓を «気づき» に明記。あわせて**過去 30 日窓**の値も «気づき» に併記 (#161 の判定はこちら — «計測定義一覧» の規則 1)。日付は GA4 プロパティの時区基準 (**プロパティ時区は未確認** — 同 規則 2) | «月次台帳» の当月行 (暫定行は翌月初に同じ暦月窓で取り直して確定上書き — «2026-11 行の確定上書き手順») | «未取得» + 理由 (取得経路と取得日を明記。2026-11-27 の疎通前は Firebase コンソールの手動読み取りしか無かった — issue #598 / #611 の経緯) |
| 4 | ASC 週次表の当月分 (ユニーク表示・うち検索経由・ページ閲覧・初回 DL・再 DL・CVR) | ASC 分析 UI の CSV エクスポート (オーナー作業。初回 DL・再 DL だけは Sales Report の F1 / F3 で代理記入できる — appstore/metadata/metrics.md «変更 3 後 / 変更 4 後» 表の前例) | 週次 (月〜日。日次行の合計。**窓は PT 基準** — «転記手順» 2 と同じ) | [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の週次表 | «未取得» と理由 (ユニーク系指標は ASC 分析 CSV が正本のため代理は不可) |
| 5 | 評価件数 (累計) | 正本は ASC の «評価とレビュー»・分析 (指標 4 — オーナー作業)。エージェントが取得できる補助値として iTunes Lookup API (id 6812783176、jp / us ほか主要ストア) を併記する (F1 と «初回ダウンロード» の関係と同じ — 正本との突合状況を «気づき» に残す) | 累計 (月初締め時点) | «月次台帳» の «評価数 (累計)» 列 | 正本が取得できない月は «未記入 (ASC 転記待ち)» とし、補助値 (iTunes Lookup) と確認日を «気づき» に併記 |

### 2026-11 分の器の状態 (0.53.0、issue #642 で作成 — 0.54.0、issue #646 で 2026-11-29 時点に更新)

各記入先に 2026-11 行の器は作成済み。記入済みの値はすべて出典つきで、それ以外は
«未記入 (取得待ち)» + 理由で置いてある (推測値は書いていない)。2026-12 月初の締めでは
«未記入» を順に埋めて同じ行を確定上書きする (行を追加しない)。上書きの手順は
«2026-11 行の確定上書き手順 (2026-12 月初)» (未実施 — 0.54.0 では埋めていない)。

| # | 記入先 | 2026-11 行の状態 |
|---|---|---|
| 1 | «IAP 販売数と DL の月次台帳» の 2026-11 行 | **記入済み (暫定)** — kilde.pro 1 件・チップ 0・売上 USD 15.29・F1 28 件 (11-01〜24 PT)。Sales Report は自動取得可のため、未配信の 11-25〜30 が揃い次第確定上書きする |
| 2 | 同 «気づき» の初回 DL 正本 | 未記入 (ASC 転記待ち — CSV エクスポートはオーナー作業) |
| 3 | «月次台帳» の 2026-11 行 (GA4 3 指標・mas / direct) | **記入済み (暫定)** — GA4 Data API (2026-11-27 疎通、issue #611) で 2026-11-27 21:17 JST に取得し、**暦月窓 2026-11-01〜11-25** で記入 (録画完了 24 名。過去 30 日窓 2026-10-28〜11-26 では 28 名 — #161 判定はこちら)。日付は GA4 プロパティの時区基準だが**プロパティ時区は未確認**。format / kind の内訳は «未取得 (確認範囲不足)» — PR #645 の «全期間 0 件» は 2026-09-01〜11-26 の確認で、登録後の 11-27〜11-30 は未確認。確定上書き時に月の全期間 (11-01〜11-30) を確認してから «未取得 (イベント 0 件)» と書く («format / kind 内訳の制約»)。11-26〜30 分は 2026-12 月初に «2026-11 行の確定上書き手順» で同じ暦月窓 (11-01〜11-30) を取り直して上書きする |
| 4 | [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の «2026-11 月次» 週次表 | 初回 DL・再 DL の代理 (F1 / F3) は **記入済み (暫定)**。ユニーク表示・うち検索経由・ユニークページ閲覧・CVR は 未取得 (ASC 分析 CSV が正本 — オーナー作業) |
| 5 | «月次台帳» の «評価数 (累計)» 列 | 正本は 未記入 (ASC 転記待ち)。補助値 0 (iTunes Lookup jp / us、userRatingCount 0、2026-11-30 01:30 JST 再確認 (前回 2026-11-29 04:44)) を記入済み |
| — | «#161 出口条件の判定欄» / «#174 出口条件の判定欄» | 2026-11 月次振り返り用に具体化 (対象期間・母数・判定不可の条件を明記)。**判定は «判定不可» のまま** — 実測値は 2026-12 月初に記入 |

### 締めの順序

1. 翌月初に Sales Report で前月末日分の配信を確認し、IAP 台帳の暫定行を
   «転記手順» に従って確定上書きする
2. GA4 月次行を «月次台帳» の当月行に記入する (**当月行が既にあれば追記せず
   その行を更新** — 台帳は月ごとに 1 行を保つ。«月次の振り返り手順» 1〜3。窓は
   暦月 («計測定義一覧» の規則 1) — 暫定行の上書きは «2026-11 行の確定上書き手順» の
   GA4 月次行と同じ手順)
3. 評価件数を確認して «月次台帳» に記入する (iTunes Lookup の補助値 — 確認日時を
   添える。正本 ASC «評価とレビュー» の取得はオーナー作業 — 取得できたら «気づき» で突合)
4. ASC 週次表のユニーク系指標 (表示・検索経由・ページ閲覧・CVR) は、ASC 分析 UI の CSV で
   揃った分と、App Analytics API の ONGOING リクエスト (2026-11-19 生成開始 — **2026-11-30
   時点で metrics-data の CSV に 11-20 以降の行は無いため、取得可否は未確認**。
   «月次振り返りのドライラン» 表 4) で揃った分を
   埋め、残りは «未取得» を理由つき明記して先に進める (初回 DL・再 DL の列は F1 / F3 で
   代理記入 — 表 4)。IAP 台帳の初回 DL 正本は «未記入 (ASC 転記待ち)» とする
5. 判定欄を更新する (下の «#161 出口条件の判定欄» と
   «IAP 販売数と DL の月次台帳» 内の «#174 出口条件の判定欄») —
   **母数と未取得項目を明記する**
6. 判定が «未達成» なら対処の issue を起票する («月次の振り返り手順» 7 と同じ)

### 月次振り返りのドライラン (2026-11-30、issue #649 — 2026-11 分の実行前最終点検)

2026-12 月初の 2026-11 月次振り返りを前に、«締めの順序» 1〜5 と «2026-11 行の確定上書き手順»
1〜4 を **2026-11-30 01:30 JST 時点の暫定値で最後までなぞった** (実施記録)。目的は
「手順どおりに実行すれば記入・判定できるか」の点検で、**台帳の 2026-11 行の数値は変更して
いない** (確定値の先埋めをしないため。書き換えたのは評価数の補助値の確認日時だけ —
«月次台帳» 2026-11 行と #161 判定欄の 2026-11-30 再確認)。数値はすべてドライラン時点の暫定値。

**手順 (取得に使ったコマンド — 12 月の本番でも同じ)**:

- **手順 A — Sales Report («締めの順序» 1、手順 1・3)**: `scripts/metrics/fetch_asc_metrics.py sales`
  を kilde の main から実行する。**ASC API キーの環境変数名は `ASC_KEY_FILE` / `ASC_KEY_ID` /
  `ASC_ISSUER`** (asc-submit が読む `ASC_KEY_PATH` とは **ファイルの変数名が違う** —
  docs/RELEASE.md §7 の `export ASC_KEY_PATH=…` だけでは «--key-b64 か --key-file の
  どちらかは必須です» で落ちる。ドライランで確認)。`--csv` は追記先なので **metrics-data
  ブランチの CSV には付けず一時ファイル** (`/tmp/…`) にする (あの CSV は metrics workflow
  の管理物 — 手で追記すると重複する。既存分は `git fetch origin metrics-data && git show
  FETCH_HEAD:data/metrics/sales-daily.csv` で読む)。日次は 1 日ずつではなく `--from-date` /
  `--to-date` の範囲で取得できる。**未配信の日は «レポート未配信 — スキップ» と出て
  追記されない** (0 件とは区別される — 表 1 の規則どおり)

  ```sh
  export ASC_KEY_FILE=<Admin キーの .p8 パス> ASC_KEY_ID=<Key ID> ASC_ISSUER=<Issuer>
  python3 scripts/metrics/fetch_asc_metrics.py sales --vendor-number 85006198 \
    --skus kilde-mas,kilde.pro,kilde.tip.small,kilde.tip.medium,kilde.tip.large \
    --from-date 2026-11-01 --to-date 2026-11-30 --csv /tmp/kilde-sales-2026-11.csv
  ```

- **手順 B — GA4 («締めの順序» 2、手順 2)**: `scripts/metrics/fetch_ga4_metrics.py` は **main に
  未マージ** (issue #611) のため、**#611 がマージされるまでは** issue #611 の worktree
  (`git worktree add ../kilde-611 …` で作った、リポジトリの兄弟ディレクトリ — 以下 `<worktree>`) から
  実行する (マージ後は main の `scripts/metrics/` から同じ引数で実行できる)。鍵は読み取り用 SA `ga4-reader@eyechecker-e092c.iam.gserviceaccount.com` の JSON を
  base64 で `GA4_SA_KEY_B64` へ渡す (この Mac では `~/.config/gcloud/ga4-reader-eyechecker.json`
  — eyechecker の計測で作った同じ SA。**鍵の中身はログ・PR に出さない**)。暦月窓は
  `--start-date` / `--end-date` を明示する (既定は 30 日窓)。30 日窓は引数なしで取得できる
  (end = 実行日の前日)

  ```sh
  cd <worktree>          # issue #611 の worktree (リポジトリの兄弟ディレクトリ)
  export GA4_SA_KEY_B64=$(base64 < ~/.config/gcloud/ga4-reader-eyechecker.json)
  python3 scripts/metrics/fetch_ga4_metrics.py --start-date 2026-11-01 --end-date 2026-11-30 --output /tmp/kilde-ga4-cal.json
  python3 scripts/metrics/fetch_ga4_metrics.py --output /tmp/kilde-ga4-30d.json      # 既定 = 過去 30 日
  ```

- **手順 C — 週次判断シート (GA4 欄を含む — issue #611 の «週次判断シート»)**: 同じく
  issue #611 の worktree から `scripts/metrics/gen_weekly_sheet.py` で生成する。入力は
  metrics-data ブランチの CSV 2 つ (Sales Report / App Analytics)、手順 B の 30 日窓 JSON、
  GitHub Releases の JSON。**出力先は worktree 内の `dist/metrics/` (gitignore 対象 — 台帳に
  転記するまでの作業ファイルで、コミットしない)**。手順 B・C は #611 がマージされるまでの
  限定した手順 («2026-11 分の器の状態» の表 3 も同じ)。`--as-of` には **締め対象の最終週の日曜**を渡す (既定は当日。月曜に実行すると «今週» が
  未了の週になり ASC 欄が «—» になる — ドライランでは 2026-11-30 (月) を渡して
  «今週» = 11-30〜12-06 が空になった。12-07 (月) に締めるなら `--as-of 2026-12-06`)。生成物は «事実と前週比まで» で判断は書かれない («週次判断シート» の規約)

  ```sh
  (cd <kilde> && git fetch -q origin metrics-data && \
     git show FETCH_HEAD:data/metrics/sales-daily.csv > /tmp/kilde-sales-daily.csv && \
     git show FETCH_HEAD:data/metrics/app_store_discovery_and_engagement_detailed.csv > /tmp/kilde-analytics.csv)
  gh api repos/kilde-team/kilde/releases --paginate > /tmp/kilde-releases.json
  cd <worktree> && mkdir -p dist/metrics && python3 scripts/metrics/gen_weekly_sheet.py --as-of 2026-12-06 \
    --sales-csv /tmp/kilde-sales-daily.csv --analytics-csv /tmp/kilde-analytics.csv \
    --ga4-json /tmp/kilde-ga4-30d.json --releases-json /tmp/kilde-releases.json \
    --output dist/metrics/weekly-sheet-2026-12-06.md   # <kilde> = kilde の作業コピー。出力は worktree 内
  ```

**ドライランの結果 (2026-11-30 01:30 JST 時点の暫定値 — 台帳には未記入)**:

| «締めの順序» | 手順 | 結果 | 詰まり / 是正 |
|---|---|---|---|
| 1 | IAP 台帳 (Sales Report PT 11-01〜11-29) | kilde.pro 1 / チップ 0 / F1 31 (11-01〜14 の 11 + 11-15〜28 の 20) / F3 0 / F7 215。**11-29 はレポート未配信** (12-01 の配信を待つ — 本番では 11-30 分も) | なし — 手順 A で全日取得できた |
| 2 | GA4 月次行 (暦月窓 11-01〜11-28) | 録画完了 26 / 文字起こし 8 (31%) / 定着率 16/86 = 19% (3_5 8・6_9 3・10_plus 5 ÷ (not set) 除く 86) / mas 33・direct 4 / app_open 43 / pro_upsell_view 14・purchase_start 0・unlocked 0 / Pro 機能は summary_complete 1、followup_complete 0・qa_complete 0・library_qa_complete 0・qa_chat_complete 0・translation_complete 0。30 日窓 (10-31〜11-29) は同値 | なし — 11-29・30 分は本番で埋まる |
| 3 | 評価件数 (iTunes Lookup jp / us) | userRatingCount 0 / averageUserRating 0 / userRatingCountForCurrentVersion 0。正本 (ASC) は «未記入 (ASC 転記待ち)» のまま → #161 は «判定不可 (正本未取得)» | なし — 補助値の確認日を更新したのみ |
| 4 | ASC 週次表のユニーク系 (App Analytics API の CSV) | metrics-data の CSV は **2026-11-17 の 1 日分のみ** (19 行)。11-20 以降の «ユニーク表示» は API からも取れていない状態 | **詰まり (オーナー / 別 issue)** — «2026-11 月次» 表の注記に観測状態を追記した (appstore/metadata/metrics.md)。確定時は «未取得 (API の行なし)» と理由を明記して先に進める |
| 5 | #161 / #174 判定欄 | #161: MAU 26 (30 日窓) は記入可能だが評価数の正本が未取得 → «判定不可 (正本未取得)»。#174: 正本分母が未取得 → «判定不可 (正本分母未取得)» | なし — 器のまま埋められることを確認 |

**週次判断シートの生成実走**: `gen_weekly_sheet.py --as-of 2026-11-30` で生成できた (終了コード 0)。
GA4 欄 (② 活性化の app_open 43 / recording_complete 26 / transcription_complete 8、③ 継続の
bucket 分布、④ Pro ファネル 14 / 0 / 0、⑤ #161 の 26) に **実データが入った**。ASC 欄は
«今週» が 11-30〜12-06 (未了) のため «—»、前週の F1 は 9。**スクリプト側の既知のズレは
0.54.0 (issue #646) の «計測定義一覧» の «注意点 (d)» のまま** (定着率 «2 以上» / #174 の分母が
F1・閾値 «数百件» / 変更 4 の比較終了日 11-23 / «1 ユーザー 1 行» の記述) — 本版では scripts に
触れていない。#611 のマージ時に本一覧へ揃える

**見つけた不足と是正 (docs 側のみ)**: ① 表 1・表 3 に **鍵の環境変数名と worktree・鍵の
置き場所** が書かれていなかった (手順 A・B を追記)。② **週次判断シートの生成手順と出力先**
が docs/metrics.md の月次手順から参照できなかった (手順 C を追記し、«月次の振り返り手順» 5 から
参照)。③ «2026-11 月次» 表の «2026-11-20 以降は API で取得できる» は CSV の実状とずれて
いるため観測状態を追記した。**残る詰まり (docs では解消できないもの)**:
(a) ASC 分析 UI の CSV エクスポート (11-02〜11-19 のユニーク系、«初回ダウンロード» の正本、
評価数の正本) はオーナー作業のまま。未取得でも «判定不可» と理由を書いて締めは完了できる
(«未取得項目の扱い» どおり)。(b) GA4 プロパティの時区は未確認のまま («計測定義一覧» 規則 2)。
(c) App Analytics API の CSV が 11-17 の 1 日分しか無い原因は未特定 — 原因の調査と scripts の
修正は issue #649 の記録を参照し、別 issue で扱う

### 未取得項目の扱い (共通規約)

- 未取得は «未記入 (取得待ち)» / «未取得» と**理由つき**で書く (何が・なぜ
  取得できないか — «オーナー作業待ち» / «レポート未配信» / «権限待ち» を
  区別する)
- 推測値・無断の換算値を書かない (metrics-ledger-ops スキル §4
  «データなし・判定不可» のルール)
- **判定に使う項目** (判定欄に必要な母数・分子) が未取得のうちは、判定欄に
  «達成 / 未達成» と書かない — «判定不可 (母数未取得)» とする (判定欄に
  関係しない指標 — ASC 週次表のユニーク系や mas/direct の内訳など — の
  未取得で判定を不可にしない)
- 母数 < 100 の率は pooled (累計) 比を参考値として併記し、当月窓の率での
  判定は «判定不可» («転記手順» 4 の既存規約。#161 の MAU 判定でも母数を
  明記する)

### #161 出口条件の判定欄 («録画完了MAU 1,000・評価 30 件» — 2026-11 月次振り返り用)

2 条件の内訳: «録画完了MAU 1,000» は指標 1 (過去 30 日の `recording_complete`
ユーザー数。GA4 Data API による自動取得は 2026-11-27 に疎通済み (issue #611)。使えない
ときは Firebase コンソールの手動読み取り)、«評価 30 件» は指標 4 (MAS 版の評価の
累計件数。正本は ASC — オーナー作業。エージェントは iTunes Lookup で主要ストアの
補助値を取得できる)。0.52.0 で雛形を作り、**0.53.0 (issue #642) で 2026-11 月次
振り返り用に具体化した。実測値による判定は 2026-12 月初の振り返りで記入する**。

**対象期間と記入の前提 (2026-11 月次)**:

- **判定日**: 2026-12 月初 (11 月分の確定時。「月次の振り返り手順」の推奨どおり
  月初の第 1 月曜 = 2026-12-07 までに行う)
- **録画完了MAU**: 指標 1 の **«過去 30 日» 窓** (判定日の前日までの 30 日 — Data API の
  既定窓、または判定日のコンソール表示)。«月次台帳» の 2026-11 行は暦月窓
  (2026-11-01〜11-30) の値で、30 日窓の値は «気づき» に併記する (判定は 30 日窓で —
  «計測定義一覧» の規則 1)
- **評価数**: 累計 (月初締め時点)。正本は ASC «評価とレビュー»・分析
- **判定に必要な母数**: MAU そのもの (目標値 1,000 との直接比較) と 評価数の
  正本 (累計 30 件との直接比較)

| 判定日 | 録画完了MAU (母数) | 評価数 (累計) | 判定 | 根拠 (未取得項目と理由) |
|---|---|---|---|---|
| (2026-12 月初 — 11 月分の確定時に記入) | 未記入 (2026-12 月初の確定時に記入 — GA4 Data API は 2026-11-27 疎通完了。暫定値として過去 30 日窓 (2026-10-28〜11-26) で 28 名を «月次台帳» の 2026-11 行に記入済み) | 未記入 (ASC 転記待ち)。補助値: iTunes Lookup (id 6812783176) jp / us とも userRatingCount 0 (averageUserRating 0 — 評価 0 件時の返り値、userRatingCountForCurrentVersion 0)、2026-11-30 01:30 JST 再確認 (前回 2026-11-29 04:44) | **判定不可 (母数未取得・正本未取得)** | 録画完了 MAU は暫定値 (28 名) を取得済みだが、確定判定は対象期間の確定後に行う。評価数の正本は未取得 («未取得項目の扱い (共通規約)» — 判定に使う項目が未取得のうちは «達成 / 未達成» を書かない)。補助値の履歴: 2026-10-03 集計で主要 10 ストア 0 件 (2026-10 行)、2026-11-19 / 11-26 / 11-29 は jp / us のみ確認 (いずれも 0) |

**判定不可となる条件 (2026-11 月次)**:

- «録画完了MAU 1,000»: MAU が未記入のうちは判定不可 (母数そのものが目標値のため、
  代理値で読み替えない — GA4 イベントは MAS 版 GUI と直接配布版 GUI のみを数え、
  Sales Report の DL 数とは対応しない)
- «評価 30 件»: 正本 (ASC «評価とレビュー») が未記入で iTunes Lookup の補助値しか
  ない月は «未達成» ではなく «判定不可 (正本未取得)» とする (補助値は **ストアを
  絞った不完全な値** — 全ストアの合計ではない)。正本が取得できたら «気づき» で
  補助値と突合する
- 両条件の進捗は 1 行で読める形を保つ — 未取得がある条件は «判定不可» と明記し、
  «未達成» と «判定不可» を混ぜない

## 計測定義一覧 (台帳間突合 — issue #646)

2026-11-27 に GA4 Data API が疎通し (issue #611)、PR #645 で «月次台帳» の 2026-11 行に
暫定値が記入されたあとの状態で、指標ごとの**定義・取得元・集計窓・時間基準・記入位置・
未取得時の扱い**を 4 つの台帳で突合した (2026-11-29、issue #646)。ズレは docs 側で
是正し、是正した内容と未是正の注意点を «突合結果» 列にまとめた。**台帳の数値は
変えていない** (是正は定義・窓・取得元の記述だけ。評価数の補助値は同じ 0 を
2026-11-30 再確認 (0 のまま) に更新。#161 / #174 判定欄は «判定不可» のまま)。

**台帳の案内** (表中の略号):

- **(a) GA4 月次台帳** — 本書 «KPI の定義» と «月次台帳»。取得元は GA4 Data API
  (`scripts/metrics/fetch_ga4_metrics.py` — issue #611。2026-11-29 時点で main に
  未マージのため、issue #611 の worktree から実行 — PR #645 と同じ経路) または
  Firebase コンソールの手動読み取り
- **(b) ASC 週次表** — [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の
  «計測する指標» と各週次表 («変更 N 後» / «2026-11 月次»)
- **(c) IAP 月次台帳** — 本書 «IAP 販売数と DL の月次台帳» («転記手順» と
  «#174 出口条件の判定欄» を含む)
- **(d) 週次判断シート** — issue #611 の «週次判断シート» (`scripts/metrics/gen_weekly_sheet.py`
  が ASC の CSV (metrics-data ブランチ)・GitHub Releases・GA4 スナップショットから生成)。
  **2026-11-29 時点で未マージ** (同 issue の worktree にのみ存在) のため、本書では
  読み取り専用で参照した。シート側のズレは «注意点 (d)» として記録するだけに留め、
  #611 のマージ時に本一覧の定義へ揃える

**窓と時間基準の規則** (表の «規則 N» はこの番号):

1. **月次台帳の行 = 暦月窓** (前月 1 日〜末日)。窓は必ずその行の «気づき» に明記する。
   **#161 の «録画完了MAU» 判定 = 過去 30 日窓** (判定日の前日までの 30 日) — 月次台帳の
   «気づき» に 30 日窓の値を併記し、判定にはそちらを使う。指標 1〜3 の定義にある
   «過去 30 日» は判定側の窓。2026-10 行は初回計上で 30 日窓 (2026-09-03〜10-02、
   2026-10-03 集計) のため、暦月窓の 2026-11 行とは窓が違う — 月間比較には使わない
2. **GA4 の日付はプロパティの時区基準**。Data API の日付は GA4 プロパティに設定された
   タイムゾーンで切られる。PR #645 の «2026-11-01〜11-25» がどの時区の日付かは本
   リポジトリに記録が無い — **要確認 (プロパティ時区未確認)**。推測で書かない。
   オーナーが GA4 の管理画面 (プロパティ設定のタイムゾーン) で確認できたら本項の
   «未確認» を置き換える。Sales Report / ASC 分析 (PT) とは基準が違うため、日付を
   突合するときは同じ基準ではないことに注意する
3. **ASC 系 (Sales Report / ASC 分析) は PT 基準**。週次窓は月〜日 (PT)。**(b) も (d) も
   同じ月〜日** ((d) の `week_bounds` は ISO 週 — 月曜始まり。(d) の «今週» は基準日を
   含む週なので未了になりうる)。(d) の入力 CSV の日付は、sales-daily.csv が PT
   reportDate (`fetch_asc_metrics.py sales`)、App Analytics 系がインスタンスの
   processingDate — 後者が PT のレポート日と一致することは metrics.yml の実装コメント
   («App Analytics のレポート日は太平洋時間基準») と同じ前提で、検証の記録は無い。
   **11-01 (日) は [appstore/metadata/metrics.md](appstore/metadata/metrics.md) の
   «2026-11 月次» 表に計上しない** (前の «変更 3 後 / 変更 4 後» 表の
   2026-10-26〜11-01 の週に含まれる — 二重計上の防止)、**11-30 (月) は 1 日分だけを
   当月に計上する** (週の残り 12-01〜12-06 は 12 月分の表へ) — 同表の注記のまま (変更していない)
4. **(d) の GA4 欄は 30 日窓** (`fetch_ga4_metrics.py` の `compute_window`: end = 実行日の
   前日、start = end − 29 日)。ASC 欄は週次 (月〜日)。**月次台帳 (暦月) とは窓が
   違う** — 同じ指標でも (a) と (d) で値は一致しない (2026-11 行: 暦月窓 24 名 /
   30 日窓 28 名)
5. **公開日時と補助値の確認日時は JST で記録** (iTunes Lookup の currentVersionReleaseDate
   は UTC — JST に換算して (b) の «反映日» に書く。評価数の補助値には確認日時を添える)

| 指標 | 定義 | 取得元 | 集計窓 | 時間基準 | 記入位置 | 未取得時の扱い | 突合結果 |
|---|---|---|---|---|---|---|---|
| 1. 録画完了ユーザー数 (指標 1・#161 «録画完了MAU 1,000») | `recording_complete` を 1 回以上送ったユーザー数 (GA4 `totalUsers`、eventName = `recording_complete`) | GA4 Data API (`fetch_ga4_metrics.py` の `users.recording_complete`)。使えないときは Firebase コンソール → アナリティクス → イベント (ユーザー数) | (a) 月次台帳行 = **暦月** (前月 1 日〜末日)。(a) #161 判定 = **過去 30 日**。(d) = 過去 30 日 (ga4-snapshot.json) | GA4 プロパティの時区 (**未確認** — 規則 2) | (a) «月次台帳» の «録画完了ユーザー» 列 (暦月値) と «気づき» (窓・30 日窓の値)、«#161 出口条件の判定欄» の «録画完了MAU» (30 日窓の値)。(d) ② 活性化・⑤ 出口条件 | «未取得» + 理由。#161 は «判定不可 (母数未取得)» | **是正済み** — 定義 («過去 30 日») と 2026-11 行の値 (暦月 11-01〜11-25 の 24 名) で窓が違い、どちらがどちらか読み取れない状態だった。規則 1 を新設し、列見出しを «(30 日)» から «(窓は «気づき» 記載)» に変えた。30 日窓 (2026-10-28〜11-26) は 28 名 (PR #645 の記録のまま)。(d) は 30 日窓で #161 判定と一致 (月次台帳行とは一致しない — 規則 4) |
| 2. 定着率 (指標 2) | `recordings_bucket` が `3_5` / `6_9` / `10_plus` の割合。分母は **`(not set)` 行を除く値の行合計** (ユニークではない — 分布は «ユーザー × 値» の行) | GA4 Data API (`customUser:recordings_bucket` × `activeUsers`)。または Firebase コンソール → ユーザー プロパティ | (a) 暦月。(d) 30 日 (シート ③ は分布のみで率は出さない) | GA4 プロパティの時区 (未確認) | (a) «月次台帳» の «定着率 (3 回以上)» 列と «気づき» (値別の行・totalUsers)。(d) ③ 継続 | «未取得» + 理由 | (a) 内は一致 (KPI 定義・«月次の振り返り手順» 2・«計測の限界»・2026-11 行の 15/78)。**注意点 (d)** — シートは «(not set) 除外部門» の規則と率を持たず、注記が «2 以上の bucket の割合» で定義 (3 回以上) と違う。kilde-611 の docs は «Data API は現在値で 1 ユーザー 1 行» と書くが、PR #645 の実測では行合計 78 + (not set) 29 が totalUsers 40 名を超え «ユーザー × 値» と読める — #611 のマージ時に修正 |
| 3. 文字起こし利用率 (指標 3) | `transcription_complete` を送ったユーザー数 ÷ 同じ窓の `recording_complete` を送ったユーザー数 (分子と分母を同じ窓で揃える) | GA4 Data API (`users.transcription_complete` / `users.recording_complete`)。または Firebase コンソール → イベント | (a) 暦月。(d) 30 日 (シート ② は分子分母のユーザー数のみ) | GA4 プロパティの時区 (未確認) | (a) «月次台帳» の «文字起こし利用率» 列。(d) ② 活性化 | «未取得» + 理由 (分母が 0 のとき «-») | 一致 (2026-11 行は同じ暦月窓の 8/24)。(d) は率を算出しない — 率は (a) で読む |
| 4. 評価数 (指標 4・#161 «評価 30 件») | MAS 版の評価 (レーティング) の累計件数 | **正本 = ASC «評価とレビュー»・分析** (オーナー作業)。補助 = iTunes Lookup API (id 6812783176、jp / us — 全ストアではない) | 累計 (月初締め時点)。補助値は確認時点 | 窓なし (累計)。確認日時は JST で記録 (規則 5)。PT / GA4 プロパティ時区の指標と混同しない | (a) «月次台帳» の «評価数 (累計)» 列 (正本が無い月は «未記入 (ASC 転記待ち)» + «気づき» に補助値と確認日時)、«#161 出口条件の判定欄» の «評価数 (累計)» | 正本未取得は «未記入 (ASC 転記待ち)»。判定は «判定不可 (正本未取得)» (補助値で «未達成» と書かない) | (a) 内は一致 (チェックリスト表 5・«未取得項目の扱い»・#161 判定欄の «評価 30 件» 条項)。補助値を 2026-11-30 01:30 JST 再確認 (前回 2026-11-29 04:44)に更新 (jp / us とも userRatingCount 0、averageUserRating 0、userRatingCountForCurrentVersion 0)。**注意点 (d)** — シート ⑤ の «進捗 (正本)» 欄が «月次手順で確認 (iTunes Lookup)» と補助値を指す (正本は ASC)。(b)(c) は対象外 |
| 5. mas / direct 内訳 (指標 5) | `recording_complete` の `channel` パラメータ別ユーザー数と、ユーザー プロパティ `distribution_channel` (`mas` / `direct`) の分布。CLI / Homebrew は含まれない | GA4 Data API (`customEvent:channel` × `totalUsers` [recording_complete のみ]、`customUser:distribution_channel` × `activeUsers`)。または Firebase コンソール | (a) 暦月。(d) — シートは出力しない (ga4-snapshot.json には入る) | GA4 プロパティの時区 (未確認) | (a) «月次台帳» の «mas / direct» 列 (ユーザー プロパティの分布) と «気づき» (channel 別) | «未取得» + 理由 | 一致 (2026-11 行: distribution_channel mas 30 / direct 4、参考の channel 別 mas 22 / direct 2)。両者の差は母集団の違い (ユーザー プロパティ = 全ユーザー、channel = 録画完了者) で、ズレではない |
| 6. Pro 転換 (指標 6・#174 «有料転換 2%») | **正本 = ASC の kilde.pro 販売数 ÷ 初回 DL (ASC 分析 «初回ダウンロード»)** — チップは分子に数えない。GA4 の `pro_upsell_view` → `pro_purchase_start` → `pro_unlocked` の各ユーザー数はアプリ内の離脱を読む参考値 (MAS 版のみ発火) | 正本 = ASC API Sales Report (kilde.pro) + ASC 分析 «初回ダウンロード» (オーナー作業)。参考 = GA4 Data API (`pro_funnel`) / Firebase コンソール | (c) 当月 1 日〜末日 (PT) — 分子分母を同じ窓に。母数 < 100 の間は pooled (Pro 販売開始 PT 2026-10-27 起点) 比を参考併記。GA4 参考 = (a) 暦月 / (d) 30 日 | 正本 = PT。GA4 = プロパティの時区 (未確認) | (c) «転換率 (pro ÷ 初回 DL, 当月)» 列と «#174 出口条件の判定欄»。(a) «気づき» (GA4 ファネル)。(d) ④ 収益・⑤ 出口条件 | 正本分母が未取得なら «判定不可 (正本分母未取得)»。母数 < 100 なら «判定不可»。率が 2% を超えても «達成» と書かない | (a)(b)(c) は一致 (KPI 定義 6・«転記手順» 1・4・#174 判定欄)。**注意点 (d)** — シート ⑤ «進捗 (正本)» 欄の #174 が pro ÷ **F1** (既知分) を載せる (分母が代理)、「数百件になるまで判定不可」と閾値も 100 件と違う (kilde-611 の docs は #635 の «転記手順» より前の内容)。マージ時に «転記手順» 4 へ揃える |
| 7. Pro 機能の利用 (指標 7) | `summary_complete` を送ったユーザー数 ÷ 同じ窓の `transcription_complete` を送ったユーザー数。`followup_complete` / `qa_complete` / `library_qa_complete` / `qa_chat_complete` / `translation_complete` のユーザー数も同じ窓で記録 | GA4 Data API (`pro_features` — 6 イベント)。または Firebase コンソール → イベント | (a) 暦月。(d) — シートは出力しない | GA4 プロパティの時区 (未確認) | (a) «月次台帳» の «気づき» | «未取得» + 理由 | 一致 (KPI 定義 7 の 6 イベント = `fetch_ga4_metrics.py` の `PRO_FEATURE_EVENTS`)。**注意点** — 定義は比だが «月次の振り返り手順» 3 はユーザー数の記録で、2026-11 行も比は未算出 (summary_complete 1 名 / transcription_complete 8 名) — 12 月の確定上書き時に比も併記する |
| 8. `transcript_export` / `transcript_copy` の format / kind | 書き出し形式 `format` (`txt` / `srt` / `vtt`) とコピー単位 `kind` (`whole` / `segment`) の値別内訳。**単位はユーザー数 (`totalUsers`、値別) を主とし、イベント数 (`eventCount`) を参考として «気づき» に併記する** (月ごとに単位が変わると比較できなくなるため固定 — issue #646 レビュー指摘) | GA4 Data API (`runReport` — 次元 `customEvent:format` / `customEvent:kind`、`eventName` = `transcript_export` / `transcript_copy` で絞る)。Firebase コンソール → イベント → パラメータ (登録済み)。**`fetch_ga4_metrics.py` にはこのクエリが未実装** (2026-11-29 時点) | (a) 暦月 — ただし **2026-11-27 の登録以降に発生したイベントのみ** (登録は過去に遡及しない) | GA4 プロパティの時区 (未確認) | (a) «月次台帳» の «気づき» (列は設けない)。(b)(c)(d) は対象外 | イベントが無い月は **«未取得 (イベント 0 件)»** (0 件とは書かない)。クエリが未実装のままなら «未取得 (クエリ未実装)» | **是正済み** — «初回セットアップ» 4 の «2026-11-05 時点で未登録» を 2026-11-27 登録済みに更新し、«実施記録» に 2 行を追加。取得元が 4 台帳のどこにも規定されていなかったため本行で規定。2026-11 行のラベルを «未取得 (イベント 0 件)» に揃えた。制約は下の «format / kind 内訳の制約» |
| 9. IAP 販売数 (kilde.pro / チップ) | Sales Report の SKU `kilde.pro` / `kilde.tip.small` / `kilde.tip.medium` / `kilde.tip.large` の `Units` の合計 (Product Type Identifier **IA1 / IA1-M / FI1 / FI1-M**)。#174 の分子は kilde.pro のみ | ASC API Sales Report (日次 SUMMARY、vendorNumber 85006198) — `scripts/metrics/fetch_asc_metrics.py sales` で自動取得可 (metrics-data ブランチの sales-daily.csv) | (c) 当月 1 日〜末日 (PT) — 1 日ずつ reportDate を変えて集計。(d) 週次 (月〜日) と CSV 既知分の累計 | PT (reportDate) | (c) «kilde.pro 販売» «チップ販売 small / medium / large (計)» 列。(b) 週次表の備考 (参考)。(d) ④ 収益 | «未記入 (Sales Report 未取得)» + 未配信の日付。配信済みで該当行が無い日は 0 件 (未配信と区別) | **是正済み** — 本書 «取得方法» の区分が IA1 / IA1-M / FI1 で、`fetch_asc_metrics.py` の `SALES_TYPES` (7 種) と比べて FI1-M が抜けていたため、本書をスクリプトに揃えた。**注意点 (d)** — シートの累計は sales-daily.csv の開始 (2026-11-19) からで、(c) の pooled (PT 2026-10-27 起点) とは窓が違う |
| 10. 売上 (Developer Proceeds) | Sales Report の `Developer Proceeds` の合計。通貨は行の `Currency of Proceeds` ごとに分けて記す (無断の換算をしない) | ASC API Sales Report (同上 — CSV の `proceeds` / `proceeds_currency` 列) | (c) 当月 1 日〜末日 (PT) | PT | (c) «売上 (Developer Proceeds, 通貨別)» 列 | «未記入 (Sales Report 未取得)» | 一致。(d) は件数のみで売上を出さない (売上の記入位置は (c) のみ)。(b) は対象外 |
| 11. 初回 DL の正本 (ASC 分析 «初回ダウンロード») | ASC 分析 «初回ダウンロード (ユニークデバイス)» — 更新を含まない初回 DL。**#174 判定の分母は常にこちら** | ASC 分析 UI の CSV エクスポート (オーナー作業。2026-10 以降の UI では «初回ダウンロード数» — (b) «計測する指標») | (c) 当月 1 日〜末日 (PT) | PT | (c) «気づき» に正本値を併記 (**«初回 DL (当月)» 列は F1 を維持 — 置き換えない**)、#174 判定欄の分母 | «未記入 (ASC 転記待ち)» — この間 #174 の判定自体が未成立 | 一致 («転記手順» 1・4、#174 判定欄、チェックリスト表 2、(b) «2026-11 月次» 表の注記)。**是正済み** — 指標名が 3 通り (旧 UI «ダウンロード数 (App 単位)» / 2026-10 以降 «初回ダウンロード数» / 本書 «初回ダウンロード (ユニークデバイス)») で、(b) の表に対応付けが無かったため追記。App Analytics API の «App Downloads Detailed» で初回 DL が取れるかは本リポジトリで未検証 — 使う前に列を確認する (チェックリスト表 2 は UI の CSV のまま) |
| 12. F1 (初回 DL の代理) | Sales Report の Product Type Identifier F1 (無料アプリの DL トランザクション)。トランザクション単位で正本とは定義が異なる近似 — **トレンド用** | ASC API Sales Report (SKU `kilde-mas`、F1) — `fetch_asc_metrics.py sales` | (c) 当月 (PT)。(b) 週次 月〜日 (PT)。(d) 週次 + CSV 既知分の累計 | PT (reportDate) | (c) «初回 DL (当月)» 列 (代理として維持)。(b) 週次表 «初回 DL» 列 («変更 3 後 / 変更 4 後» と «2026-11 月次» — 表の前後に代理記入の旨を明記)。(d) ① «初回 DL (F1, 代理)» | «未記入 (レポート未配信)» — 0 件 (配信済みで行が無い日) と区別 | 「F1 = 代理・正本は置き換えない」は (b)(c)(d) で一致。2026-11 は (c) 28 件 (11-01〜24) = (b) 週次表の合計 28 件。**注意点 (d)** — ⑤ の #174 進捗で分母に使っている (行 6)。月跨ぎの規則 (11-01 を «2026-11 月次» に計上しない / 11-30 は 1 日分) は規則 3 のとおり (b) の注記のまま |
| 13. F3 (再 DL の代理) | Sales Report の F3 (無料アプリの再 DL トランザクション — `kilde-mas` の行で実在確認)。正本は ASC 分析 «再ダウンロード数» | 代理 = ASC API Sales Report (F3)。正本 = ASC 分析 UI の CSV エクスポート | (b) 週次 月〜日 (PT)。(c) 参考 («気づき») | PT | (b) 週次表 «再 DL» 列 (代理)。(c) «気づき» (参考値) | «未記入 (レポート未配信)» / «未取得» | 一致 (2026-11: 0 件 — (b)(c) で同じ値)。(d) は F3 を出力しない (F1 のみ) — 再 DL は (b) を参照 |
| 14. F7 (アップデート) | Sales Report の F7 (無料アプリのアップデート)。KPI ではなく参考値 | ASC API Sales Report (F7) — `fetch_asc_metrics.py sales` | (c) 参考 («気づき») 当月 (PT)。(b) 参考 («2026-11 月次» 表の注記) | PT | (c) «気づき»、(b) «2026-11 月次» 表の注記 | 記入しない (参考値 — 未取得でも締めをブロックしない) | 一致 (2026-11: 221 件 — (b)(c) で同じ値)。(d) は出力しない |
| 15. ユニーク表示 | App Store で App を表示したユニークデバイス数 (検索結果・おすすめ・プロダクトページ等の合計)。2026-10 以降の UI では «インプレッション数（ユニークデバイス）» | 正本 = ASC 分析 UI の CSV エクスポート (オーナー作業)。App Analytics API (ONGOING、«App Store Discovery and Engagement Detailed» の Event = Impression / Unique Counts) は 2026-11-19 に生成開始したが **2026-11-30 時点で CSV に 11-20 以降の行が無く、取得可否は未確認** (使う前に CSV の日付を数える) | (b) 週次 月〜日 (日次行の合計)。(d) 週次 月〜日 (前週比) | PT (規則 3) | (b) 各週次表 «ユニーク表示» 列。(d) ① «表示 (インプレッション, ユニーク)» | «未取得» + 理由 (ユニーク系は代理不可) | 定義・窓は一致。(b) の 2026-11 分は «未取得» のまま。**是正済み** — (b) «計測方法» 4 が «App Analytics API は使わない» のままだったため、2026-11-19 から ONGOING リクエストで日次取得している現状に更新。**注意点** — 週次・期間のユニーク値は日次行の合計で ASC 自身の期間ユニーク値ではない ((b) «読み方の注意» のとおり)。(d) の App Analytics 系 CSV の日付は processingDate (規則 3) |
| 16. うち検索経由 | ユニーク表示を «ソース = App Store 検索» で絞った値 (#160 の主指標) | ASC 分析 UI — «フィルタを追加» («ソースタイプ») の画面の日次表 / CSV (2026-11-02〜11-19 は UI のみ) | (b) 週次 月〜日 (日次行の合計) | PT | (b) «うち検索経由» 列。ソース別は «ソース別 (期間合計)» 表 | «未取得» + 理由 («十分なデータがありません» の区分は実測 0 と扱わない) | (b) 内で一致。**注意点 (d)** — シートはソース別に出さない (`gen_weekly_sheet.py` は Event / Page Type / Unique Counts のみ読む)。変更 6 (キーワード見直し) の主指標は (b) が正本 |
| 17. ユニークページ閲覧 | プロダクトページを表示したユニークデバイス数。2026-10 以降の UI では «プロダクトページ閲覧数（ユニークデバイス）» | 正本 = ASC 分析 UI の CSV。App Analytics API (Event = Page View / Unique Counts) は取得可否未確認 (行 15 と同じ) | (b) 週次 月〜日。(d) 週次 月〜日 | PT | (b) «ユニークページ閲覧» 列。(d) ① «ページ閲覧 (ユニーク)» | «未取得» + 理由 | 一致。変更 4 (App Preview 動画) の主指標 — (b) の «変更 4 の読み» は両指標が揃うまで «判定保留» のまま。**注意点 (d)** — シート ⑥ の «比較終了日 2026-11-23» は (b) の確定 (変更 5 の反映日前日 2026-11-19 で打ち切り、2026-11-22 確定) と違う — マージ時に揃える |
| 18. CVR | ダウンロード数 ÷ ユニークデバイスの表示数 (製品ページ閲覧数を分母にしない) | (b) の «ユニーク表示» と «初回 DL» (正本または F1 代理) から算出 | (b) 週次 月〜日 — 分母と分子を同じ窓で | PT | (b) «CVR» 列 | 分母 (ユニーク表示) が未取得なら «-»。絶対値で判断しない (前後の相対変化だけ) | (b) 内で一致 (2026-11 分は «-»)。(d) は CVR を出さない。**注意点** — (b) の «2026-11 月次» 表で CVR を埋めるとき、分子が F1 (代理) なら定義の近似になる — 備考に «分子は F1 代理» と明記してから記入する |

**是正のまとめ** (docs 側で直したもの — 台帳の数値は変更なし): ① 行 1 の窓の規則
(月次台帳行 = 暦月 / #161 判定 = 30 日) と «月次台帳» の列見出し、② 行 8 の登録状況
(2026-11-27 登録済み) と取得元の規定、③ 行 9 の区分 FI1-M、④ 行 11 の指標名の対応付け
((b) «計測する指標» の表)、⑤ 行 15〜17 の取得元 ((b) «計測方法» 4)、⑥ «月次締め
チェックリスト» 表 3 (GA4 月次行) と «月次の振り返り手順» 1〜3 を Data API 疎通済みの
現状に更新。(d) の注意点は未マージのため未是正 — #611 のマージ時に本一覧へ揃える。

### format / kind 内訳の制約 (0.32.0 の `transcript_export` / `transcript_copy`)

- カスタムディメンション `format` (イベント スコープ。`transcript_export` の書き出し形式:
  `txt` / `srt` / `vtt`) と `kind` (`transcript_copy` のコピー単位: `whole` / `segment`) は
  **2026-11-27 に登録済み** (Data API のメタデータで `customEvent:format` / `customEvent:kind`
  を確認 — PR #645)。2026-11-05 時点では未登録だった (issue #493 の完了報告に記載)
- **登録は過去のイベントに遡及しない**。内訳は登録以降に発生したイベントからしか取れない
- `transcript_export` / `transcript_copy` は **2026-09-01〜11-26 の全期間でイベント自体が
  0 件** (PR #645 の Data API による確認)。したがって **2026-11 分の内訳データは存在しない**
- 対象は **2026-12 月次から**。登録以降に発生したイベントの `format` / `kind` の値別内訳を
  «月次台帳» の «気づき» に記録する。**単位はユーザー数 (`totalUsers`、値別) を主**、イベント数
  (`eventCount`) を参考として併記する (月ごとに単位を変えない)。イベントが無い月は
  **«未取得 (イベント 0 件)»** と書く — ただし月の全期間を確認してから書く (確認できて
  いない期間があるうちは «未取得 (確認範囲不足)» — 2026-11 行が該当)。«内訳が 0» と
  «内訳を取れない» を区別するため内訳クエリが
  未実装のままなら «未取得 (クエリ未実装)» と理由をつける
- 取得方法: GA4 Data API の `runReport` で次元に `customEvent:format` / `customEvent:kind`、
  `eventName` = `transcript_export` / `transcript_copy` で絞る (Firebase コンソールでも、
  登録済みなら イベント → パラメータ別に見られる)。`scripts/metrics/fetch_ga4_metrics.py`
  (issue #611) の `collect_data` は指標 1〜7 が対象で、**このクエリは未実装** (2026-11-29
  時点) — 12 月計測時にクエリを追加するか手動で取得する。単位は上のとおり
  ユーザー数 (`totalUsers`) を主・イベント数 (`eventCount`) を参考に固定する
- 登録の前提 («端末から受信済みのパラメータしか選べない» — «検知用イベントの経緯») と
  «全期間でイベント 0 件» の関係 (検知用イベントを送ったか等) は PR #645 に記録が無い —
  同じ作業をするときはオーナーに確認する

### 2026-11 行の確定上書き手順 (2026-12 月初)

2026-11 行はすべて暫定値 («2026-11 分の器の状態» 参照)。**行を追加せず、同じ行を
上書きして確定する** (月ごとに 1 行)。**この手順は 2026-12 月初に実行するもので、0.54.0
(issue #646) では実施していない** — 確定値も #161 / #174 の判定も埋めていない。
0.55.0 (issue #649) で手順 1〜5 を暫定値でなぞるドライランを実施した (結果と是正は下の
«月次振り返りのドライラン (2026-11-30)»。台帳の 2026-11 行は暫定値のまま — ドライランの
値は書き込んでいない)。手順 1・3 で Sales Report を取るときは同じく «ドライラン» の手順 A)。

1. **IAP 台帳** (一覧の (c) — «IAP 販売数と DL の月次台帳» の 2026-11 行): Sales Report の
   PT reportDate 11-25〜11-30 分が配信されてから (レポートは地域ごとに翌日 5am PT まで
   に配信 — 11-30 分は 12-01 の 5am PT まで、JP はそのあと)、`fetch_asc_metrics.py sales`
   または «取得方法» の API 呼び出しで **11-01〜11-30 の全日**を取得する。同じ行の
   «記入日» を確定日に、「暫定」の明記を外し、«kilde.pro 販売» «チップ販売» «売上»
   «初回 DL (当月)» (F1 の全日分 — 11-01 は «2026-11 月次» 週次表には計上しないが、
   当月窓には含める) «転換率» (F1 代理分母の参考値) を確定値に書き換える。配信済みで
   該当行が無い日は 0 件、未配信のままなら «未記入 (レポート未配信)» + 日付を «気づき»
   に残す。pooled 参考比は «転記手順» 4 のとおり PT 2026-10-27 起点に揃え直す
2. **GA4 月次行** (一覧の (a) — «月次台帳» の 2026-11 行): 11-26〜11-30 分が Data API に
   反映されてから (Firebase のレポートは日次で確定 — «計測の限界»)、
   `fetch_ga4_metrics.py --start-date 2026-11-01 --end-date 2026-11-30` で**同じ暦月窓
   (11-01〜11-30)** を取得し、録画完了ユーザー数・定着率・文字起こし利用率・mas / direct
   と «気づき» の値別の行・Pro ファネル・Pro 機能 (比も併記 — 一覧の行 7) を上書きする。
   あわせて既定の 30 日窓 (end = 実行日の前日、start = end − 29 日) でも取得し、
   «気づき» に «過去 30 日窓 (<開始日>〜<終了日>) では N 名» として併記する (#161 判定は
   この値 — 規則 1)。窓の日付は GA4 プロパティの時区基準 — 規則 2 の «未確認» が
   解消されていたら時区を明記する。format / kind の内訳は 2026-11-27 以降のイベント
   のみが対象 — 月の全期間 (11-01〜11-30) を確認してイベントが無ければ «未取得 (イベント 0 件)»、
   確認できていない期間が残れば «未取得 (確認範囲不足)» (規定の単位はユーザー数 — 一覧の行 8)
   («format / kind 内訳の制約»)
3. **ASC 週次表** (一覧の (b) — (b) の «2026-11 月次» 表): Sales Report で 11-25〜11-30 (PT)
   を取得し、「2026-11-23〜11-24 (**暫定** — 週未了)」の行を **«2026-11-23〜11-29» の
   確定行**に書き換える (日別 F1 を備考に)。「2026-11-30〜 (月跨ぎ週)」の行は
   **11-30 の 1 日分だけ**を当月に計上し、12-01〜12-06 は 12 月分の表へ (行を増やさない
   — 規則 3)。ユニーク表示・うち検索経由・ユニークページ閲覧は ASC 分析 UI の CSV
   (11-02〜11-19) と App Analytics API (11-20 以降 — **CSV に行が揃うかは 2026-11-30 時点で未確認**) で揃った分だけ «未取得» を置き換え、
   CVR は分母 (ユニーク表示) が揃った週だけ算出する (分子が F1 代理なら備考に明記 —
   一覧の行 18)。«変更 3 後 / 変更 4 後» 表は確定済み — 触らない
4. **#161 / #174 判定欄**: 正本 (ASC 分析 «初回ダウンロード» / ASC «評価とレビュー») が
   取得できてから判定する。#161 — «録画完了MAU» は手順 2 で併記した 30 日窓の値を
   1,000 と直接比較、«評価数» は正本の累計を 30 件と比較する。正本が
   «未記入 (ASC 転記待ち)» のままなら **«判定不可 (正本未取得)» のまま**。#174 — 分子は
   kilde.pro の当月 Sales Report、分母は正本。正本未取得なら «判定不可 (正本分母未取得)»、
   母数 < 100 なら «判定不可»、Sales Report が全日に配信していなければ «判定不可»
   («#174 出口条件の判定欄» の条件 ①〜③)。判定日は «月次の振り返り手順» の推奨どおり
   月初の第 1 月曜 (2026-12-07) までに行う。iTunes Lookup の補助値は確認日時を添えて
   更新する (規則 5)
5. 実施したら «2026-11 分の器の状態» の表を確定済みに更新する。format / kind の内訳を
   記録した場合は、規定の単位 (ユーザー数 `totalUsers` が主・イベント数 `eventCount` が参考)
   で «気づき» に書く (単位を変えない)

## 月次台帳

**窓の規則** (issue #646 — «計測定義一覧» の規則 1): 2026-11 行から、行の値は**暦月窓**
(前月 1 日〜末日。窓は «気づき» に明記)。#161 の «録画完了MAU» 判定は**過去 30 日窓**の
値で行い、その値を «気づき» に併記する。2026-10 行は初回計上で 30 日窓 (2026-09-03〜10-02、
2026-10-03 集計) のため 2026-11 行とは窓が違い、月間比較には使わない。

| 月 | 録画完了ユーザー (窓は «気づき» 記載) | 定着率 (3 回以上) | 文字起こし利用率 | 評価数 (累計) | mas / direct | 気づき |
|---|---|---|---|---|---|---|
| 2026-10 | 1 | 20% (1/5) | 100% (1/1) | 0 | mas 2 / direct 0 | 初回計上 (窓は 2026-09-03 〜 10-02、2026-10-03 集計)。`recording_complete` は 4 件 / 1 名で `channel=mas` のみ — 0.8.2 以降の配布ビルドから届いているが、現時点のサンプルは開発者端末とみられる規模。`recordings_bucket` の分布 0: 2 / 1: 1 / 2: 1 / 3_5: 1 は **ユーザー × 値の行数** で、bucket が進んだユーザーは複数行に現れる — 行合計 5 はユニークではなく、ユニークは 2 名 (`distribution_channel` の mas 2 名と一致、うち 3_5 以上が 1 名なのでユニーク基準の定着率は 1/2)。20% は «(not set) 行を除く全値の行合計を分母» というこのドキュメントの定義どおりの値 ((not set) 行を含めると分母 12 で 8.3%)。(not set) 列には窓内の全 7 名が現れる — プロパティ設定前のイベントも (not set) に計上されるためで、«旧バージョンのままのユーザー» 限定の値ではない。評価は 0 件 — ASC にログインできないため公開の iTunes Lookup API (ストア表示と同じ値) で主要 10 ストアを確認、すべて 0 (ASC 分析 UI との突合は次回月次で)。0.8.3 を 2026-09-29、0.8.4 を 2026-10-03 (JST) に公開 — 次回は 0.8.4 (録画の自停止修正入り) の効果を見る。ASC 週次台帳 ([appstore/metadata/metrics.md](appstore/metadata/metrics.md)) はまだ未記入 |
| 2026-11 | 24 | 19% (15/78) | 33% (8/24) | 未記入 (ASC 転記待ち)。補助値: **0** (iTunes Lookup jp / us、userRatingCount 0、averageUserRating 0 (評価 0 件時の返り値)、userRatingCountForCurrentVersion 0、2026-11-30 01:30 JST 再確認 (前回 2026-11-29 04:44)) | mas 30 / direct 4 | **GA4 Data API 疎通完了・記入済み (暫定 — 2026-11-27 記入。窓は 2026-11-01〜11-25 (暦月窓 — 日付は GA4 プロパティの時区基準。プロパティ時区は未確認) で、11-26〜30 は未到来のため確定は 2026-12 月初に同じ暦月窓 (11-01〜11-30) を取り直して同じ行を上書きする — «2026-11 行の確定上書き手順»)** — 出典: GA4 Data API (プロパティ 555463514、読み取り用 SA `ga4-reader@eyechecker-e092c.iam.gserviceaccount.com`、kilde-611 の `scripts/metrics/fetch_ga4_metrics.py`)、2026-11-27 21:17 JST 取得。オーナーが 2026-11-27 に SA の Viewer 追加と `format` / `kind` カスタムディメンション登録を完了し、issue #611 の不通は解消した (疎通確認: `--probe-streams` で単一ストリーム «Kilde iOS» のみ・ストリーム混在なし)。録画完了 24 名は暦月窓 (11-01〜11-25) の値 — 参考: 指標 1 の定義どおり過去 30 日窓 (2026-10-28〜11-26) では 28 名 (#161 の MAU 判定はこの窓で読む)。同じ窓 (暦月) の `app_open` は 40 名 / `first_open` は 29 名。定着率: `recordings_bucket` の値別行 (Data API の activeUsers) は 0: 29 / 1: 20 / 2: 14 / 3_5: 7 / 6_9: 3 / 10_plus: 5 で、(not set) 29 を除く行合計 78 を分母に 3 回以上 15/78 = 19% (本書の定義どおり。行合計はユニークではない — 窓内のユニーク総ユーザーは totalUsers 40 名)。文字起こし利用率: `transcription_complete` 8 名 ÷ `recording_complete` 24 名。mas / direct: `distribution_channel` の値別行 (mas 30 / direct 4、(not set) 29) — 参考: `recording_complete` の `channel` 別ユーザー数は mas 22 / direct 2。Pro ファネル (参考・指標 6): `pro_upsell_view` 13 名 / `pro_purchase_start` 0 / `pro_unlocked` 0 — ASC Sales Report の kilde.pro 1 件 (2026-11-15 PT) と GA4 `pro_unlocked` 0 のズレは、pro_unlocked が «権利の false→true 遷移のみ» で発火するためで、判定は ASC 側で行う (上の IAP 台帳の注意どおり)。Pro 機能 (指標 7): `summary_complete` 1 名、followup / qa / library_qa / qa_chat / translation_complete は各 0 名。**format / kind の内訳: 未取得 (確認範囲不足 — 登録後の 11-27〜30 は未確認)** — `transcript_export` / `transcript_copy` は 2026-09-01〜11-26 の全期間でイベント自体が 0 件のため、確認できた範囲 (2026-09-01〜11-26) では内訳イベントを確認できない (11-27〜30 は未確認 — 月の全期間を確認してから 0 件と書く)。カスタムディメンション `format` / `kind` は 2026-11-27 に登録完了 (Data API メタデータでも `customEvent:format` / `customEvent:kind` を確認済み) で、登録は過去のイベントに遡及しないため、2026-12 月次から登録以降に発生したイベントの内訳が取れる («計測定義一覧» の «format / kind 内訳の制約» 参照)。参考 (Sales Report 実測、PT reportDate、2026-11-26 取得): **2026-11-01〜24 の MAS 初回 DL 相当 (F1) 28 件・kilde.pro 販売 1 件** (上の «IAP 販売数と DL の月次台帳») |

## 計測の限界と読み方の注意

- **ASC 週次表は日次行の合計で、週の全日が揃った週だけ値を書く** — 一部の日だけ行が
  ある週 (API の CSV の欠日など) は部分週として «未取得» + 理由に留め、週次値として
  記入しない (issue #649 のドライランで規則化)
- **CLI / Homebrew チャネルは計測されない** (PRIVACY.md «kilde コマンドラインは
  解析を行いません» — 方針として変えない)。指標 5 の内訳は GUI の 2 チャネルのみ。
  CLI の規模は GitHub Release の `kilde-<version>-macos.zip` (CLI を同梱。
  Homebrew formula の `url` もこの zip を指すため、`brew install` /
  `brew upgrade` のダウンロード数も含まれる — cubic レビュー指摘) の
  ダウンロード数が代理指標になる
- **`recordings_bucket` は生涯累計**の区分なので、«3 回以上» には «今月は
  録っていない人» も含まれる (インストール済みユーザーの深さの指標)。
  «今月 3 回以上録ったユーザー率» の厳密な値はユーザー単位の生データが必要で、
  BigQuery エクスポート (未設定) が要る。まずは近似として使う
- **GA4 のユーザー プロパティの分布表は «ユーザー × 値» の行** になる —
  `recordings_bucket` が進んだユーザーは複数の値の行に現れるため、
  行合計をユニーク ユーザー数として読まない (2026-10 の台帳では
  行合計 5・ユニーク 2 名。cubic レビュー指摘で注記を追加)。«設定された
  ユーザー全体» を分母にする指標 2 の定義は、行合計ベース (このドキュメントの
  手順どおり) とユニーク ベースで値がずれる — 台帳には手順どおりの値を記入し、
  ユニーク基準の値を気づきに併記する
- **旧バージョン (0.8.1) のカウンタからの移行**: 0.8.1 の **MAS 版**が評価依頼の
  ために数えていた «15 秒以上の録画完了» カウンタを、この機能の初回起動時に
  1 回だけ `recordings_bucket` の基礎に引き継ぐ (評価依頼は MAS 専用機能のため、
  **直接配布版には対応する履歴が無く 0 から始まる** — 生涯累計として完全に
  成立するのは MAS 版ユーザーとこれ以降の新規ユーザー)。15 秒未満の録画は
  数えられていないため移行端末の累計は僅かに下振れする (短い録画が `3_5` の
  境界を跨ぐ程度と読み替えて許容 — 下振れは «定着している» 側への上振れより
  安全)。0.8.2 以降の完了はすべて数える
- 定着率 (指標 2) の分母は «起動したことがあるユーザー全体» なので、流入が
  増える月は比率が下がる側に動く (新規はまず `0` に入るため)。伸びしろの
  大きさとして読み、月初の施策判断はトレンドで行う
- Firebase のレポートは日次で確定する。前日比のような短周期の変動で判断しない
- **App Privacy ラベルは変更不要** — 追加したイベント・プロパティは区分値のみで、
  2026-09-23 に申告済みの «製品の操作» (analytics 目的・トラッキングなし) の
  枠内。PRIVACY.md も同じ内容に更新済み (2026-09-28 確認、issue #159)
- 指標 4 の «評価数» は MAS 版のみ。直接配布版には評価の場が無い (Sparkle で
  更新される) ので、出口条件の «評価 30 件» は MAS 版だけで測る
- **Pro の購入系イベント (`pro_*`) は MAS 版のみ** (直接配布版は Pro 無料開放で
  購入 UI が存在しない)。`pro_upsell_view` は «ロック行が表示された» 回数で、
  パネルを開くたびに数える (impression)。0.26.0 〜 0.26.x は Pro 関連イベントが
  無いため、ファネルの暗黒期間になる — 0.27.0 以降のデータだけで読む
- 要約系 (`summary_*`) は両チャネルで発火する。直接配布版は Pro 無料開放のため
  `summary_skip` の `pro_required` は原則 MAS 版でしか現れない
