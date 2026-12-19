# 開発ハンドブック

kilde リポジトリ (GUI・配布・ドキュメント) をローカルでビルド・実行・検証するための手順書。

録画エンジン (`KildeCore`) と CLI (`kilde`) のソースは
**[kilde-team/kilde-cli-swift](https://github.com/kilde-team/kilde-cli-swift) (private)**
にあり (issue #115 で分離)、そのビルド・単体テスト・統合テスト・トラブルシュートは
同リポジトリのドキュメントと `CLAUDE.md` / `AGENTS.md` が正本です。
このファイルは GUI と、エンジンを利用する側 (配布) の手順を扱います。

設計の背景は [DESIGN.md](DESIGN.md)、macOS 26 での実測結果は
[SPIKE-NOTES.md](SPIKE-NOTES.md)、AI エージェント向けの要約は
リポジトリ直下の [CLAUDE.md](../CLAUDE.md) にあります。

## 1. 前提環境

| 項目 | 要件 |
|------|------|
| OS (実行対象) | **macOS 14+** (GUI の deployment target — `gui/project.yml` の `deploymentTarget`)。動作検証は macOS 26 / Apple Silicon のみ |
| OS (開発環境) | macOS 26 (Apple Silicon)。**実検証済みはこの構成のみ** |
| ツールチェーン | Xcode 26 以降 (**macOS 26 SDK 必須**) — GUI が参照する KildeCore が macOS 26 の API (`captureHDRRecordingPreservedSDRHDR10` など) を使うため。26 未満の SDK ではパッケージのビルドが `has no member` で失敗します |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | `brew install xcodegen` (`.xcodeproj` はコミットせず `project.yml` から生成する) |
| kilde-team メンバー権限 | GUI は kilde-team/kilde-cli-swift (private) をパッケージ依存で参照するため、パッケージ解決には**同リポジトリを読める git 認証**が必要。Xcode の SwiftPM 解決は `https://github.com/kilde-team/kilde-cli-swift.git` で clone するため、**HTTPS で認証できること**が条件。手軽なのは fine-grained PAT (kilde-cli-swift へ contents:read) を macOS キーチェーン (`osxkeychain` credential helper) に保存する方法。SSH 鍵で運用している場合は `git config --global url."ssh://git@github.com/kilde-team/".insteadOf "https://github.com/kilde-team/"` の url 置換で kilde-team 配下の HTTPS URL だけを SSH へ書き換える。**prefix を `https://github.com/` まで広げないこと** — `url."ssh://git@github.com/".insteadOf "https://github.com/"` とすると、kilde-team 以外も含む github.com 配下のすべての HTTPS clone が SSH へ書き換わり、PAT 運用の他リポジトリや SSH 鍵の無い環境で失敗する (insteadOf は先頭一致の prefix 置換) |
| 任意 | BlackHole — `brew install --cask blackhole-2ch` (セルフテストの入力デバイス指定 `KILDE_GUI_SELFTEST_AUDIO=device:BlackHole 2ch` でスピーカーを介さず信号を入れる、またはクラムシェル検証のために既定出力を切り替える場合。§3 参照) |
| 任意 | `kilde-dev` 自己署名証明書 — TCC 権限のトグルを安定させる (§3 の注意を参照) |

## 2. 権限 (TCC) のセットアップ

kilde は macOS のプライバシー権限を 2 種類使います。**どちらも「実行したバイナリ」
単位ではなく「起動元のプロセス」単位で記録される**ため、Xcode からビルドした
KildeGUI には KildeGUI を、ターミナルからセルフテストを実行する場合は
ターミナル.app や iTerm など、実行に使うアプリに対して許可を与えることになります。

| 権限 | いつ必要か | 与え方 |
|------|-----------|-------|
| 画面収録 (画面とオーディオを収録) | 映像を録るとき、およびシステム音声を拾うとき | システム設定 → プライバシーとセキュリティ → 画面とオーディオを収録 |
| マイク | マイク・入力デバイスを録るとき | システム設定 → プライバシーとセキュリティ → マイク |

**画面収録は許可した後にプロセスの再起動が必要**です。マイク権限が「拒否済み」に
なるとダイアログは二度と出ません。システム設定から手動で有効化します。

### TCC はバンドル ID ごとに 1 レコード — 署名系統を混ぜると権限が壊れる

さらに重要な仕組みとして、TCC は `(権限の種別, バンドル ID)` の組につき
**1 つのレコード**しか持たず、そのレコードに記録した designated requirement (DR)
で、起動してきたアプリの署名を検証します。DR が一致しないビルドが起動すると
「未許可」扱いで許可ダイアログが出ます (**システム設定では許可済みと表示されていても**)。

同一バンドル ID `com.takezou621.KildeGUI` でも、署名系統 (DR) が違えば互換がありません:

| 署名 | DR の内容 | 安定性 |
|------|----------|-------|
| Developer ID (リリース 0.6.0+) | team `4B873Q67MK` 固定 | 安定 |
| kilde-dev 自己署名証明書 (ローカル Debug) | 証明書のハッシュ固定 | 安定 (証明書を作り直すと変わる) |
| ad-hoc (`CODE_SIGNING_ALLOWED=NO` 等の検証ビルド) | cdhash 固定 | **ビルドのたびに変わる** |

別の系統を起動して許可するたびにレコードの DR が上書きされ、残りの系統がすべて
「未許可」に戻ります。これが「設定では許可済みなのに毎回ダイアログが出る」の正体です
(issue #217 実測)。

対策として **Debug 構成のバンドル ID は `com.takezou621.KildeGUI.dev` に分離して
あります** (`gui/project.yml` の `settings.configs.Debug`)。開発ビルドは TCC の
レコードを Release と別に持ち、互いの権限を壊しません。通知権限・ログイン項目・
UserDefaults (Sparkle の `SU*` キーを含む) も `.dev` ドメインに分かれます。
システム設定では同名の「KildeGUI」が 2 つ並ぶので、どちらが開発用かは
Xcode から起動したときに出るダイアログから許可すれば間違いありません。

計測も本番から切り離してあります。**Debug 構成は Firebase を初期化しない**ため
(issue #219)、Analytics の利用統計も Crashlytics のクラッシュレポートも本番の
Firebase プロジェクトへ送られません。`GoogleService-Info.plist` は本番アプリを
指したままです (Debug 用の Firebase アプリは登録していない — plist を 2 種類
管理しない選択)。«Debug なのに計測が飛ばない» は仕様で、開発時のクラッシュは
Xcode か Console.app のクラッシュレポートで確認してください。

過去に権限の取り合いで壊れたレコードは、対象バンドル ID を指定してリセットします
(ターミナルから実行可能。Full Disk Access は不要):

```sh
# 開発ビルドのレコードを消す
tccutil reset ScreenCapture com.takezou621.KildeGUI.dev
# リリース版のレコードを消す (ダイアログ → 許可 → アプリの再起動で復旧)
tccutil reset ScreenCapture com.takezou621.KildeGUI
```

リセット後にどのコピーを起動するかが重要です。そのバンドル ID で**最初に起動して
許可した署名系統**がレコードを獲得します。リリース版 (`~/Applications/KildeGUI.app` など)
の権限を作り直すときは、必ずリリース版を起動してから許可してください。

> 補足: CLI 側のマイク用途説明 (`NSMicrophoneUsageDescription`) は、エンジン側
> (kilde-cli-swift) の `Sources/kilde/Info.plist` をリンカで実行ファイルに埋め込んで
> 解決されます。GUI 側は `gui/Resources/Info.plist` (バンドル) と
> `gui/Resources/KildeGUI.entitlements` (Hardened Runtime 下のマイクに必須の
> `com.apple.security.device.audio-input`) を使います。

## 3. ビルドと実行 (GUI)

`.xcodeproj` はコミットしていないため、[XcodeGen](https://github.com/yonaskolb/XcodeGen)
で生成してから Xcode でビルドします (録画エンジンは kilde-team/kilde-cli-swift
(issue #115 で分離) の KildeCore を **revision 固定**のリモートパッケージ依存で共有。
**private リポジトリのため、パッケージ解決には kilde-team のメンバー権限の git 認証が必要**):

```sh
brew install xcodegen   # 初回のみ
cd gui && xcodegen      # project.yml から KildeGUI.xcodeproj を生成
open KildeGUI.xcodeproj # Xcode で KildeGUI スキームを Run
```

コマンドラインだけで検証する場合:

```sh
cd gui && xcodegen
xcodebuild -resolvePackageDependencies
xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI -configuration Debug build
```

`project.yml` を変更したら `xcodegen` を再実行してください (再生成し忘れによる乖離を
防ぐため、変更は必ず project.yml 側に行う)。GUI が参照するエンジンの revision は
`project.yml` の pin で固定してあり、リリース workflow (`release.yml`) と同じ値を
指す契約です。更新手順は [RELEASE.md](RELEASE.md) を参照してください。

メニューバーの ● をクリックすると録画パネルが開きます (issue #18):
収録対象 (画面 / ウィンドウ (サムネイル付き) / 音声のみ)・音声ソース (システム音声 /
マイク / 入力デバイス / **アプリの音声** — issue #364)・複数ソースの合成か分離・保存先を選んで「録画開始」。
録画中はメニューバーに経過時間が出て、パネルにはソース別のレベルメーターと一時停止/再開・停止ボタンが
出ます。**パネルを閉じても録画は続きます** (録画はパネルではなく AppDelegate が持つ
`RecordingController` にある)。録画中にアプリを終了すると、停止してファイナライズを
待ってから終わります。一時停止中はメニューバーに `PAUSED mm:ss` と表示され、経過時間は
一時停止した区間を除いた録画時間を示します。一時停止中でも停止・アプリ終了は可能です。

«アプリの音声» (issue #364) は macOS 15 以降でのみ出ます (Audio Process Tap が
macOS 15+ のため。14.x では既有のトグル構成のまま)。実行中のアプリをアイコン付きの
メニューから選ぶと、そのアプリの音だけを収録します (選択は bundleID で保持)。
**システム音声とは併用できません** (system には全アプリの音が含まれるため —
エンジン契約。アプリを選ぶと UI が先に system を外し、system を戻すとアプリの選択が
外れる)。マイクとの併用は可能です。前回の選択は config.json (`defaultAudioSources` の
`app:<bundleID>`) に保存され、再起動後に復元されます。復元した対象のアプリが
終わっている場合はピッカーに «(実行中でない)» で出続け、このまま録画を始めると
エンジンのエラー («アプリ "…" が実行中に見つかりません») で失敗します —
**黙ってシステム音声に縮退することはありません**。

- 選択 → 録画オプションの変換は KildeCore の `RecordRequest` で行い、CLI と同じ
  `RecordSettings.apply()` → `Recorder` を通る (codec / fps / カーソルは設定ファイルの値)
- 初期値は設定ファイルから読む (issue #345)。直接配布版では `~/.kilde/config.json`
  (CLI と共有)、**MAS 版は `SandboxSupport` がコンテナ内へ退避した設定**を用いる。
  **パネルからの録画開始** (ボタン・グローバルホットキー) のたびに、そのときの音声ソース・
  トラック方針・文字起こしの設定と、**収録対象のうち display / audioOnly**
  (`defaultTarget` キー) が設定ファイルの既定値に書かれるため (**window は設定ファイルに
  は書かれず、下のとおり UserDefaults へ保存される**)、アプリの再起動後も前回録画した
  構成で始まる。**直接配布版では CLI の既定も同じファイルなので変わる**
  (意図した挙動) — MAS 版は CLI と設定を共有しないため変わらない
  (なお `kilde rec` の既定収録対象は従来どおり display 0 — `defaultTarget` は GUI の
  初期選択だけが消費する)。保存に失敗した場合は案内を出して録画自体は続行するが、
  **次回起動には反映されない**。«この音声・保存先の選択を既定にする» ボタンは
  録画を始めずに同じ内容を保存する。
  収録対象 (issue #372、エンジン kilde-cli-swift v0.17.0 — kilde-cli-swift#123) のうち
  `display:<n>` / `audioOnly` は設定ファイルの `defaultTarget` キーに保存する。
  **window は config に保存できない** — windowID はプロセス内の ID のためで、window だけは
  GUI ローカルの UserDefaults (`lastCaptureTarget`) に保存し、windowID の存続と
  所有アプリの bundle identifier 一致を復元時に確かめてから採用する。
  0.16.x が UserDefaults に保存した display / audioOnly は起動時に config へ
  一度だけ取り込んで消す (併用だと «どちらが最後の選択か» が決められないため)。
  取り込み (config への書き込み) が失敗したときは UserDefaults を**消さず**、
  次の起動で再試行する。録画開始時の保存で config への書き込みが失敗した場合も、
  UserDefaults の旧キーは消さない («config も UserDefaults も前回の選択を持たない»
  状態を作らないため)。
  ディスプレイ番号の範囲確認 (NSScreen 台数) は GUI 側で行う — エンジンの
  `RecordRequest.initial` は形式だけを見る (kilde-cli-swift#127)。
  保存先 (outputDirectory) は録画開始の保存では書かない — MAS 版は
  security-scoped bookmark で独立に永続化されており、設定ファイルに書くと
  コンテナ内のパスが残るため (ボタン経由では保存される — 直接配布版では CLI の既定として有効)
- 設定に保存先が無いときは `~/Movies` に保存する (GUI はカレントディレクトリが `/` のため)

権限が足りない構成を選ぶと、パネルに案内が出て「録画開始」が押せなくなります (issue #19)。
判定は CLI の `kilde doctor` と同じ `KildeCore.Permissions` を使い、**その構成に要る権限だけ**を
求めます — 音声のみ + マイクのみの録音では画面収録権限を求めません。画面収録の権限は
許可してもプロセスを再起動するまで有効にならないため、案内も再起動を促す文面に変わります。
macOS 15 以降は一度許可した画面収録権限が定期的に再確認されて失効しうる (DESIGN.md F4) ので、
パネルを開くたびと録画開始の直前に取り直します。

### GUI 経由の録画をコマンドラインで確かめる (セルフテスト)

環境変数を付けて実行ファイルを直接起動すると、UI を操作せずに GUI と同じ経路
(`RecordingSetup` → `RecordRequest` → `RecordingController` → `Recorder`) で
ディスプレイ 0 + システム音声を録画して終了します。
ターミナルから直接起動した場合、画面収録の権限はターミナルのものが使われます:

```sh
APP=$(xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI -configuration Debug \
      -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR /{print $3}')/KildeGUI.app
KILDE_GUI_SELFTEST_RECORD=3 KILDE_GUI_SELFTEST_OUTPUT=/tmp "$APP/Contents/MacOS/KildeGUI"
# → selftest: finished /tmp/kilde-yyyyMMdd-HHmmss.mp4 (終了コード 0。既定コンテナは
#   mp4 — kilde-cli-swift#24。設定 format=mov や ProRes 退避なら .mov になる)
# inspect には finished に表示されたパスをそのまま渡す。kilde-*.mp4 の glob だと
# format=mov 等で .mov になった出力を取りこぼす
kilde inspect /tmp/kilde-yyyyMMdd-HHmmss.mp4   # CLI の録画と同じトラック構成か確認
#   (kilde は brew install kilde-team/kilde/kilde のバイナリか、
#    kilde-cli-swift を swift build したものを使う)
```

`KILDE_GUI_SELFTEST_AUDIO` で音声ソースを変えられます: `system` (既定) / `none` (映像のみ — 音声出力が
使えない環境でも GUI → Recorder の経路は確かめられる) / `device:<UID または名前>`
(例: `device:BlackHole 2ch`。スピーカーを介さずに信号を入れて検証でき、既定の出力デバイスも変えずに済む) /
`app:<bundleID または名前>` (例: `app:com.apple.Safari`。**Audio Process Tap の経路 —
macOS 15+、issue #364** — を GUI と同じ `RecordRequest.appSources` から通す。tap の生成は
録画開始時にしか起こらないため、サンドボックス (MAS ビルド) での動作もこの経路で実測できる)。

`KILDE_GUI_SELFTEST_APP_AUDIO=1` は録画せず、**«アプリの音声» の選択ロジックと設定の
往復**を検証して終わります (issue #364)。アプリの選択でシステム音声が外れること・
mic との併用が生きていること・`app:` と `system` の不正な組合せをエンジンが拒否すること
(makeOptions / savingDefaults の両方)・config.json の `app:` 付き保存 → 復元の往復・
**対象アプリが非実行でも system に縮退しないこと**を、ConfigStore を一時ディレクトリへ
差し替えて確かめます。実録画を伴わないため、録画のスロット (権限・スピーカー) を占有しません:

```sh
KILDE_GUI_SELFTEST_APP_AUDIO=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: app-audio OK: アプリを選ぶとシステム音声が外れる
#   selftest: app-audio OK: mic との併用が生きている (順序は system → mic → device → app の契約)
#   …
#   selftest: app-audio failures=0 (exit 0)
```

tap そのもの (アプリの音が入るか) は録画を伴うため実機で確認します —
`KILDE_GUI_SELFTEST_RECORD=<秒> KILDE_GUI_SELFTEST_AUDIO=app:<bundleID>` で
録り、`kilde inspect` の `rms=` が 0 超 (アプリの音が入っている) であることを見てください。

`KILDE_GUI_SELFTEST_PAUSE=1` を `KILDE_GUI_SELFTEST_RECORD` に付けると、録画開始後に
一時停止 → 経過時間が止まることの確認 → 再開 → 経過時間が指定秒数まで進むことの確認 → 停止を行います。
`KILDE_GUI_SELFTEST_POPOVER=close` とは別々に実行します。実録画を伴うため、ほかの録画
テストと同時に回さないでください。

```sh
KILDE_GUI_SELFTEST_RECORD=6 KILDE_GUI_SELFTEST_PAUSE=1 \
  KILDE_GUI_SELFTEST_AUDIO=none KILDE_GUI_SELFTEST_OUTPUT=/tmp \
  "$APP/Contents/MacOS/KildeGUI"
```

`KILDE_GUI_SELFTEST_POPOVER=close` を付けると、録画中にポップオーバーを開いてから閉じ、
**閉じた後も録画が続く** (経過時間が伸びる) ことを成功条件にします (issue #18 の受け入れ条件 2)。
`KILDE_GUI_SELFTEST_FORCE_CLOSE_FAIL=1` を併用すると閉じる操作をわざと行わず、
「閉じられなかったときに終了コード 1 で失敗する」ことを確認できます — セルフテスト自身の
失敗経路を踏むための指定で、これが無かったために「閉じ失敗を exit 0 と誤判定する」回帰を
見逃しました。

`KILDE_GUI_SELFTEST_PERMISSIONS=1` は録画せず、**構成ごとにどの権限を要求するか**を出して終わります
(issue #19)。TCC の許可を実際に取り消さなくても「音声のみの録音に画面収録権限を求めない」などの
判定を確認できます:

```sh
KILDE_GUI_SELFTEST_PERMISSIONS=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: screen=true mic=authorized
#   selftest: [画面 + システム音声] needsScreen=true needsMic=false missing=なし
#   selftest: [画面 + マイク] needsScreen=true needsMic=true missing=なし
#   selftest: [音声のみ + システム音声] needsScreen=true needsMic=false missing=なし
#   selftest: [音声のみ + マイクのみ] needsScreen=false needsMic=true missing=なし
#   selftest: [音声のみ + 入力デバイス指定] needsScreen=false needsMic=true missing=なし
```

`KILDE_GUI_SELFTEST_DENY=screen,mic` を付けると、**実際には許可されている権限を「無い」ことにして**
扱えます。権限を外さずに「案内が出る」「録画開始が押せない」経路を踏めるので、セルフテストの
権限レポートと併用して確認します (通常起動で付ければ、案内そのものを目で見ることもできます):

```sh
KILDE_GUI_SELFTEST_PERMISSIONS=1 KILDE_GUI_SELFTEST_DENY=screen "$APP/Contents/MacOS/KildeGUI"
# → selftest: screen=false mic=authorized
#   selftest: [画面 + システム音声] needsScreen=true needsMic=false missing=screen
#   selftest: [画面 + マイク] needsScreen=true needsMic=true missing=screen
#   selftest: [音声のみ + システム音声] needsScreen=true needsMic=false missing=screen
#   selftest: [音声のみ + マイクのみ] needsScreen=false needsMic=true missing=なし
#   selftest: [音声のみ + 入力デバイス指定] needsScreen=false needsMic=true missing=なし
```

画面収録を拒否しても「音声のみ + マイクのみ」が `missing=なし` のままである点が、この機能の要です
(要らない権限を求めない)。

案内の文面や配置そのものは、最終的には人の目で確認してください。

`KILDE_GUI_SELFTEST_UPDATE=1` は録画せず、**Sparkle 自動更新の配線と設定**を確かめて
終わります (issue #122)。SUFeedURL / SUPublicEDKey / CFBundleVersion の形式、
AppDelegate が持つ UpdaterCoordinator との配線、更新チェック可能になること
(`canCheckForUpdates`)、録画中のインストール判定 (`installAction`) の全ケースを検証します:

```sh
KILDE_GUI_SELFTEST_UPDATE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: SUFeedURL=https://github.com/kilde-team/kilde/releases/latest/download/appcast.xml
#   selftest: SUPublicEDKey=… selftest: CFBundleVersion=1
#   selftest: delegate=ok updaterOwned=true
#   selftest: canCheckForUpdates=true
#   selftest: installAction[録画中]=afterStop … (exit 0)
```

**このセルフテストで「通った」にできないもの**: 更新のダウンロード・EdDSA 検証・
インストール・再起動。これらは Developer ID 署名同士のビルドでしか成立せず、
実機 E2E は v0.3.0 → v0.3.1 のリリースで手動確認します (SelfTest.swift の線引きコメント
と同じ)。また、v0.3.0 より前は Releases に appcast が無いため、**手動の更新チェックが
404 エラーになるのが正常**です。

`KILDE_GUI_SELFTEST_TRANSCRIBE=1` は録画せず、**録画後の文字起こしの経路**を確かめて
終わります (issue #146)。`KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT` で渡した音声を
«録画の完了物» として GUI 本体と同じ経路 (RecordingSetup の文字起こし設定 →
TranscriptionCoordinator → enqueue → 必要なら言語モデル取得 → 文字起こし →
サイドカー書き出し) に流し、サイドカーが録画ファイルの隣に書かれることを検証します:

```sh
# 入力音声はリポジトリにコミットしないため自作する (Kyoko=日本語 / Samantha=英語)
say -v Kyoko -o /tmp/kilde-transcribe-test.aiff "本日の議事録のテストです"
afconvert -f m4af -d aac /tmp/kilde-transcribe-test.aiff /tmp/kilde-transcribe-test.m4a
KILDE_GUI_SELFTEST_TRANSCRIBE=1 KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT=/tmp/kilde-transcribe-test.m4a \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: transcribe input=kilde-transcribe-test.m4a format=markdown locale=(端末の言語設定)
#   selftest: expect sidecar=/tmp/kilde-transcribe-test.md
#   selftest: transcribed segments->kilde-transcribe-test.md bytes=… (exit 0)
```

**このセルフテストで「通った」にできないもの**: «録画完了 → 自動で文字起こしが
積まれる» の配線 (実録画が要るため — 後述の `RECORD_TRANSCRIBE=1` で確かめられる) と、
オフラインでのモデル取得失敗と再試行 (ネットワークの再現が要るため)。後者は
録画機能への影響がないことを構造 (録画完了の購読と TranscriptionCoordinator の
切り離し) で担保しています。«中止» の経路は `TRANSCRIBE_CANCEL=1` (後述) で
確かめられます。進捗は 10 秒ごとに
`selftest: waiting phase=…` として出ます — 初回実行は言語モデルの取得に
数分かかることがあります。

`KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL=1` は録画せず、**«中止» の経路**を確かめて
終わります (issue #146 の受け入れ条件 «キャンセルで出力ファイルが残らず、録画ファイルは
残る» の回帰)。`TRANSCRIBE_INPUT` で渡した音声を enqueue して**直後に cancelAll** し、
(1) running が空に戻る、(2) 完了・失敗の表示が立たない (キャンセルは失敗に数えない設計)、
(3) サイドカーが残らない、の 3 点を見ます。**«直後» にするのは最悪ケースのため** —
エンジンの SpeechAnalyzer 初期化はキャンセル通知窓の外で走るため、この窓での中止は
Task が hung しうる (実測) で、このテストは hung を 5 秒で打ち切る観測タイムアウトの
復帰経路も通します。入力は cancelAll 前に完了する競合を避けるため長め (目安 30 秒) を
渡してください:

```sh
# 長めの入力 (目安 30 秒)。短いと cancelAll 前に文字起こしが完了してしまう
say -v Kyoko -o /tmp/kilde-cancel-test.aiff "文字起こしの中止テストです。(以下 30 秒分の読み上げ)"
afconvert -f m4af -d aac /tmp/kilde-cancel-test.aiff /tmp/kilde-cancel-test.m4a
KILDE_GUI_SELFTEST_TRANSCRIBE_CANCEL=1 KILDE_GUI_SELFTEST_TRANSCRIBE_INPUT=/tmp/kilde-cancel-test.m4a \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: cancelled cleanly (no completion, no failure, no sidecar) (exit 0)
```

`KILDE_GUI_SELFTEST_TRANSCRIBE_RETRY=1` は録画・文字起こしともに実行せず、**«断続的な
文字起こしの失敗を自動で 1 回だけやり直す» 判定規則**を合成エラーで確かめて終わります
(issue #221)。失敗の -12203 (SDK ヘッダにも文書にも無い未文書のコード) は断続的で
外から再現できないため、再現を待つのではなく «どのエラーを再試行の対象にするか»
(`TranscriptionCoordinator.isTransientRetryable`) を機械的に縛ります:

```sh
KILDE_GUI_SELFTEST_TRANSCRIBE_RETRY=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: retry-rule[ok] 観測された -12203 (直接) は再試行する → true
#   selftest: retry-rule failures=0 (exit 0)
```

**このセルフテストで「通った」にできないもの**: -12203 が実際に起きたときの自動再試行
(断続的で誘発できないため)。実運用での発見は失敗表示の診断情報と統合ログ
(`log show --predicate 'category == "transcription"'`) と計測イベント
(`transcription_retry`) によります。

`KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1` は録画・文字起こしともに実行せず、**録画が
終わった直後のパネルに出す文字起こしボタンの判定規則** (`RecordingResultTranscriptionAction`
 — どの状態で «文字起こしする» / 何も出さない / 非対応の案内を出すか。issue #671) を
合成入力で確かめて終わります。環境の対応可否は引数で渡すため、macOS 26 未満でも同じ
結果になります:

```sh
KILDE_GUI_SELFTEST_RESULT_TRANSCRIBE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: result-transcribe[ok] 環境非対応はサイドカー済みより優先する → unavailable(...)
#   selftest: result-transcribe failures=0 (exit 0)
```

**このセルフテストで「通った」にできないもの**: パネルでの見た目 (ボタンの位置・幅) と、
ボタンを押したときの投入 (実録画が要るため実機確認)。

`KILDE_GUI_SELFTEST_PRO_PREVIEW=1` は録画・文字起こしともに実行せず、**文字起こしが
終わった直後のパネルに出す Pro 価値プレビュー行を出す条件**
(`ProValuePreview.shouldShow` — 購入済み / 要約が動く環境 / 完了あり / 実行中の 4 入力。
issue #674 / エピック #174) の 16 通りすべてを合成入力で確かめます。あわせて 0.68.0
(issue #701) から、**完了直後に例が開いた状態で出ること** (`showsExampleInitially`)、
実例の構成の各部 (文字起こしの抜粋・要約・質問応答 2 組・«この録画の内容ではありません»
の明示・各区切りの見出し) が空でないこと (表示順や見た目の構成までは検査しない)、«Pro について» の遷移先 (`purchaseRoute` — ロック行が画面に
あるときはロック行までスクロール、無いときは固定位置の購入パネル) も確かめて終わります:

```sh
KILDE_GUI_SELFTEST_PRO_PREVIEW=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: pro-preview[ok] isUnlocked=false summaryAvailable=true hasCompletion=true isBusy=false
#   selftest: pro-preview failures=0 (exit 0)
```

**このセルフテストで「通った」にできないもの**: 行の見た目 (開いた例の高さが
パネル (固定 600pt) のフォームのスクロール領域を圧する度合い、«例を閉じる» の開閉と
«Pro について» から購入導線を開く位置)。直接配布版は常にロック解除済みで行自体が
出ないため、表示は MAS ビルドの実機で確認します。

`KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF=1` は録画・文字起こしともに実行せず、**文字起こし完了行の
«コピー・書き出し» 導線** (`TranscriptHandoff` — issue #706) の規則を確かめます。完了行には
«この録画を選んだ状態でライブラリを開く» 導線だけを出し、全文コピーと .txt / .srt / .vtt の
書き出しの本体はライブラリの詳細に置いたままにしています (UI を複製しないため)。リンクが
出るのは **録画が今の保存先の直下にあるときだけ** (`revealTarget`) — ライブラリは保存先の
直下しか走査しないため、別フォルダの録画では «何も選ばれていない» 状態で開くことになります。
一時ディレクトリで、直下 / 別フォルダ / サブフォルダの 3 通りと、表記が揺れても同じ扱いに
なること (末尾 «/»・symlink — サンドボックスのコンテナ内 Movies が実 ~/Movies への
symlink になりうる) を確かめます。あわせて完了行の説明文言 (固定文字列) がライブラリの
書き出し形式 (`LibraryTranscriptExport.supportedFormats` — txt / srt / vtt) と揃っている
ことも確かめて終わります (形式の並びが変わったら落ちて、文言の更新を促す):

```sh
KILDE_GUI_SELFTEST_TRANSCRIPT_HANDOFF=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: transcript-handoff[ok] recording directly in the output directory → revealable
#   selftest: transcript-handoff failures=0 (exit 0)
```

**このセルフテストで「通った」にできないもの**: 行の見た目 (ボタンと説明文の折り返し) と、
ボタンを押したときにライブラリが実際にその録画を選択して開くこと (実録画が要るため実機確認)。

`KILDE_GUI_SELFTEST_LIBRARY_REVEAL=1` は録画・文字起こしともに実行せず、**«この録画を選んだ状態で
ライブラリを開く» の照合** (`LibraryView.revealedEntryID` — issue #708) を確かめます。一覧の
entry.id は走査 (`contentsOfDirectory`) の表記で symlink の祖先が解決された実パスになるため、
送り手 (Spotlight の結果・完了行の «コピー・書き出し») の URL と完全一致しないことがあります。
一時ディレクトリ (`/var/folders/…` — OS の symlink 祖先付き) に `real/sub` と `link → real` を作り、
保存先を symlink 経由 (`link/sub`) / 実フォルダ (`real/sub`) の両方で走査して、symlink 祖先・`/var`・
realpath の各表記と `TranscriptHandoff.revealTarget` の返り値 (revealTarget 自体は一覧の表記を
返さない) を `LibraryView.revealedEntryID` で照合すると **一覧の entry.id と同じ URL** に寄ること、別の録画と取り違えないこと、一覧に無い録画は nil になることを確かめます
(旧仕様の完全一致の結果も `info` 行に出します):

```sh
KILDE_GUI_SELFTEST_LIBRARY_REVEAL=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library-reveal OK symlink 経由の保存先 / symlink 祖先の表記: 一覧の entry.id に寄せて選ばれる …
#   selftest: library-reveal checks=all passed (exit 0)
```

**このセルフテストで「通った」にできないもの**: ライブラリのウィンドウで実際にその行が選択表示される
こと (走査の完了を待って選ぶ `applyPendingReveal` の配線は UI の実機確認)。

録画セルフテストに `KILDE_GUI_SELFTEST_RECORD_TRANSCRIBE=1` を付けると、**実録画の
完了から «AppDelegate が文字起こしを自動で積む» 配線、文字起こし、サイドカー書き出し
までを 1 回で確かめて終わります** (TRANSCRIBE 単体では確かめられない «録画完了 →
自動 enqueue» の経路)。録画中に音を載せるには、別ターミナルから `say -v Kyoko "…"` を
鳴らします (システム音声として録れます)。実行手順とスリープ・音声デバイスの注意は
録画セルフテストと同じ (このセクションの上と「検証時の環境の注意」) です:

```sh
# 録画 12 秒の間に、別ターミナルで say -v Kyoko "…読み上げ…" を鳴らす
KILDE_GUI_SELFTEST_RECORD=12 KILDE_GUI_SELFTEST_RECORD_TRANSCRIBE=1 \
  KILDE_GUI_SELFTEST_OUTPUT=/tmp \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: finished /tmp/kilde-….mp4 bytes=…
#   selftest: waiting for transcription of kilde-….mp4
#   selftest: transcribed segments->kilde-….md bytes=… (exit 0)
```

`KILDE_GUI_SELFTEST_TRANSCRIBE=<秒>` (2 以上) は、上の «録画なし版» と違い
**実録画を伴う完全経路**を確かめます (issue #150)。録画 → 停止 →
«録画完了 → 自動文字起こしが積まれる» の配線 → サイドカーへの書き出し →
«喋った内容のキーワードがサイドカーに乗る» までを 1 回の実行で通します。
テスト音声は `say` (Kyoko) でその場で作り、録画中に `afplay` で再生します —
実在の会議音声や第三者の音声は使いません。**実録画を伴うので、録画セルフテスト
(`KILDE_GUI_SELFTEST_RECORD`) や kilde-cli-swift 側の統合テストと同時に実行しないでください。**

```sh
# 1) 既定出力を BlackHole 2ch に向ける (スピーカーを介さずに録画へ信号を入れる。
#    戻すための元の名前を先に控える。brew install blackhole-2ch switchaudio-osx)
SwitchAudioSource -t output -c                # → 元のデバイス名 (メモしておく)
SwitchAudioSource -t output -n "BlackHole 2ch"
# 2) ディスプレイを起こして消灯を防ぐ (消灯中は SCK がフレームを出さない — 下の注意参照)
caffeinate -u -t 1; caffeinate -dims -w $$ &
# 3) 実行 (秒数はテスト音声の長さ + 余裕。say の 1 文なら 12 で十分)
KILDE_GUI_SELFTEST_TRANSCRIBE=12 KILDE_GUI_SELFTEST_OUTPUT=/tmp \
  KILDE_GUI_SELFTEST_AUDIO="device:BlackHole 2ch" \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: transcribeEnabled forced=true (config は変更しません)
#   selftest: playing kilde-selftest-speech-….aiff during recording
#   selftest: finished /tmp/kilde-yyyyMMdd-HHmmss.mp4 bytes=… — waiting for transcription…
#   selftest: transcription enqueued after recording finished (kilde-….mp4)
#   selftest: waiting phase=transcribing(…) …
#   selftest: transcribed sidecar=kilde-yyyyMMdd-HHmmss.md bytes=… keywords=… (exit 0)
# 4) 既定出力を元に戻し、caffeinate を止める (シェルを開いたままにするなら忘れずに)
SwitchAudioSource -t output -n "<手順 1 で控えた元のデバイス名>"
kill %1
```

キーワード照合は«喋った語が 1 語でも乗れば成功»の条件です。読み上げテキストと
キーワードは**日本語固定**です。セルフテストは認識言語をメモリ上で ja-JP に強制する
(`transcriptLocale forced=ja-JP` と出る。config は書き換えない) ので、端末の
«言語» 設定はそのままで構いません。`KILDE_GUI_SELFTEST_SPEECH_VOICE` は
«日本語テキストを読める音声» への代替指定です (Kyoko が無い環境で別の ja 音声に
変える。Samantha のような英語音声を指定してもテキストは日本語のままなので、
検証は成功しません)。

`KILDE_GUI_SELFTEST_POPOVER=close` を重ねると、**パネルを閉じた状態でも**
録画も文字起こしも完了することを検証します (issue #150 の受け入れ条件 —
TranscriptionCoordinator は AppDelegate 持ちでパネルに寿命がない):

```sh
KILDE_GUI_SELFTEST_TRANSCRIBE=12 KILDE_GUI_SELFTEST_OUTPUT=/tmp \
  KILDE_GUI_SELFTEST_AUDIO="device:BlackHole 2ch" KILDE_GUI_SELFTEST_POPOVER=close \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: popover shown=true / popover closed shown=false elapsed=…s /
#   transcribed … keywords=… popoverShown=false (exit 0)
```

**このセルフテストで「通った」にできないもの**: SpeechTranscriber の認識 «品質»
(«1 語でも一致» を成功条件にしているため、誤認識の率までは見ない) と、オフラインでの
モデル取得失敗と再試行 (録画なし版と同じ)。認識の確からしさは実機の目視確認に頼ります。

### 会議の自動録画の検知を確かめる (issue #197)

`KILDE_GUI_SELFTEST_MEETING=1` は録画せず、**会議の検知規則**と**カレンダーの予定との
突き合わせ・録画ファイル名からの題名の復元** (issue #393) を合成データで検証し、
続けて実機の観測 (マイクを使っているプロセスと、今検知される会議) を出して終わります。
合成データの全ケースが通れば終了コード 0、外れがあれば 1 (実機の観測は合否に含めません):

```sh
KILDE_GUI_SELFTEST_MEETING=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: meeting rule [PASS] Zoom: 会議ウィンドウを選ぶ (メインウィンドウは選ばない) expected=20 got=20
#   …
#   selftest: meeting supported=true
#   selftest: meeting audio us.zoom.xos pid=… input=true output=true   (会議中なら)
#   selftest: meeting detected app=Zoom window=… title=Zoom ミーティング exists=true
#   selftest: meeting failures=0 (exit 0)
```

会議に参加した状態で実行すると «その会議が検知されるか» をそのまま確かめられます。
`detected=none` のときは、`meeting audio` の行に会議アプリ (またはそのヘルパー) が
`input=true` で出ているかを見てください。出ていなければマイク側、出ていれば
ウィンドウのタイトル側 (画面収録の権限が無いと CGWindowList のタイトルが空になる) の問題です。

実際の自動録画 (検知 → 開始 → ウィンドウを閉じて停止 → ファイナライズ) は、
パネルの「会議の自動録画」を有効にして会議に参加し、退出して確かめます
(セルフテストの起動では監視を始めません — 検証中に実際の会議で録画が始まらないように)。

### 収録対象ウィンドウの分類を確かめる (issue #429)

`KILDE_GUI_SELFTEST_WINDOW_SERVICE=1` は録画せず、**ウィンドウ選択リストのタグと
`recording_start` の `window_service` 区分の元になる分類規則** (WindowService) を
合成データ (bundleID + タイトル) で検証し、続けて実機のウィンドウ一覧 (CGWindowList)
の分類結果を出して終わります。合成データの全ケースが通れば終了コード 0、外れがあれば
1 (実機の観測は合否に含めません):

```sh
KILDE_GUI_SELFTEST_WINDOW_SERVICE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: window service [PASS] Meet: Chrome のタブ (参加中) expected=google_meet got=google_meet
#   …
#   selftest: window service window=… bundle=com.google.Chrome title="Meet - …" service=google_meet   (実機の一覧)
#   selftest: window service failures=0 (exit 0)
```

会議・動画再生のウィンドウを開いた状態で実行すると、**パネルに付くタグが正しいか** を
そのまま確かめられます (会議 → 先頭、動画 → その次、に並び替えられることも
パネルを開いて目視確認)。区分の語彙 (`zoom` / `google_meet` / … / `other`) は
`WindowService` の列挙に閉じており、このセルフテストが «語彙が閉じていること»
(半角小文字英数字と `_` のみ) も機械的に縛ります — PRIVACY.md «利用統計» との整合です。
なお **画面収録の権限が無いと CGWindowList のタイトルが空になり**、Meet・YouTube・
動画配信のタグは付きません (Zoom / Teams / Webex は bundleID だけで付きます) —
会議の自動録画の節と同じ注意です。

### 録画ライブラリの検索を確かめる (issue #165)

`KILDE_GUI_SELFTEST_LIBRARY_SEARCH=1` は録画せず、**録画ライブラリの索引構築と
全文検索**を一時ディレクトリに合成した文字起こしサイドカー 100 件
(md 80 / json 8 / srt 4 / vtt 4 / txt 4) で検証し、実測時間を出して終わります。
**実録画を伴わない**ため、録画のスロット (権限・スピーカー) を占有しません
(並行する録画テストと同時に回せます)。合成データの全ケースが通れば終了コード 0:

```sh
KILDE_GUI_SELFTEST_LIBRARY_SEARCH=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library entries=100 build=0.084s search=0.002s
#   selftest: library OK: 索引構築が 1 秒以内 (0.084s)
#   selftest: library OK: «予算» が 20 件ヒット (実際 20 件)
#   …
#   selftest: library failures=0 (exit 0)
```

検証しているのは、録画 100 件の走査と既定名からの日時解析、5 形式のパース、
日本語 (2-gram 索引)・英語 (大文字小文字の同一視)・1 文字クエリの検索、
ヒット位置 (entry / セグメント / 開始時刻) の正しさです。
«ヒットしたセグメントから該当時刻へ再生» は実機で確認します:
パネルの「ライブラリ」からウィンドウを開き、録画を選んで文字起こしの行をクリックし、
**クリックした時刻から再生が始まること**を確かめてください。

«後から文字起こし・議事録を作成» (issue #321) も実機で確認します:
文字起こしの無い録画をライブラリで選ぶと詳細ペインに «文字起こしを作成» /
«議事録を作成» が出るので、押して **処理の進捗が出ること、完了後にライブラリを
開き直さなくても一覧・検索・詳細に文字起こしが出ること** を確かめてください。
使う設定 (出力形式・言語・テンプレート) は **押した時点のパネル設定** です
(«議事録» は文字起こし + 要約で、出力は .md。Apple Intelligence が無い環境では
«議事録を作成» が押せず、理由がツールチップに出ます)。文字起こし自体の
挙動 (モデル取得・進捗・サイドカーの書き出し) は設定パネルの
«後から文字起こし» (issue #147) と同じ経路で、`KILDE_GUI_SELFTEST_TRANSCRIBE`
(§「録画 → 文字起こし → 保存を確かめる」) がカバーします。

### ライブラリの «テキストに書き出す» を確かめる (issue #329)

`KILDE_GUI_SELFTEST_LIBRARY_EXPORT=1` は録画せず、**ライブラリの文字起こしの
テキスト書き出し**を一時ディレクトリに合成した 5 形式のサイドカー
(md (要約付き) / json / srt / vtt / txt) で検証し、終わります。
**実録画を伴わない**ため、録画のスロット (権限・スピーカー) を占有しません:

```sh
KILDE_GUI_SELFTEST_LIBRARY_EXPORT=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library-export OK: md から txt 形式を生成できる
#   selftest: library-export OK: json の既定のファイル名 (kilde-….txt)
#   …
#   selftest: library-export failures=0 (exit 0)
```

検証しているのは、どの形式のサイドカーからも同じ txt 形式
(`[HH:MM:SS] 本文` の 1 行 = 1 セグメント、議事録の要約は混ざらない) で
書き出せること、既定のファイル名が録画のベース名 + `.txt` であること、
ファイルへの原子的な書き込みです。**保存パネルの経路は実機で確認します**
(セルフテストは UI を出す `NSSavePanel` を回せないため):
ライブラリで録画を選び、«テキストに書き出す» を押して **`.txt` が選んだ場所に
書かれ、中身がライブラリ表示と同じ文字起こしであること** を確かめてください。
あわせて **検索語を入れて絞り込んだ状態で書き出し、ヒットしていない行も含めて
録画全体が書かれること** (書き出しは検索の影響を受けない) も確かめてください。

### ライブラリの «既存ファイルの取り込み» を確かめる (issue #416)

`KILDE_GUI_SELFTEST_LIBRARY_IMPORT=1` は録画せず、**取り込みの本体**
(コピー先の名前組み立て → 保存先へのコピー → 同一ファイルの再取り込み →
一覧への反映) と **ドロップの収集経路** (`LibraryImportCoordinator.handleDrop`
への NSItemProvider 直接呼び出し — 対応形式の混在ドロップと、1 件も読めない
ドロップの案内まで。実ドラッグの権限は実機確認) を一時ディレクトリで検証し、
終わります。
**実録画・実文字起こしを伴わない**ため、録画のスロットを占有しません:

```sh
KILDE_GUI_SELFTEST_LIBRARY_IMPORT=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library-import OK: 再取り込みは既存のファイルを返す
#   selftest: library-import OK: 同名の別ファイルがあるときは -2 に退避する
#   selftest: library-import OK: 対応形式 2 件だけを取り込む (実際 2 件)
#   selftest: library-import OK: 1 件も読めないドロップの案内が出る
#   …
#   selftest: library-import failures=0 (exit 0)
```

あえて `temporaryDirectory` (`/var/folders/…`) で検証するのは、このパスが
symlink 祖先を持つため «取り込みの戻り値 == 一覧の走査 (contentsOfDirectory) の
URL» が表記の揺れ (`/var/…` と `/private/var/…`) で一致しなくなる環境だからです —
取り込みが **走査結果の表記をそのまま使う** (`performImport` の listedDirectory —
コピー先を一覧と同じ表記で組む) 設計であることを実証します (揃っていないと取り込み直後の選択・処理中表示が一覧と噛み合わ
なくなります)。**NSOpenPanel とドロップの UI 経路は実機で確認します**
(セルフテストは UI を出せないため): ライブラリで «ファイルを取り込む…» から
**音声ファイル (m4a 等) と、音声トラック付きの動画ファイル (mov / mp4) の両方を**
選び、**コピー → «文字起こし中» → サイドカー出力 → 一覧・検索に出ること**
(動画は音声トラックから文字起こしされること)、同じファイルをもう一度選んで
**重複ができないこと** (ファイル名と容量が同じ既存の取り込みは «取り込み済み»
とみなす判定)、ライブラリウィンドウへのドロップでも同じ結果になることを
確かめてください。
ドロップは特に **App Store (KildeGUI-AppStore) ビルド** でも確かめる —
ドロップしたファイルの読み取りはサンドボックスの drag-and-drop 権限に
依存するためです。

### ライブラリの «ゴミ箱に入れる» を確かめる (issue #523)

`KILDE_GUI_SELFTEST_LIBRARY_DELETE=1` は録画せず、**録画の整理 (ゴミ箱移動) の
本体** (伴走ファイルの収集 → 録画 + サイドカー一式のゴミ箱移動 →
一覧と Spotlight の差分から消える) を一時ディレクトリに合成した録画と
サイドカーで検証し、終わります。**実録画を伴わない**ため、録画のスロットを
占有しません:

```sh
KILDE_GUI_SELFTEST_LIBRARY_DELETE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library-delete OK: 伴走ファイルはサイドカー一式だけ (実際 ["kilde-20270102-030405.json", "kilde-20270102-030405.md", "kilde-20270102-030405.srt", "kilde-20270102-030405.txt", "kilde-20270102-030405.vtt"])
#   selftest: library-delete OK: 録画本体は伴走ファイルに含まれない (moveToTrash の recording と重複させない)
#   selftest: library-delete OK: kilde-20270102-030405-2.json は «-2.m4a (別録画) のサイドカー» なので伴走に含めない
#   selftest: library-delete OK: この録画のサイドカー (書き出し含む) もフォルダから消える
#   selftest: library-delete OK: 別録画 (-2.m4a) が主張するサイドカー (-2.json) は残る
#   selftest: library-delete OK: 消えた録画 A が Spotlight の削除対象になる
#   selftest: library-delete OK: 録画本体の失敗ではサイドカーに触らない (試行 1 件)
#   selftest: library-delete OK: 二重録画が無ければ枝番サイドカーは伴走に含まれる (実際 ["kilde-20270106-070809-2.json"])
#   …
#   selftest: library-delete failures=0 (exit 0)
```

セルフテストのゴミ箱は **実環境のゴミ箱ではなく移動先ディレクトリへの
`moveItem` に差し替えたもの** です (`LibraryRecordingCleanup.Trasher` の注入点)。
`FileManager.trashItem` 自体は **`KILDE_GUI_SELFTEST_LIBRARY_DELETE_TRASH=1` で
実検証できます** — ユーザーに見える Movies へダミー録画 (64 バイト) を 1 件
作り、`systemTrasher` (実 trashItem) でゴミ箱へ移して終わります。
**ダミーファイルはゴミ箱に残ります** (アプリからは元に戻せないため、
実行後に Finder で戻すか消してください)。サンドボックス (MAS ビルド) 下での
«システムが移動を仲介する» 挙動の確認に使います:

```sh
# 実行するのは **App Store ビルド (KildeGUI-AppStore)** — サンドボックスの
# 有効なビルドで意味がある検証のため。例: Debug のアーカイブ生成物
MAS_APP=~/Library/Developer/Xcode/DerivedData/KildeGUI-*/Build/Products/Debug/KildeGUI.app
KILDE_GUI_SELFTEST_LIBRARY_DELETE_TRASH=1 "$MAS_APP/Contents/MacOS/KildeGUI"
# → selftest: library-delete-trash OK: ~/Movies のファイルをゴミ箱へ移動できた (kilde-…-selftest-trash.mov → /Users/<ユーザー>/.Trash/kilde-…-selftest-trash.mov, reachable=true)
#   selftest: library-delete-trash NOTE: ダミーファイルはゴミ箱に残っています — 復元・削除は Finder でお願いします
```

«カスタム保存先 (security-scoped bookmark 経由) の録画をゴミ箱へ移せるか» と
**UI を伴う経路** (確認ダイアログ・一覧からの消える感じ・プレイヤーの停止) は
実機で確認します:
ライブラリで録画を選び、詳細ペイン右上の «ゴミ箱に入れる» (または一覧の
右クリック) から **確認ダイアログが出て、実行後に一覧から消え、
再生中だったら音が止まり、Finder の «ゴミ箱に戻す» で復元できること** を
確かめてください。文字起こしが進行中の録画は «ゴミ箱に入れる» が押せません
(ツールチップに理由が出ます)。関連ファイル (同じ名前の .json / .md / .txt /
.srt / .vtt と枝番) が一緒に移ることも Finder で確認してください
(同じ名前の **録画形式** のファイル、たとえば `-2.m4a` は一緒に移りません)。
`-2.m4a` のような «枝番 stem の別録画» があるとき、その録画のサイドカー
(`-2.json`) は «そちらの録画のもの» として残ります — 消した録画の代わりに、
残った録画が文字起こしを失わないためです (二重録画が無ければ `-2.json` は
通常どおり一緒に移ります)。同じ stem の二重録画 (mov と取り込み音声の m4a の
ペア) が枝番サイドカーを共有するときも同じで、残る側の録画の文字起こしを
優先して残します。

### ライブラリの «名前を変更» を確かめる (issue #532)

`KILDE_GUI_SELFTEST_LIBRARY_RENAME=1` は録画せず、**録画の整理 (リネーム) の
本体** (名前の検証 → 事前の衝突検査 → 録画 + サイドカー一式のリネーム →
一覧と Spotlight の差分に «旧名の削除 + 新名の追加» として現れる) を
一時ディレクトリに合成した録画とサイドカーで検証し、終わります。
**実録画を伴わない**ため、録画のスロットを占有しません:

```sh
KILDE_GUI_SELFTEST_LIBRARY_RENAME=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: library-rename OK: 伴走ファイルは «exact-stem のサイドカー一式» (別録画の枝番サイドカーを含まない) (実際 ["kilde-20270102-030405.json", "kilde-20270102-030405.md", "kilde-20270102-030405.srt", "kilde-20270102-030405.txt", "kilde-20270102-030405.vtt"])
#   selftest: library-rename OK: 録画本体が新しい stem になる (拡張子と «kilde-» 接頭辞を保つ)
#   selftest: library-rename OK: 旧名が Spotlight の削除対象になる
#   selftest: library-rename OK: 新名が Spotlight の索引対象になる (title = 接頭辞ごとの新しい stem)
#   selftest: library-rename OK: 枝番サイドカーは «kilde-新しい名前-2.json» に移る (枝番と接頭辞を保つ) (実際 ["kilde-枝番会議-2.json", "kilde-枝番会議.mov"])
#   selftest: library-rename OK: 接頭辞なしの入力には «kilde-» を付けて返す (実際 «kilde-定例会議»)
#   selftest: library-rename OK: 移動先の stem 衝突は conflict で拒否する (conflict が返る)
#   selftest: library-rename OK: 衝突のときは 1 件もリネームを試みない (試行 0 件)
#   selftest: library-rename OK: 録画本体の失敗ではサイドカーに触らない (試行 1 件)
#   …
#   selftest: library-rename failures=0 (exit 0)
```

セルフテストのリネームは **実環境の保存先に触れない** よう、
`Renamer` を «同じディレクトリ内への moveItem» に差し替えたものです
(`LibraryRecordingRename.Renamer` の注入点)。`FileManager.moveItem` 自体と
サンドボックス下での «movies.read-write の範囲内の移動» は
**`KILDE_GUI_SELFTEST_LIBRARY_RENAME_REAL=1` で実検証できます** —
ユーザーに見える Movies へダミー録画 (64 バイト) を 1 件作り、
`systemRenamer` (実 moveItem) でリネームしてから、
0.36.0 の整理導線 (`systemTrasher`) でゴミ箱へ移して終わります。
**ダミーファイルは (リネーム後の名前で) ゴミ箱に残ります** (アプリからは
元に戻せないため、実行後に Finder で戻すか消してください):

```sh
# 実行するのは **App Store ビルド (KildeGUI-AppStore)** — サンドボックスの
# 有効なビルドで意味がある検証のため。例: Debug のアーカイブ生成物。
# 代入の中では glob が展開されないため、`ls -d … | head -1` で実パスを
# 取ってから使う («$MAS_APP» を引用したまま使うと «*» が残って起動に失敗する)
MAS_APP=$(ls -dt ~/Library/Developer/Xcode/DerivedData/KildeGUI-*/Build/Products/Debug/KildeGUI.app | head -1)
echo "$MAS_APP"   # 目的の App Store ビルド (Sparkle を含まない KildeGUI-AppStore) か確認する
KILDE_GUI_SELFTEST_LIBRARY_RENAME_REAL=1 "$MAS_APP/Contents/MacOS/KildeGUI"
# → selftest: library-rename-real OK: Movies 内のリネームができた (kilde-…-selftest-rename….mov → kilde-…-selftest-rename…-renamed.mov → ゴミ箱 kilde-…-renamed.mov)
#   selftest: library-rename-real NOTE: ダミーファイルはゴミ箱に残っています — 復元・削除は Finder でお願いします
```

**UI を伴う経路** (入力ダイアログ・リネーム後の選択の維持・案内文) は実機で
確認します: ライブラリで録画を選び、詳細ペイン右上の «名前を変更» (または
一覧の右クリック) から **現在の名前 (拡張子なし) が入力済みのダイアログが出て、
新しい名前を入れて実行すると、一覧・詳細・検索が新しい名前に切り替わり、
選択がリネーム後の録画に維持されること** を確かめてください。
**«kilde-» の接頭辞はリネームでも保たれます** — ライブラリの一覧対象は
«kilde- 接頭辞 + 録画形式» (保存先の ~/Movies にはユーザー自身の動画も
眠るため、kilde の産物だけを見る契約) で、接頭辞を外すとその録画が
一覧・«最近の録画»・Spotlight から消えてしまうためです
(«接頭辞ごと入力した» 場合は打ったとおりの名前に整わります)。
関連ファイル (同じ名前の .json / .md / .txt / .srt / .vtt と枝番) の名前も
一緒に変わること、拡張子が変わらないことを Finder で確認してください。
**移動先の名前と衝突する名前** («同じ stem のファイルがフォルダにある») を
入れると、**何も変わらずに** «同じ名前のファイルがあるため名前を変更できません»
が出ます。空の名前・`/` や `:` を含む名前・先頭が `.` の名前も、実行時に
案内が出て止まります。文字起こしが進行中の録画は «名前を変更» が押せません
(ツールチップに理由が出ます)。**録画中の録画** も «名前を変更» «ゴミ箱に入れる»
が押せません — 録画を始めて、その録画がライブラリの一覧に現れた状態で
ボタンが無効になることと、ツールチップに «録画中» の理由が出ることを
確認してください。リネームの進行中は、詳細ペインの «文字起こしを作成»
«議事録を作成» «再試行» も押せなくなります («旧名のファイルを処理する
ジョブ» を作らないため)。Spotlight で新しい名前が引けることの確認は
«すぐには出ないことがある» (既存の差分同期が次の同期で反映する) ので
気長に待ってください。

### 設定の引き継ぎ (録画開始時の保存 → 次回起動時の復元) を確かめる (issue #345 / #372)

`KILDE_GUI_SELFTEST_CONFIG_SAVE=1` は録画せず、**設定の引き継ぎ**を検証し、終わります。
**実録画を伴わない**ため、録画のスロット (権限・スピーカー) を占有しません
(並行する録画テストと同時に回せます)。**実設定には触れない隔離テスト**です —
config.json は `ConfigStore.directory` を一時ディレクトリへ差し替えて検証し
(実 `~/.kilde/config.json` は読み書きしない)、収録対象の UserDefaults も
**別スイートを注入する**ため実 `UserDefaults.standard` (`lastCaptureTarget` —
window の保存先と 0.16.x からの移行元) も読み書きしません。
さらにセルフテスト起動では、AppDelegate が持つ本来の `RecordingSetup` の生成
(selftest 本体より先に走る) で**移行を実行しない** (`SelfTest.isActive` で抑止)
ため、テストの起動自体が実設定を書き換えることもありません。
退避・復元の処理は持たず、そもそも実ファイルに届かないのが設計です:

```sh
KILDE_GUI_SELFTEST_CONFIG_SAVE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: config-save OK: 保存が無い状態の captureMic はオフ
#   selftest: config-save OK: 音声ソースが --audio と同じ文字列表現で保存される (…)
#   selftest: config-save OK: outputDirectory は書き換えない (bookmark に任せる)
#   selftest: config-save OK: 収録対象が config.json (`defaultTarget`) へ保存される
#   selftest: config-save OK: 復元: 収録対象が音声のみ (capture source selector — ユーザー報告の修正)
#   selftest: config-save OK: persist を呼ばない変更は config.json に漏れない
#   selftest: config-save OK: 移行: 0.16.x の audioOnly が config (`defaultTarget`) へ取り込まれる
#   …
#   selftest: config-save failures=0 (exit 0)
```

検証しているのは、`persistSessionDefaults` の config.json への反映
(音声ソースは `--audio` と同じ文字列表現、トラック方針、文字起こしのトグル、
収録対象の `defaultTarget`。**outputDirectory を書かない**ことも)、収録対象の
保存と復元 (display / audioOnly は config 経路、window は UserDefaults 経路。
`RecordingSetup.init` = 再起動後と同じ経路で作り直して確かめる)、
0.16.x が UserDefaults に保存した display / audioOnly の移行
(config へ一度だけ取り込んで消す / config 優先 / window は取り込まない /
未知の形式は消す / 壊れた config では移行しない)、
無効になったディスプレイ番号・windowID を復元しないこと、
«persist を呼ばない変更は漏れない» こと (受け入れ条件
«録画を開始しないまま終了した場合、開始していない構成は保存されない» の検証) です。

**このセルフテストで「通った」にできないもの**: 実際の録画開始経路
(ボタン・グローバルホットキー) から保存が呼ばれること。実録画が要るため実機で
確認します — パネルで構成を変えて録画を開始 → アプリを終了 → 起動し直して
**前回の構成 (収録対象・音声・トラック方針・文字起こし) が選択された状態で
パネルが開くこと** を確かめてください。保存先は MAS 版が bookmark 経由、
直接配布版は «既定値として保存» ボタンで復元されます。

### 利用統計・クラッシュレポートのオプトアウト設定を確かめる (issue #435)

`KILDE_GUI_SELFTEST_TELEMETRY=1` は録画せず、**«アプリの利用統計とクラッシュレポートを
送信する» の設定**を検証し、終わります。**実録画を伴わない**ため、録画のスロット
(権限・スピーカー) を占有しません。**実設定には触れない隔離テスト**です —
設定の保存先 (`UserDefaults` のキー `usageTelemetryEnabled`) は**別スイートを注入**して
検証するため、実 `UserDefaults.standard` は読み書きしません。Firebase は初期化しません
(セルフテスト起動では `AppDelegate.sendsUsageToFirebase` が常に false)。

```sh
KILDE_GUI_SELFTEST_TELEMETRY=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: telemetry OK: キーが無ければオン (既定)
#   selftest: telemetry OK: セルフテスト中は設定に依らずゲートが閉じる
#   selftest: telemetry OK: 設定オフでゲートが閉じる (次回起動で configure() を呼ばない条件)
#   selftest: telemetry OK: 再読込でもオフが残る (永続化)
#   selftest: telemetry OK: applyToFirebase は未初期化の Firebase を初期化しない
#   …
#   selftest: telemetry failures=0 (exit 0)
```

検証しているのは、`TelemetryPreferences` の «キーが無ければオン» (既存ユーザーが
アップデート直後にオフ扱いにならないこと)、オフ / オンの保存と再読込、起動時のゲート
`AppDelegate.usageReportingPermitted` が設定オフとセルフテストの両方で閉じること、
Firebase 未初期化で `applyToFirebase` が何もせず落ちないこと (`Crashlytics.crashlytics()`
を `configure()` 前に呼ばないガード) です。

**このセルフテストで「通った」にできないもの**: Release 構成で実際に `FirebaseApp.configure()`
が抑止されること (Debug では `sendsUsageToFirebase` が常に false のため、純関数部分
`usageReportingPermitted` で代替)、および初期化済み Firebase に対する
`setAnalyticsCollectionEnabled` / `setCrashlyticsCollectionEnabled` の呼び出しと、
«オンに戻す» 経路 (AppDelegate.startUsageReporting の isLaunch == false) での
`deleteUnsentReports()`。実機では Release ビルド (sign.sh / appstore-archive.sh の
成果物) でパネルの «プライバシー» をオフにし、Console.app で `FirebaseAnalytics` の
サブシステムに Analytics の収集停止を示すログが出ることを確かめてください (文言は SDK の
バージョンで変わるため、実機で観測した文言をここに追記する)。オフのまま再起動して、
`FirebaseApp.configure()` 由来の Firebase の初期化ログが**出ない**ことを確かめてください (Crashlytics の収集停止は SDK の仕様で**次回の起動から** —
`setCrashlyticsCollectionEnabled` の効き方の非対称は TelemetryPreferences のコメント)。

最後に **«オンに戻す» 経路** (この PR で最も壊れやすい `deleteUnsentReports()` の実行
条件 — 起動時オフ → 再起動せずにオンへ戻した場合のみ削除) を確かめてください:
設定オフのまま起動 → パネルでオンに戻す → Firebase の初期化が走ること、かつ
オフの間に残った未送信のクラッシュ報告が削除されること (Crashlytics の
`checkForUnsentReports` で未送信が無くなる、または Firebase コンソールに届かない)。
同一セッション内で オフ → オン と切り替えた場合は削除されない点にも注意してください
(そのセッションの起動時に自動収集が有効だったため — AppDelegate.startUsageReporting
のコメント)。

### 録画の失敗・中止の計測を確かめる (issue #715)

`KILDE_GUI_SELFTEST_RECORDING_FAILURE=1` は録画せず、**«録画を始めたあとに完了へ至ら
なかったセッション» の計測** (`recording_fail` / `recording_cancel` — 文字起こしの
`transcription_fail` / `transcription_cancel` と同じ «キャンセルは失敗に数えない» の
分割) の判定規則を検証し、終わります。**実録画を伴わない**ため、録画のスロット
(権限・スピーカー) を占有しません。Firebase は初期化しません (送信そのものは
`UsageAnalytics.log` のゲートと実機の Firebase コンソールで確認するもの)。

```sh
KILDE_GUI_SELFTEST_RECORDING_FAILURE=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: recording failure OK: permission.denied → permission_denied (定めた語彙に一致)
#   …
#   selftest: recording failure OK: 停止フラグなし + writerFinishFailed → failed(writer_failed)
#   selftest: recording failure OK
```

検証しているのは、`UsageAnalytics.recordingFailureKind` が **エラーコードだけ** を見て
`KilError.Code.allCases` の全コードを語彙 (`RecordingFailureKind` — 12 種) に写像する
こと (既知のコードは期待する種別と 1 対 1 で照合し、将来の新コードは `engine_error` に潰る。
文面と context (パス・デバイス名) を変えても種別が変わらない — エラーコードだけを見る — ことも確かめる)、`.permission` / `.deviceNotFound` / `.failed`
(payload 付きのエラー表現) も同じ写像を通ること、語彙が定めた 12 種と集合一致し
«cancelled» を含まないこと、`RecordingFailureOutcome.classify` の «準備中の停止は
cancelled» (根拠は RecordingController の通知の抑止と同じ —
`stopRequestedDuringPreparation` とエンジンの `recorder.cancelledDuringPreparation`。
ただし書きかけのファイルを消せなかった `recorder.stopLeftOverwritingFile` は停止フラグが
あっても `output_file_failed` として失敗に数える)、
`RecordingFailureReporter` の «1 セッション 1 回» (beginSession の前とセッション内
2 回目以降の report は送らず、送られた outcome と duration が渡した値と一致すること)
です。

**このセルフテストで「通った」にできないもの**: 実際の録画失敗経路 (権限を外す・
ディスクを満杯にする等の実録画) での発火と、GA4 側での `error_kind` の集計。
実機の失敗経路は録画セルフテスト (RECORD) と実環境で確認してください。

### 録画の失敗時の回復の案内を確かめる (issue #720)

`KILDE_GUI_SELFTEST_RECORDING_RECOVERY=1` は、**録画に失敗したときにパネルへ出す
回復の案内** (`RecordingRecoveryGuidance` と `RecordingController.failureGuidance` / 失敗表示の文面) を
検証し、終わります。失敗通知の本文はパネルと同じ文面を渡しているだけで、通知の配信そのものは
このセルフテストでは確かめません (`notifier` は未設定。通知は `KILDE_GUI_SELFTEST_NOTIFY` と実機で確認)。権限ダイアログ・
キャプチャ・ファイルの書き込みを伴わないため、録画のスロット (権限・スピーカー) を
占有しません。Firebase は初期化しません (計測の送信先は記録用のクロージャに差し替える)。

```sh
KILDE_GUI_SELFTEST_RECORDING_RECOVERY=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: recording recovery OK: permission.denied: 種別は計測の写像と一致 (permission_denied)
#   …
#   selftest: recording recovery OK: Controller (中止): 計測は recording_cancel 側へ 1 回だけ (実際 [...cancelled])
#   selftest: recording recovery OK
```

検証しているのは、`KilError.Code.allCases` の全コードで案内の種別が計測と同じ写像
(`UsageAnalytics.recordingFailureKind`) に一致し、案内文にエラーの文面・context (パス・
デバイス名・bundleID・CLI 向けの `kilde doctor`) を含まないこと、種別ごとの導線 (権限 →
その録画で使った方のシステム設定、対象・デバイス → 選び直し、保存先の問題 → 保存先の変更、
再試行) が期待どおりで 12 種の案内文がすべて異なること、準備中に利用者が止めたもの
(失敗通知を抑止する «中止») は従来の表示のまま案内を出さず、部分ファイルの 1 行が従来と
同じ条件・文面で付くこと。最後に実際の `RecordingController` で、エンジンが権限確認より
前に弾く構成 (音声のみ + 領域指定 = `recorder.optionConflict`) の録画を始め、失敗では
案内つきの表示と `recording_fail` 側 1 回、準備中に止めた場合は従来の表示・案内なしと
`recording_cancel` 側 1 回になることを確かめます。`-AppleLanguages "(en)"` を付けて
起動すると英語の案内文になることも確認できます。

### フォローアップの下書き (第二弾 Pro) の下準備を確かめる (issue #464)

`KILDE_GUI_SELFTEST_FOLLOWUP=1` は録画せず、**フォローアップの下書き (第二弾 Pro —
issue #464)** の GUI 側の下準備を検証し、終わります。エンジンのゲート
(`FollowupComposer.compose` — 権利なしは `licenseRequired`、nil = CLI 経路は素通り)、
議事録 .md からの要約復元 (`TranscriptFormatter.parseSummary` の往復 — .md 以外は
対象外・要約節なしは «無効» 扱い)、ボタンの有効条件 (Apple Intelligence と Pro 権利の
優先順位)、コピー全文の組み立て、`followup_*` 計測イベントが Firebase 未初期化で
落ちないことの 14 項目です:

```sh
KILDE_GUI_SELFTEST_FOLLOWUP=1 "$APP/Contents/MacOS/KildeGUI"
# → selftest: followup PASS: engine gate fires for .none
#   …
#   selftest: followup PASS=14 FAIL=0 (exit 0)
```

`KILDE_GUI_SELFTEST_FOLLOWUP_LIVE=1` を併せて指定すると、最後に**実モデル**
(Apple Intelligence) での下書き生成をメール / チャット両スタイルで走らせ、件名と
本文を標準出力に出します (生成物の中身の品質は目視確認)。Apple Intelligence が
使えない環境ではこの部分だけ SKIP し、失敗に数えません:

```sh
KILDE_GUI_SELFTEST_FOLLOWUP=1 KILDE_GUI_SELFTEST_FOLLOWUP_LIVE=1 \
  "$APP/Contents/MacOS/KildeGUI"
# → selftest: followup LIVE (email) subject: 週次定例：…
#   (本文)
#   selftest: followup PASS=16 FAIL=0 (exit 0)
```

**このセルフテストで「通った」にできないもの**: ライブラリの詳細画面のボタン配置や
シートの見た目 (手動確認)、MAS ビルドでの Pro 購入後の実際の導線 (実機の sandbox で
確認 — `KILDE_GUI_SELFTEST_PRO=1` と同じ線引き)。

### カスタム指示 (第三弾 Pro — issue #472) の下準備を確かめる

`KILDE_GUI_SELFTEST_COMPOSER_INSTRUCTIONS=1` は録画せず、**カスタム指示**
の GUI 側の下準備を検証し、終わります。`RecordingSetup.mapComposerInstructions`
の写像 («実質空» は nil、強調ポイントの改行分割 — UserDefaults を触らず純粋関数
で検証する) と、エンジンの 2 段目ゲート (kilde-cli-swift#139 — 非空の指示は
`customInstructions` の権利が無いと `licenseRequired`、«実質空»・MAS 相当の権利・
課金対象外の nil では通る) の 7 項目です:

```sh
KILDE_GUI_SELFTEST_COMPOSER_INSTRUCTIONS=1 "$APP/Contents/MacOS/KildeGUI"
#   …
#   selftest: composer-instructions 7/7 passed (exit 0)
```

**このセルフテストで「通った」にできないもの**: 指示が生成結果に実際に反映される
こと (Apple Intelligence が有効な実機で確認 — `FOLLOWUP_LIVE` と同じ線引き)、
設定パネルのセクションの見た目 (手動確認)。


### 検証時の環境の注意

> 画面がロックされている、または**ディスプレイが消灯している**間は
> SCK がフレームを出しません。録画は成功 (exit 0) するのに `kilde inspect` が `duration=0.00s` に
> なります (CLI も同じ)。実録画の検証はロックを解除してから行ってください。
> **消灯対策は「起こす」と「消させない」の 2 段構え**です — `caffeinate -dims` は自動消灯を
> 止めるだけで、**すでに消えているディスプレイは起こしません**。録画を始める前に
> `caffeinate -u -t 1` で起こし、続けて `caffeinate -dims -w $$ &` で保持します
> (消えたまま録ると、1 フレームも来ないまま録画時間だけが過ぎ、出力ファイルすら作られません)。
> ロック画面はこの方法では解除できないので、人手でのロック解除が必要です。また、蓋を閉じたクラムシェル運用で既定出力が内蔵スピーカーだと、
> `afplay` が `AudioQueueStart failed (-66681)`、SCK のシステム音声が `-3818` で失敗します。
> 既定出力を外部スピーカーや BlackHole ループバックに変えてから検証してください。

> **マイクのエンタイトルメント**: Hardened Runtime 下でマイク・入力デバイスを使うには
> `com.apple.security.device.audio-input` が必要です (`gui/Resources/KildeGUI.entitlements`)。
> 欠けるとエラーもクラッシュもなく無音のトラックになります。GUI にはマイクの TCC 権限も
> 別途必要です (初回の録画開始時にダイアログが出る)。

> **GUI にも権限が必要**: ディスプレイ/ウィンドウ一覧には画面収録権限が要ります
> (CLI とは別プロセスなので、CLI に許可があっても別途付与が必要)。
> システム設定 → プライバシーとセキュリティ → 画面とオーディオを収録 に
> KildeGUI を追加し、**アプリを再起動**してください (画面収録権限はプロセスの
> 再起動で有効化 — CLI の `doctor` と同じ仕様)。未付与の間はオーディオ機器
> 一覧のみ表示され、パネルには権限の案内が出ます (issue #19)。
> 音声のみ + マイク/入力デバイスの録音は画面収録権限なしでも開始できます。

> **開発用署名証明書 (kilde-dev)**: TCC 権限はコード署名でアプリを識別するため、
> ad-hoc 署名のビルドでは権限のトグルが再起動のたびに外れることがある。
> `gui/project.yml` は `kilde-dev` という名前の自己署名コード署名証明書で署名する
> 設定にしてある。無い場合はキーチェーンアクセス → 証明書アシスタント →
> 「証明書を作成」で以下のように作成する:
>
> - 名前: `kilde-dev` / 認証タイプ: 自己署名ルート / 「デフォルトを上書き」✅
> - 有効期間: 3650 日 / 拡張キー使用: **コード署名** / 鍵: RSA 2048 (既定)
> - 作成先: ログインキーチェーン

> 補足: ローカル署名ビルド (kilde-dev) や Xcode の実行では、コンソールに
> `com.apple.linkd.autoShortcut` への接続エラーや "Error registering app with
> intents framework" が出ることがあります。これは App Shortcuts (AppIntents,
> issue #167) の登録まわりのシステムサービス接続のノイズで、ショートカットの
> 実行自体には影響しません (正式な Developer ID 署名では出なくなる見込みです)。

> **Sparkle (GUI 自動更新、issue #122)**: Debug ビルドは
> `SUEnableAutomaticChecks=false` を UserDefaults に書き込みます —
> 開発機が実フィード (`releases/latest/download/appcast.xml`) を定期的に見に
> いかないようにするため (SU* キーは UserDefaults が Info.plist より優先される。
> キー名は Sparkle 2 の `SUEnableAutomaticChecks` — Sparkle 1 の
> `SUAutomaticallyChecksForUpdates` は効かない)。
> **issue #217 以前の Debug ビルド (バンドル ID 分離前) はこの本番ドメインに
> 書いていた**ため、Release ドメインに残った値は Release ビルドにも効きます。
> 開発が終わったら開発機を
> 出荷時状態に戻す後始末として削除します。なお**手動の更新チェック**
> (ポップオーバーの「アップデートを確認」) はこの値に関係なく動く —
> 削除し忘れても手動チェックの成否には影響せず、影響するのは自動チェックだけ:
>
> ```sh
> defaults delete com.takezou621.KildeGUI SUEnableAutomaticChecks
> ```
>
> なお Debug ビルドの UserDefaults は issue #217 以降、バンドル ID 分離により
> **`com.takezou621.KildeGUI.dev` ドメイン**に書かれます (`gui/project.yml` の
> `settings.configs.Debug`)。上の削除コマンドは Release ビルドと同じドメイン
> (`com.takezou621.KildeGUI`) に残った値の後始末用です。Debug ビルド側の
> 値を見る・消すときは `.dev` を付けたドメインを使ってください:
>
> ```sh
> defaults delete com.takezou621.KildeGUI.dev SUEnableAutomaticChecks
> ```
>
> ダウンロード〜再起動までの E2E をリリース前に確認したいときは、フィードを
> ローカルに差し替えられます (同じく UserDefaults が優先されるのを利用)。ただし
> この E2E は**リリース版 (Developer ID 署名) のコピーで行う**ものなので、
> ドメインは本番のままです:
>
> ```sh
> # ローカル HTTP サーバ (appcast.xml と DMG を置く) を立てて差し替え
> defaults write com.takezou621.KildeGUI SUFeedURL http://127.0.0.1:8000/appcast.xml
> # 確認が終わったら戻す (Info.plist の値へ戻る)
> defaults delete com.takezou621.KildeGUI SUFeedURL
> ```
>
> 鍵と appcast の運用は docs/RELEASE.md §5、録画中の再起動待ちの設計は
> docs/DESIGN.md §9 を参照してください。

### App Store 配布ビルド (KildeGUI-AppStore) のビルドと検証 (issue #126)

App Store 申請用のサンドボックスビルドは、通常の KildeGUI スキームとは別の
`KildeGUI-AppStore` スキームで行います (`gui/project.yml` の同名ターゲット。
Sparkle 無し・App Sandbox 有効 — 詳細は docs/RELEASE.md §7):

```sh
cd gui && xcodegen
# **最初のビルドから -derivedDataPath を付ける** — PRODUCT_NAME が直接配布版と同じ
# KildeGUI のため、標準 DerivedData を使い回すと以前の Sparkle.framework が成果物に
# 残ることがある (下の説明も参照)
xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI-AppStore \
  -configuration Debug build CODE_SIGNING_ALLOWED=NO -derivedDataPath /tmp/kilde-mas
# CODE_SIGNING_ALLOWED=NO は **コンパイル確認のみ** — 署名と entitlements の埋め込みが
# 行われないため、App Sandbox の実行時挙動はこのビルドでは検証できない。
# サンドボックス下の動作は下の ad-hoc 署名ビルドで確かめる
# 両スキームを触ったときは **どちらも** ビルドを通すこと。#if APPSTORE の
# 分岐漏れ (import Sparkle の位置など) は通常ビルドでは検出できない
```

**DerivedData を分離する** — PRODUCT_NAME が直接配布版と同じ KildeGUI のため、
共通の DerivedData を使い回すと以前の KildeGUI ビルドの Sparkle.framework が
成果物に残ることがある (`scripts/release/appstore-archive.sh` は分離済みの
`-derivedDataPath` を使う。手動ビルドは上のコマンドのように
`-derivedDataPath /tmp/kilde-mas` を付ける)。

サンドボックス下での実録画を確かめるときは、セルフテストの保存先を
**`~/Movies` 配下**にします。サンドボックスでは tmp やホーム直下には書けず、
書けるのはアプリコンテナ・`~/Movies` (entitlement)・NSOpenPanel で選んだ場所だけです:

**署名の選び方** — 2 つのコマンドは同じではありません。`kilde-dev` 証明書がある環境では
そちらを使ってください。ad-hoc 署名は TCC がビルドのたびにアプリを別物と見なすため、
画面収録・マイクの許可を再起動のたびに付け直すことになります (cubic レビュー指摘。
§3 の kilde-dev 作成手順を参照):

```sh
# (A) kilde-dev 証明書がある環境 — project.yml の既定のまま署名する。TCC が安定する
xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI-AppStore -configuration Debug build \
  -derivedDataPath /tmp/kilde-mas

# (B) 証明書が無い環境 — ad-hoc + Hardened Runtime オフでローカル起動だけ可能にする
#     (App Sandbox 自体は entitlement なので ad-hoc でも有効。TCC の許可は毎回付け直し)
xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI-AppStore -configuration Debug build \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO \
  -derivedDataPath /tmp/kilde-mas

mkdir -p ~/Movies/kilde-selftest
KILDE_GUI_SELFTEST_RECORD=3 KILDE_GUI_SELFTEST_AUDIO=none \
  KILDE_GUI_SELFTEST_OUTPUT="$HOME/Movies/kilde-selftest" \
  /tmp/kilde-mas/Build/Products/Debug/KildeGUI.app/Contents/MacOS/KildeGUI
# → selftest: finished /Users/<you>/Movies/kilde-selftest/kilde-… (exit 0)。
#   拡張子は設定に従う (format=mov や ProRes 退避なら .mov)。**finished に表示された
#   パスをそのまま使う** — kilde-*.mp4 の glob だと .mov を取りこぼす
```

**保存先が «ユーザーから見えるパス» になっていることを確かめる** — サンドボックス下の
`FileManager.urls(for: .moviesDirectory, …)` はコンテナ内の Movies を返すため、そのまま
使うと録画がユーザーからアクセスできない場所に落ちます (App Store 審査 Guideline
2.4.5(i) でのリジェクト理由。CLAUDE.md §5.17)。既定の保存先は **まっさらなコンテナ**
でしか確かめられない (config と bookmark が残っていると前回の選択が復元される) 一方、
シェルから他アプリのコンテナは TCC で触れません。**バンドル ID を変えたビルド**で
新しいコンテナを作って確認します:

```sh
set -o pipefail   # grep の 0 で «セルフテストが落ちた» を見逃さない (cubic レビュー指摘)
# **バンドル ID は実行のたびに変える。** 同じ ID で再実行すると前回のコンテナに残った
# config と bookmark が復元され、«新しいコンテナの既定値» を確かめられない
# (シェルからは他アプリのコンテナを TCC で消せないので、消すより変えるほうが確実)
SBID="com.takezou621.KildeGUI.sbcheck$(date +%H%M%S)"
xcodebuild -project KildeGUI.xcodeproj -scheme KildeGUI-AppStore -configuration Debug build \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
  PRODUCT_BUNDLE_IDENTIFIER="$SBID" \
  -derivedDataPath /tmp/kilde-mas-sbcheck
# 判定は **サブシェル** で行う — NG でも手元の対話シェルが落ちない。終了コードで
# CI にも埋め込める
(
  set -o pipefail
  out="$(KILDE_GUI_SELFTEST_NOTIFY=1 \
    /tmp/kilde-mas-sbcheck/Build/Products/Debug/KildeGUI.app/Contents/MacOS/KildeGUI)" || exit 1
  # 期待する 2 行が **絶対パスの値つきで出ていること** を必須にする。行の存在だけを
  # 見ると、出力が空のときも、値が空や相対パスのときも「NG が無いから OK」に
  # なってしまうため (cubic レビュー指摘)
  echo "$out" | grep -E "^selftest: outputDirectory=/[^[:space:]]" || exit 1
  echo "$out" | grep -E "^selftest: revealFallback=/[^[:space:]]" || exit 1
  # **値まで見る。** grep はキー名が出れば 0 を返すので、パスがコンテナを指していても
  # 「成功」に見えてしまう (CodeRabbit レビュー指摘)
  if echo "$out" | grep -qE "^selftest: (outputDirectory|revealFallback)=.*/Library/Containers/"; then
      echo "NG: 保存先がコンテナを指している (2.4.5(i) リジェクトの再発)" >&2
      exit 1
  fi
  echo "OK: 保存先はユーザーから見えるパス"
)
# `echo` の 0 で上書きしないよう、**終了コードを取ってから**表示して返す (cubic レビュー指摘)
status=$?; echo "検証の終了コード: $status"; test "$status" -eq 0
# → selftest: outputDirectory=/Users/<you>/Movies
#   selftest: revealFallback=/Users/<you>/Movies select=false
#   OK: 保存先はユーザーから見えるパス
#   検証の終了コード: 0
```

検証のたびに空のコンテナが増えます (`…KildeGUI.sbcheck<時刻>`)。**シェルからは TCC で
消せない**ので、「システム設定 > 一般 > ストレージ > アプリケーション」から、または
Finder で `~/Library/Containers/` を開いて削除してください。残っていても実害はありません。

確認ポイント:

- **設定の退避**: `~/Library/Containers/com.takezou621.KildeGUI/Data/Library/
  Application Support/kilde/` が作られ、`~/.kilde/` は MAS 版の実行では
  書き換わらないこと (SandboxSupport が `ConfigStore.directory` をコンテナへ退避)
- `KILDE_GUI_SELFTEST_UPDATE=1` は **MAS ビルドでは使えません** (Sparkle ごと
  除外しているため)。更新まわりの検証は通常の KildeGUI スキームで行う
- ad-hoc 署名のままだと TCC 権限のトグルが再起動のたびに外れることがある
  (§3 の kilde-dev の注意と同じ)。審査相当の確認は
  `scripts/release/appstore-archive.sh` が Apple Distribution で自動署名する

### UI 文字列のローカライズ (issue #137)

GUI は **文字列カタログ** `gui/Resources/Localizable.xcstrings` で
ja / en / zh-Hans / ko / es を扱う。ソース言語は ja で、**コード中の日本語の
リテラルがそのままキー兼 ja の値になる** (ja のエントリはカタログに書かない)。

- SwiftUI の `Text` / `Label` / `Button` / `.help` などに渡す**リテラルは
  `LocalizedStringKey` として自動的にカタログを引く** — コードの変更は不要
- `String` として扱われる場所 (`UNNotificationContent.title`、
  `NSStatusItem` の toolTip、`setup.notice` など) は
  **`String(localized: "…")` で明示的に包む**。包み忘れるとその文字列だけ
  どの言語でも ja のまま出る
- 補間 (`\(error)` など) を含むキーの書式指定子は Int なら `%lld`、
  それ以外は `%@`。**全言語で指定子の種類と順序を一致させる**こと —
  食い違うと実行時にフォーマットが壊れる
- キーを足したらカタログの 4 言語すべてに翻訳を足す。Xcode のカタログ
  エディタで編集するのが安全 (JSON 直編集はエスケープに注意)。
  キーは `extractionState: "manual"` でも**新規キーはビルド時に自動で
  追加される** ("manual" が抑えるのは既存キーの自動更新・自動削除) —
  ビルド後にカタログへ新規キーが入っていないか確認し、翻訳を足す。
  一方ソースの日本語リテラルを**変えたら**キー自体が変わり、
  4 言語の翻訳を手で移し替える (古いキーは自動では消えないので手で削除。
  放置すると使われないキーが残る)
- 開発者向けの文字列 (セルフテストの `fail()` メッセージ、stderr の
  WARNING、エンジン由来のエラー本文) は**ローカライズ対象外**
- 対応言語の一覧は `Info.plist` の `CFBundleLocalizations` と揃える。
  新言語を足すときは lproj の生成を確認する (ビルド後に
  `KildeGUI.app/Contents/Resources/<lang>.lproj/Localizable.strings` があること)

## 4. エンジンと CLI の開発

`KildeCore` (録画エンジン) と `kilde` (CLI) の開発は
**[kilde-team/kilde-cli-swift](https://github.com/kilde-team/kilde-cli-swift)**
で行います。`swift build` / `swift test`、実録画の統合テスト
(`scripts/integration-test.sh`、T1〜T25)、A/V ドリフト計測 (`scripts/drift-test.sh`)、
CLI 固有のトラブルシュートは、すべて同リポジトリのドキュメントが正本です。

本リポジトリとの境界は次の 2 点です:

- **GUI は kilde-cli-swift を revision 固定で参照する** (`gui/project.yml` の pin)。
  pin を更新するときはリリース workflow (`release.yml`) の `ref:` と同じ PR で揃える
- **リリースと配布は本リポジトリが担う** (`release.yml` + `scripts/release/sign.sh` +
  Homebrew formula)。手順は [RELEASE.md](RELEASE.md)

## 5. ブランチと PR

- **AI エージェント向けの運用ルール (issue 起点の作業、ブランチ命名、PR とレビュー対応) は
  リポジトリ直下の [AGENTS.md](../AGENTS.md) にある。**
- 作業ブランチ: issue ごとに `origin/main` から `feature/<issue番号>-<slug>` を切る
- リモート: https://github.com/kilde-team/kilde
- コミットメッセージは英語。既存履歴のスタイル (命令形の要約行) に合わせる
- ドキュメントとコードコメントは日本語。特に macOS 26 固有の回避策は
  **「なぜそう書いたか」**をコメントに残す (後から消されると再発するため)
- `.claude/` は `.gitignore` 済み。`CLAUDE.md` はコミット対象
