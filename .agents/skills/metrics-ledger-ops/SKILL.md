---
name: metrics-ledger-ops
description: >-
  Use this skill when updating the measurement ledgers of kilde: the ASC weekly
  ledger (docs/appstore/metadata/metrics.md), the IAP monthly ledger and KPI
  definitions (docs/metrics.md), fixing measurement windows for metadata change N,
  finalizing via Sales Report, and recording "no data / not decidable" honestly
  (never fabricating numbers).
---

# 計測台帳運用 (ASC 週次台帳 / IAP 台帳)

App Store の計測台帳の記入・確定手順。正本は 2 つ:

- **KPI 定義・月次台帳・IAP 台帳**: [docs/metrics.md](../../../docs/metrics.md) (issue #159 / #598)
- **ASC メタデータ変更前後の週次台帳**: [docs/appstore/metadata/metrics.md](../../../docs/appstore/metadata/metrics.md) (issue #160)

**数値の正本は Firebase コンソールと App Store Connect で、台帳はその記録**。
台帳自体が数値を生成しない。

## 1. いつ使うか

- メタデータ変更 (変更 N) の反映後、前後比較の週次表を記入するとき
- 月次の振り返り (docs/metrics.md「月次の振り返り手順」。月初の第 1 月曜推奨)
- IAP 台帳への月次追記 (Sales Report の確定後)
- mas-watch.yml の «承認済み — metrics 記入» issue の対応

## 2. 変更 N の計測期間の固定方法

台帳に新しい変更を書くときは、次の 3 点を**その行に明記**する (先例: 変更 1〜6):

1. **反映日** = バージョンの承認・公開日。**JST の日付に加えて時刻も記録する**
   (iTunes Lookup の `currentVersionReleaseDate` の UTC ISO 表記。
   例: `2026-11-19T22:10:58Z` = JST 11-20 07:10)。公開日の日次値は**公開前後が
   混在する日**なので、週次表に含めるときは «気づき» にその旨を注記する
2. **基準期間** = «前の計測対象変更の反映日» 〜 «今回の反映日前日»
   (今回より前の最後の計測対象変更。What's New のみの版は計測対象外なので飛ばす)。
   **前の変更と同じ JST 日に反映された場合は基準期間が成立しない**
   (比較終了日の前日が反映日より前になる) — «基準期間なし・判定不可» と明記し、
   始まりが終わりより後の窓を作らない
3. **比較終了日** = 反映日 + 4 週間。ただし**その窓に次の変更が入るなら、
   比較は次の変更の反映日前日までで打ち切る** (変更 2 が変更 3 で 10-02 打ち切り、
   変更 4 が変更 5 で 11-19 打ち切りの前例)。窓がほぼ潰れたら «実質 1 日» と
   明記し、以後は合成効果として読む («読み方の注意» の条項)

What's New のみ更新の版は**計測期間を設けない** (計測対象 = 説明 / キーワード /
サブタイトル / スクショ / App Preview は不変)。主に見る指標も変更の種類で決める:
動画 → ユニークページ閲覧と CVR (変更 4)、キーワード → 検索経由と CVR (変更 6)。

## 3. Sales Report での確定手順 (IAP 台帳)

前月分の確定は**翌月月初**に行う (地域ごとに翌日 5am PT まで配信。JP はその後)。

1. ASC API の Sales Report を呼ぶ (docs/metrics.md「取得方法」)。クエリは
   **`filter[...]` 形式** (docs/metrics.md と同じ) で、
   **`Accept: application/a-gzip` ヘッダーが必須** (無いと API が拒否する):

   ```
   GET https://api.appstoreconnect.apple.com/v1/salesReports?filter[frequency]=DAILY&filter[reportType]=SALES&filter[reportSubType]=SUMMARY&filter[vendorNumber]=85006198&filter[reportDate]=YYYY-MM-DD
   Accept: application/a-gzip
   ```
2. **月次の値は前月 1 日〜末日の各日付で `reportDate` を変えて呼び、
   日次 TSV を集計して作る** (API は 1 回で 1 日分)。**販売の無い日は Summary
   レポート自体が生成されない** — «レポートが無い日» は «取得失敗» とは別扱いにし、
   レポートの有無を区別してから台帳に記入する (Apple は販売単元があった日だけ
   Summary を生成する)。未配信・欠損区間は«気づき»に併記して確定する
   (2026-11 行の前例: «11-18 以降はレポート未配信»)
3. kilde の行だけを抜く — **2 つのフィルタを併用する** (docs/metrics.md「取得方法」):
   **アプリ本体**は SKU `kilde-mas`、**IAP** は SKU が `kilde.` で始まる行
   (Product Type Identifier **IA1 / IA1-M / FI1 / FI1-M** — 正本は docs/metrics.md «取得方法»。issue #646 で `fetch_asc_metrics.py` の `SALES_TYPES` に揃えた)。IAP 行を `kilde-mas` だけで
   絞ると、購入があった月も販売 0 と記録してしまう。DL 系は **F1 / F3 / F7**
   (F1 = 初回 DL の代理指標 — ASC 分析の «初回ダウンロード» とは定義が異なる
   近似値。トレンド用)
4. `Developer Proceeds` の通貨は行ごとの `Currency of Proceeds` で読む
   (常に USD ではない。換算が必要なら通貨ごとに分けて明示的に変換)
5. 台帳の 1 行として追記: 販売列・F1 列・転換率は**すべて当月の値**で揃える
   (分子と分母の窓をずらさない)。取得日と未配信区間を«気づき»に併記する
   (2026-11 行の前例: «11-18 以降はレポート未配信»)
6. 母数が小さいときは率で判断しない — «サンプル N 件で統計的な判定は不可» と書き、
   判定できる母数になるまで追う。**«2%» 出口条件の判定に使う分母は ASC 分析
   (App Analytics) の «初回ダウンロード»** (正本 — docs/metrics.md 指標 6)。
   Sales Report の F1 比は**トレンド値**として扱い、出口判定の分母には使わない。
   **時間基準は両者とも太平洋時間 (PT) 基準**で揃える — Sales Report も
   ASC 分析のレポート日も PT 基準 (`.github/workflows/metrics.yml` の実装
   コメント «App Analytics のレポート日は太平洋時間基準» と同じ前提)。
   JST の日付で窓を切ると PT のレポート日と 1 日ずれるため、週次表・月次台帳の
   窓は PT 基準で切り、JST で表示する場合は«気づき»に注記する

## 4. GA4 の現状と「データなし・判定不可」のルール

- **GA4 Data API への自動取得は 2026-11-27 に疎通済み** (issue #611 — オーナーが
  読み取り用 SA の Viewer 追加と `format` / `kind` のカスタムディメンション登録を
  完了。PR #645 が暫定値を記入)。取得スクリプト `scripts/metrics/fetch_ga4_metrics.py` は
  **2026-11-29 時点で main に未マージ** — issue #611 の worktree から実行する (PR #645
  と同じ経路)。疎通前 (2026-11-19) に閉じていた経緯は issue #598 / #611 参照
- 窓の規則は docs/metrics.md «計測定義一覧 (台帳間突合 — issue #646)» が正:
  **月次台帳の行 = 暦月窓 / #161 判定 = 過去 30 日窓**。GA4 の日付はプロパティの時区基準
  (**時区は未確認** — 推測で書かない)。Data API が使えないときの代替は Firebase
  コンソール (kawai@muse.ai) からの手動読み取り
- `format` / `kind` の内訳は **2026-11-27 の登録以降に発生したイベントのみ**が対象
  (登録は過去へ遡及しない。2026-11 分は «未取得 (確認範囲不足)» — 詳細は
  docs/metrics.md «format / kind 内訳の制約»)
- **取得できない値は捏造しない**。台帳には `未取得` / `データなし` / `判定不可` と
  明記し、理由 (取得経路が閉じている等) と取得日を 1 行で添える
  (2026-11 の月次台帳行が書式の前例)。«前月と同じはず» という推測値や、
  妥当そうな近似値を記入しない
- «計測の限界» (docs/metrics.md) の注意も守る: `recordings_bucket` の分布は
  «ユーザー × 値» の行で行合計をユニーク数として読まない、CLI / Homebrew チャネルは
  計測されない、`pro_*` は MAS 版のみ、など

## 5. 検証

- 記入した行は**取得方法・取得日・窓**が他の人が追試できる形になっていること
  (どの画面 / どの API を見たかを書く)
- ASC 分析 (App Analytics) の値は CSV エクスポートか API
  (`analyticsReportRequests` — 2026-11-19 に生成開始済み) で取る。
  **継続リクエストは生成設定 以降の日にしか値が無い** — それより前の窓
  (変更 1〜3 など) は ASC 分析の CSV エクスポート、または Apple が提供する
  範囲の **`ONE_TIME_SNAPSHOT` リクエスト** (利用できるデータとリクエスト回数の
  制約あり。docs/metrics.md の台帳に取得手段を併記する) で取得する。
  API で過去窓が取得できると誤解して日次データの欠けた台帳を確定しない
- 台帳の編集は PR で行い、数値の出所 (issue / run / レポート名) を PR 本文に書く

## 6. 禁止事項

- 数字の捏造・推測値の記入 (取得できなければ «未取得» と書く)
- 定義と異なる窓での比較 (月混在の累計と当月値の併記、基準期間の読み替え)
- App Privacy ラベルや IAP 申告の変更を台帳作業についでに行う
  (申告変更は依頼者の指示が前提 — 本スキルのスコープ外)
- GA4 自動取得の再実装・再試行 (#611 の再開条件を満たすまで)
