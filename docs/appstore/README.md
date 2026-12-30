# App Store 用のアイコンとスクリーンショット

Mac App Store 配布 (App Store Connect の App レコード `com.takezou621.KildeGUI`) で使う
ビジュアル素材の置き場です。**アイコンは本番の成果物**、**スクリーンショットは実機
キャプチャに差し替えるまでのドラフト**という位置づけが違うので、混同しないこと。

**審査用レビューノートの正本は [review-notes.md](review-notes.md)** (issue #148)。
App Store Connect の App Review Information → Notes に転記する文案 (英語本文 +
日本語参考訳) と、記載内容の根拠を置く。提出時にここを更新し、ASC 側を同じ内容に揃えること。

## 1. アプリアイコン (本番)

意匠のベクタは `icon/kilde-icon-*.svg`。ビルドに入るのは
`gui/Resources/Assets.xcassets/AppIcon.appiconset/` の PNG です。

- **意匠**: 暗いスレートの角丸四角 (超楕円 n=5.9) に、赤い録画ドットと左右へ広がる音波。
  「画面と音声を録る」を 1 つの形で表す。地の暗さは録画中の赤を目立たせるため
- **現行の PNG は納品物 `kilde-appicon.zip` (2026-09-16) の書き出し**で、全サイズとも
  1024px マスターの縮小。16/32px では外側の弧がほぼ見えず「暗い角丸に赤いドット」に
  なる。小サイズの判読性を上げたいときは、`tools/` のサイズ別バリアント (`full` 3 本・
  ≥128px / `mid` 2 本・64px / `small` 1 本・≤32px) から作り直せる (§3)。細い弧は
  1 枚を縮小しただけでは 16px で消えるため、バリアントはそれを避ける設計
- **1024px は `icon_512x512@2x.png`**。macOS アプリは App Store 用アイコンを別途
  アップロードせず、この 1 枚が製品ページに出る

### ビルドへの結線 (片方だけだと黙ってアイコンなしで通る)

| 場所 | キー |
|---|---|
| `gui/project.yml` | `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` と `sources` への `Resources/Assets.xcassets` |
| `gui/Resources/Info.plist` | `CFBundleIconName` = `AppIcon` |

**`icon.py` → `render.py` は asset catalog を更新しない。** PNG を作り直したら
`python3 sync_appicon.py` で `png/` の 7 サイズを `AppIcon.appiconset` の 10 ファイルへ
反映すること — 忘れると「アイコンを作り直したのに MAS 成果物は旧版のまま」になる
(cubic / CodeRabbit レビュー指摘)。対応付けは `Contents.json` の `size` × `scale` から
機械的に決まる (16/32/64/128/256/512/1024 が過不足なく対応する)。

`LSUIElement` で Dock には出ないが、Finder・通知・「システム設定 > プライバシーとセキュリティ」
の一覧・App Store の製品ページではこのアイコンが使われる。

## 2. スクリーンショット (ドラフト)

`screenshots/*.png` — 2880×1800 (Mac App Store の受け付けサイズ)、7 枚。

**これは実機キャプチャではなく、`gui/Sources/ContentView.swift` (パネル) と
`gui/Sources/SettingsPaneView.swift` (設定ウィンドウ) の UI を HTML/CSS で
再現したモックです。** 提出前に実機のキャプチャへ差し替えること。フォントが
Noto Sans CJK JP で、macOS 実機の SF Pro / ヒラギノとは字形が違う。

| ファイル | 訴求 |
|---|---|
| `01-meeting.png` | 会議の相手の声 (システム音声) もマイクも 1 本に録る |
| `02-transcribe.png` | 文字起こし完了 → コピー・書き出し → Pro の例 (端末内処理。文字起こしは macOS 26 以降と対応言語の音声データ、Pro の要約・質問応答は Apple Intelligence が有効な環境が必要 — どちらも文面に明記) |
| `03-recording.png` | 録画中の経過時間・レベルメーター |
| `04-window-capture.png` | ウィンドウ単位の収録 |
| `05-audio-only.png` | 音声のみ (M4A) |
| `06-safe-finish.png` | 保存完了 → 文字起こしする / 最近の録画 |
| `07-settings.png` | 設定ウィンドウ (0.30.0 — issue #478 で新設。歯車から開く) |

**先頭 2 枚は表示順 (ファイル名順) で訴求を統一してある** (issue #266):
サブタイトル「システム音声ごと録って文字起こし」と同じ意図が、画像を流し見する人に
1〜2 枚目で伝わる並び。3 枚目以降で機能の詳細を追う。

- **訴求は実装の保証範囲を超えない**。06 の文言は「停止・アプリ終了」に限定してある —
  DESIGN.md §5 は**プロセス異常終了時を保証対象外**としているので、「どう終わっても」の
  ような書き方はしない (cubic レビュー指摘)
- **モックは全セクションを描かない**。パネルごとに訴求に関係する部分だけを描いている:
  `panel_setup` (01) は収録対象・音声・文字起こしトグル・保存先、`panel_transcribe` (02) は
  文字起こしの完了 (.md サイドカー)・«コピー・書き出し» の導線・Pro の価値プレビュー (例つき) と、
  フォームから «録画後に文字起こし» トグルの 1 行 (0.68.0 / 0.69.0 の完了表示。Pro のロック行
  2 本は Pro の例に置き替わるため描かない)、
  `panel_window` (04) は収録対象・音声、`panel_audio_only` (05) は音声と保存先、`panel_done`
  (06) は保存完了・«文字起こしする» ボタン (0.61.0)・最近の録画 (0.30.0 でホットキー等は
  設定ウィンドウへ移設されたため描かない)、
  `settings_pane` (07) は設定ウィンドウの主要セクション (実ウィンドウはスクロールするため
  «録音の告知文» «アプリを応援» は省略)。実機ではパネルと設定ウィンドウは**別画面**で、
  パネルの各セクションはすべて同時に表示され、設定ウィンドウは**スクロールして**表示される。
  **実機キャプチャへ差し替えるときは縦の情報量が変わる**点に注意すること。
  2026-12-30 (0.73.0) に 02 / 06 を現行の完了画面へ刷新した
- **Apple の製品名 (QuickTime など) を画面の文言に入れない**。「QuickTime では録れない」は
  Guideline 5.2.5 でリジェクトされた (0.4.0 (5)、§5)。比較は「標準の画面収録」のような
  一般表現で書く
- **他社の商標を画面に入れない**。ウィンドウ一覧のサンプルは `com.example.*` の
  一般名にしてあり、入力デバイスの例も「外部マイク (USB)」のような一般名にしてある
  (実在の製品名は入れない — cubic レビュー指摘)。実機キャプチャに差し替えるときも、Zoom / Google Meet / Teams などの
  ウィンドウ名・バンドル ID・ロゴが写り込まないようにすること (App Store の審査で
  指摘されうる)
- リポジトリに入っているのは 256 色に最適化した版 (7 枚で約 3.6MB)。UI 画像なので
  見た目の劣化はほぼ無い。フル品質が要るときは下の手順で作り直す

## 3. 作り直す

`tools/` は Python + Playwright (Chromium) で動く。macOS の Xcode ツールチェーンには
依存しないので、CI でも手元でも同じ絵が出る。パスはすべてスクリプト位置基準で
解決するため、どのディレクトリから実行しても同じ場所を読み書きする
(`icon.py` の SVG → `icon/`、`render.py` の PNG → `png/`、`build.py` の
スクリーンショット → `screenshots/`)。

```sh
python3 -m pip install playwright && python3 -m playwright install chromium
cd docs/appstore/tools
python3 icon.py ../icon          # SVG を書き出す (3 バリアント)
python3 render.py                # SVG -> PNG (16〜1024px)
python3 sync_appicon.py          # PNG -> gui/Resources/.../AppIcon.appiconset (§1)
python3 build.py                 # スクリーンショット 7 枚 (2880x1800) を screenshots/ へ
python3 video.py                 # プロモ動画 4 本 (60s ja/en + App Store 30s ja/en)
```

- `build.py` は **"Noto Sans CJK JP" が無い環境では警告を出す**。フォントが変わると
  字幅と改行が変わり、コミット済みの画像と同じ絵にならない (フォントをリポジトリに
  同梱しないのは Noto CJK が 16MB 級のため。cubic レビュー指摘)

- `png/` と `icon.py` が書き出す `icon-*.svg` は中間成果物 (コミットしない。
  `png/` は `.gitignore` 済み — `git add -A` で紛れ込まないようにするため)。
  コミットされている `icon/kilde-icon-*.svg` は納品物の別名コピー (§1)
- `video.py` の出力 (`docs/appstore/video/` の mp4 とフレーム jpg) もコミットしない
  (`.gitignore` 済み)。タイムライン・文言・検証は [launch/demo-video.md](../launch/demo-video.md)
  が正本。成果物は kilde-site 側で管理し、App Store 版は次に編集可能なバージョンで
  登録する (§4)
- **スクリーンショットをコミットするときは 256 色に最適化する**
  (`pngquant --force --ext .png --strip *.png` を `screenshots/` で実行。
  **`--ext .png` が要る** — `--force` だけでは元を置き換えず `*-fs8.png` を別に作る
  (2026-09-18 実測)。リポジトリに入っている版はこれで約 3.6MB/7 枚に抑えてある — §2)

`panel.py` がパネルと設定ウィンドウの再現部分。`ContentView.swift` / `SettingsPaneView.swift`
を変えたら、スクリーンショットを撮り直す前にこちらも合わせること (幅 380pt・padding 12・
セクション間 14 は SwiftUI 側の値、設定ウィンドウ 400x560 は `AppDelegate.openSettings()` 側の値)。
モックに描く要素は **MAS ビルド (KildeGUI-AppStore) の実機と一致させる** —
更新セクション (`#if !APPSTORE`) のような直接配布版にしか無い UI を入れない。

## 4. App Store Connect 側の状態

App レコードは作成済み (Apple ID `6812783176`)。プライバシー (App Privacy)・
年齢区分 (4+)・カテゴリ (ユーティリティ / 仕事効率化)・著作権は入力済み。
**0.3.0 (2) を 2026-09-16 に提出し、2026-09-17 にリジェクトされた** (§5)。
App Privacy は Firebase Analytics (#136) に合わせて「おおよその場所・デバイス ID・製品の操作」
(いずれもアナリティクス目的、ユーザに関連付けない、トラッキングなし) で公開済み (2026-09-23。
それまでは「データ収集なし」)。
**Firebase Crashlytics (issue #210) を含むビルドを提出する前に**、App Privacy に
「診断 > クラッシュデータ」(目的: アプリの機能、ユーザに関連付けない、トラッキングなし) を追加して
公開すること。「デバイス ID」も Crashlytics のインストール ID の用途として «アプリの機能» を足す。
0.5.0 (build 6) までのビルドには Crashlytics は入っていない (初の Crashlytics 入り提出は
0.6.0 build 7 — App Privacy の追加は 2026-09-25 に済み、アーカイブ時の dSYM 送信も
issue #210 で確認済み)。
プライバシーポリシーの本文はリポジトリ直下の `PRIVACY.md` (issue #128) で、利用者向けには
kilde.site (リポジトリ kilde-team/kilde-site) が同じ内容を公開している。App Store Connect の
プライバシーポリシー URL は **kilde.site を指定している** (ja は `https://kilde.site/ja/privacy/`、
他ロケールは `https://kilde.site/privacy/`)。アプリのデータの扱いを変えたら PRIVACY.md と
kilde.site の両方を更新すること。

ロケール別の URL (2026-09-23 に ASC で確認・設定済み):

| ロケール | サポート URL / マーケティング URL | プライバシーポリシー URL |
|---|---|---|
| ja | `https://kilde.site/ja/` | `https://kilde.site/ja/privacy/` |
| en-US / zh-Hans / ko / es-ES | `https://kilde.site/` | `https://kilde.site/privacy/` |

製品ページのローカライズ (ja / en / zh-Hans / ko / es) の正本は
[metadata/](metadata/README.md) (issue #137)。2026-09-26 に issue #160 で
全ロケールのサブタイトル・説明・キーワードを文字起こし前面の文面に書き直した
(他社商標の除去を含む。効果計測の台帳は [metadata/metrics.md](metadata/metrics.md))。
ASC 側で直接編集せず、まずここのファイルを更新してから転記する。
スクリーンショットは現状 ja のみで、未登録ロケールは ASC がフォールバック表示する
(§metadata README の注意)。プレビュー動画は生成済み (`tools/video.py`、#399:
1920×1080・29.9 秒・ja/en)。**編集可能なバージョンが存在する間にしか登録できない**
ため、次のバージョン作成時に ja / en とも App Preview へ登録する (仕様は
[launch/demo-video.md](../launch/demo-video.md) の制約を参照)。

## 5. 審査の履歴

### 0.5.0 (6) — 承認・公開 (2026-09-26)

2026-09-25 に main (fbb17b8、文字起こし + 会議の自動録画入り) からアーカイブし、
同日審査へ提出 (承認後自動公開)。2026-09-26 に承認され READY_FOR_SALE。
「このバージンの新機能」は 5 言語で登録済み。初のサンドボックス下文字起こし
(issue #148) と会議の自動録画 (issue #197) を含む版。リジェクトは無し。

### 0.3.0 (2) — Guideline 2.4.5(i) でリジェクト (2026-09-17)

> The app saves user data to the app's container, which is not user accessible …
> It would be appropriate to save user files to a location selected by or available
> to users, using standard Save dialogs.

**原因**: 既定の保存先を `FileManager.urls(for: .moviesDirectory, in: .userDomainMask)`
から取っていた。サンドボックス下でこの API が返すのは実 `~/Movies` ではなく
**コンテナ内の** `~/Library/Containers/com.takezou621.KildeGUI/Data/Movies` で、
新規コンテナではそこが実ディレクトリとして作られ、録画がコンテナの中に落ちる。
既存コンテナで実 `~/Movies` への symlink になっている場合でも、アプリが表示・記録する
パス文字列はコンテナのままなので、録画完了のパス表示・通知の「Finder で表示」・
「最近の録画」がユーザーからアクセスできない場所を指す。

**対応**: MAS ビルドの既定保存先を `SandboxSupport.userVisibleMoviesDirectory()`
経由にし、実 `~/Movies` を指すようにした (symlink 解決 → だめなら `getpwuid` の実ホーム)。
`config.json` に残った古いコンテナ内パスも `SandboxSupport.userVisible(_:)` で正規化し、
コンテナ内を指す古い security-scoped bookmark は復元時に破棄する (Codex レビュー指摘。
0.3.0 (2) までの既定をそのまま「変更…」で選んでいると、bookmark にコンテナのパスが
残っていて正規化を打ち消すため)。
検証手順は docs/DEVELOPMENT.md の「App Store 配布ビルドのビルドと検証」、
地雷としての記録は CLAUDE.md §5.17。

**再提出時のレビューノートに書くこと** (App Store Connect の「App Review Information」):

```
Recordings are saved to the user's ~/Movies folder by default (entitlement:
com.apple.security.assets.movies.read-write). The save location is shown in the
recording panel and can be changed at any time with the "変更…" (Change…) button,
which opens a standard NSOpenPanel; the choice is persisted with a security-scoped
bookmark. The app container holds only the app's own settings (config.json) — no
user-created files are written there.
```

上記は 0.3.0 (2) 再提出時の保存先説明。**以降の提出で Notes に貼る正本は
[review-notes.md](review-notes.md)** — 保存先の説明に加え、文字起こし (issue #148)
のオンデバイス処理・言語モデルの取得 (モデルが端末に無い場合)・権限の目的と
テスト手順を含む統合版。

### 0.4.0 (5) — Guideline 5.2.5 でリジェクト (2026-09-23)

> The app's metadata includes content that is similar to designs or terms used for
> Apple products and services … Terms for QuickTime in the app subtitle in an
> inappropriate manner.

**原因**: en-US のサブタイトル `Record what QuickTime can't` (ko も `QuickTime이 못 잡는
소리까지`) が Apple の製品名を訴求に使っていた。0.3.0 の ja サブタイトルには QuickTime が
無かったため、0.4.0 で en / zh-Hans / ko / es を追加したときに初めて審査に掛かった。

**対応** (issue #179): 指摘はサブタイトルだけだが、Apple の文面は「images and terms」なので、
再リジェクトを避けるためメタデータ全体から QuickTime を除いた — en / ko のサブタイトル、
en / es / ko / zh-Hans の説明 (「標準の画面収録では録れない」系の一般表現に置換。ja の
説明が最初からこの書き方)、ja スクリーンショット 01 の本文 (`tools/build.py`)。
**App Store のメタデータ (名前・サブタイトル・説明・キーワード・スクリーンショット) には
Apple の製品・サービス名 (QuickTime / FaceTime / Siri など) を比較・訴求の対象として
入れない** (§2 の「他社の商標を画面に入れない」と同じ扱い)。README 等リポジトリの
ドキュメントはメタデータではないので対象外。
