# プライバシーポリシー / Privacy Policy

最終更新日 / Last updated: 2026-12-19

対象: kilde (macOS 用の画面・音声録画アプリ `Kilde` と `kilde` コマンドライン)

[English follows below.](#english)

## 日本語

### 収集する情報

kilde は**録画・録音の内容や設定を収集しません**。
広告の表示や広告目的のデータ収集は行いません。

GUI アプリ (直接配布版・Mac App Store 版の両方) は、アプリの利用状況の解析を
Google の **Firebase Analytics** で行います。収集するのは起動回数・利用頻度・
アプリのバージョン・OS のバージョン・デバイスの種類・IP アドレスから推定される
大まかな地域などの利用統計で、**録画の内容 (映像・音声・ファイル名・保存先) や
あなたの設定 (ホットキー・保存先など) は含まれません**。これらのデータは
Google のサーバーに送信され、取り扱いは
[Google のプライバシーポリシー](https://policies.google.com/privacy) に従います。
開発者が取得できるのは集計された利用統計のみです。
録画の利用状況 (録画が完了した回数、録音の長さの区分、お使いの版の別
— Mac App Store 版か直接配布版か —、端末内で数えた累計の録画完了回数の区分、
録画の開始時に «アプリ別の音声収録を使った構成か» の 2 値の属性、
録画が失敗・中止された回数と、事前に定めた区分による失敗の種別
(0.71.0 以降。エラーの文面・ファイル名・保存先・デバイス名は含みません)、
ウィンドウを収録対象にした録画での «収録対象ウィンドウの種別» —
種別を識別できたときに限り、Zoom / Google Meet / Microsoft Teams / Webex /
Slack の会議、YouTube またはその他の動画配信、その他のブラウザ、
その他のアプリ、の事前に定めた区分のいずれか 1 つ) も同じ利用統計に含まれます。
**«アプリ別の音声収録» で選んだアプリの名前や bundleID、収録対象ウィンドウの
bundleID やタイトルは含まれません。**
文字起こし機能 (macOS 26 以降) の利用状況 (開始・完了・失敗・キャンセルの回数、
処理時間と録音の長さの区分、失敗の種別) も同じ利用統計に含まれます。
録画ライブラリでの文字起こしの持ち出し (ファイルへの書き出しとクリップボードへの
コピー) の利用状況 (書き出した形式の区分 — テキスト / SubRip / WebVTT —、
コピーの単位 — 全文または 1 セグメントの本文 —、それぞれの回数) も同じ利用統計に
含まれます。書き出したファイルの名前や保存先、コピーしたテキストの内容は
含まれません。
Spotlight からのオープンの利用状況 (Spotlight の結果からアプリを開いた回数。
0.33.0 以降) も同じ利用統計に含まれます。**どの録画を開いたか、録画の
ファイル名・保存先・文字起こしの内容は含まれません。**
リマインダーへの書き出しの利用状況 (要約のアクションアイテムをリマインダーに
追加した回数。0.34.0 以降) も同じ利用統計に含まれます。**追加した項目の文面と
件数、どの録画から書き出したか (録画のファイル名・保存先) は含まれません。**
会議の要約機能 (Pro) の利用状況 (要約の開始・完了・失敗・生成されなかった
理由の区分と処理時間の区分)、フォローアップの下書き機能 (Pro) の利用状況
(下書きの開始・完了・失敗の回数、処理時間の区分と失敗の種別)、書き起こしの
質問応答機能 (Pro) の利用状況 (質問の開始・完了・失敗の回数、処理時間の区分と
失敗の種別。0.38.0 以降)、Mac App Store 版の
Pro 購入導線の利用状況
(ロックの表示、購入の開始とその結果 — 完了・キャンセル・承認待ち・失敗 —、
権利の付与、購入の復元の失敗、それぞれの回数と失敗の種別) も同じ利用統計に
含まれます。**書き起こしたテキストや要約・フォローアップの下書き・質問応答の
質問と回答の内容、録画・サイドカーのファイル名・保存先、購入の価格・金額・
トランザクション ID は含まれません。**
`kilde` コマンドラインは解析を行いません。

GUI アプリ (直接配布版・Mac App Store 版の両方) は、アプリが異常終了 (クラッシュ) した
ときに、Google の **Firebase Crashlytics** でクラッシュレポートを送信します。
含まれるのは、クラッシュ時のスタックトレース (どの処理で落ちたか)、アプリと OS の
バージョン、デバイスの種類、空きメモリ・ディスク容量などの端末状態、クラッシュの
日時、アプリのインストールごとに割り振られるランダムな ID で、**録画の内容・ファイル名・
保存先や、あなたの設定は含まれません**。レポートは次回の起動時に Google のサーバーへ
送信され、取り扱いは Google のプライバシーポリシーに従います。開発者は不具合の修正の
ためにのみ利用します。`kilde` コマンドラインはクラッシュレポートを送信しません。

**利用統計とクラッシュレポートの送信は、アプリの設定で止められます** (0.24.0 以降)。
メニューバーのパネルの «プライバシー» にある «アプリの利用統計とクラッシュレポートを
送信する» をオフにすると、利用統計 (Firebase Analytics) の送信は**その場で**止まります。
クラッシュレポート (Firebase Crashlytics) の収集は**次回の起動から**止まり、オフのまま
起動したときは解析とクラッシュ報告の仕組み (Firebase) を初期化しません。オフの期間に
記録されたクラッシュレポートは、オンに戻すときに端末から削除されるため送信されません。
この設定も他の設定と同じくあなたの Mac 上にだけ保存されます。この設定は、ほかの通信 (直接配布版の更新確認と、文字起こし言語モデルの Apple からのダウンロード) には影響しません (「ネットワーク通信」を参照)。

### 録画・録音したデータ

- 画面の映像、システム音声、マイクの音声は、あなたの Mac 上で処理され、
  **あなたが指定した保存先 (アプリの既定は `~/Movies`、コマンドラインは指定した場所) のファイルにだけ**書き込まれます
- 録画ファイルがアプリによってネットワークへ送られることはありません。
  ファイルの共有・削除はあなたの管理下にあります
- **文字起こし機能 (macOS 26 以降)**: 録画の音声をテキストに書き起こす機能は、
  macOS が提供する音声認識 (Speech framework) で**あなたの Mac 上 (オンデバイス) で
  処理**されます。録音した音声も、書き起こしたテキストも、kilde や Apple を含む
  第三者へ送信されません (端末内で書き起こし言語モデルをダウンロードする通信を除く。
  詳細は下の「ネットワーク通信」を参照)。書き起こしテキストは録画ファイルと同じ場所の
  サイドカーファイルにだけ書き込まれます
- **議事録の書き出し先 (設定した場合)**: 文字起こしした .md を、利用者が指定した
  フォルダ (Obsidian の vault など) にも複製できます。この書き出しは
  **あなたの Mac 内のフォルダへのコピーのみ**で、内容がネットワークへ送信されることはありません
- **Spotlight 索引 (既定はオン、設定でオフにできます)**: 録画ライブラリにある録画を
  macOS の Spotlight から探せるようにするため、録画の名前と保存先 (パス)・
  録画日時・長さ、および文字起こししたテキストの本文を **macOS の Spotlight 索引に
  登録します**。kilde が索引に登録するこれらの情報は、kilde から外部へ送信されません
  (索引はこの Mac の Spotlight の仕組みの中に置かれます。Spotlight の検索機能自体が
  設定によって端末外と通信しないかは kilde 側からは確認できないため、ここでは
  «kilde が登録した内容を送らない» ことだけを記載します)。
  «設定 > 録画ライブラリ > 録画と文字起こしを Spotlight に登録する» をオフにすると、
  登録した索引はすぐに消去されます
- **リマインダーへの書き出し («リマインダーへ追加» ボタン)**: 議事録の要約の
  アクションアイテムを、あなたがリマインダー (Reminders.app) で使っている
  既定のリストに追加します (0.34.0 以降。ボタンを押したときだけアクセスを
  求めます)。kilde が行うのは項目の追加だけで、既存の項目の読み取り・変更・
  削除はしません。書き出す内容はこの Mac の中だけで組み立てられ、kilde が
  ネットワークへ送信することはありません (既定のリストが iCloud のリマインダーの
  場合、ほかの端末への反映は macOS 側の同期で行われます — kilde の通信ではありません)
- **会議の自動録画 (既定はオフ)**: 有効にすると、会議の開始を検知するために
  «どのアプリがマイクを使っているか» とウィンドウのタイトルを数秒おきに
  **あなたの Mac 上で**確認します。これらの情報は保存も送信もされません
- **カレンダーからの会議名 (既定はオフ)**: «カレンダーから会議名を使う» を有効に
  すると、検知した会議と時間帯が重なるカレンダーの予定の題名を、録画ファイル名・
  録画開始通知・議事録の見出しに使うために読みます。macOS が付与する許可は読み書きを含みますが、
  アプリは読み取りだけを行い、予定の作成・変更・招待はしません。カレンダーの内容
  (予定の題名・日時以外も含む) がネットワークへ送信されることはありません
- 会議などを録画する場合は、参加者の同意を得るなど、お住まいの地域の法令に
  従ってください

### 要求する権限とその用途

| 権限 | 用途 |
|---|---|
| 画面収録 | 画面・ウィンドウの映像とシステム音声を録るため |
| マイク | 選んだマイク・入力デバイス (内蔵マイク、外部マイク、BlackHole などの仮想デバイスを含む) の音声を録るため。入力デバイスを 1 つ以上選んだときだけ要求します |
| ファイルとフォルダ (保存先) | 録画ファイルを指定の場所に書き込むため |
| カレンダー | «カレンダーから会議名を使う» を有効にしたとき、検知した会議に重なる予定の題名を録画ファイル名・録画開始通知・議事録の見出しに使うため。macOS の許可は読み書きを含みますが、アプリは読み取りだけを行い、予定の作成・変更・招待はしません。設定で明示的に有効にしたときだけ要求します |
| リマインダー | «リマインダーへ追加» ボタンを押したとき、議事録の要約のアクションアイテムを、あなたがリマインダー (Reminders.app) で使っている既定のリストに追加するため。macOS の許可は読み書きを含みますが、アプリは項目の追加だけを行い、既存の項目の読み取り・変更・削除はしません。リマインダーの内容を kilde がネットワークに送信することはなく、書き出す内容もこの Mac の中だけで組み立てられます。ボタンを押したときだけ要求します |

これらの権限で得たデータは、上記「録画・録音したデータ」のとおりローカルの
ファイルにのみ保存されます。

### 設定

保存先や音声の選択などの設定は、あなたの Mac 上 (App Store 版はアプリの
コンテナ内) にだけ保存されます。

### ネットワーク通信

- **GUI アプリ (直接配布版・Mac App Store 版とも)**: 上の「収集する情報」のとおり、
  Firebase Analytics が利用統計を、Firebase Crashlytics がクラッシュレポート
  (クラッシュした次の起動時) を Google のサーバーへ送信します
- **Mac App Store 版**: アップデートは App Store を通じて配信されます
- **直接配布版の GUI (GitHub Releases の `kilde-<version>-macos.zip`)**: アップデートの
  確認のため、自動更新ライブラリ Sparkle が GitHub 上の更新情報
  (`https://github.com/kilde-team/kilde/releases/latest/download/appcast.xml`) を
  取得します。この通信では、一般的な HTTP 通信と同じく IP アドレスやアプリの
  バージョンなどが GitHub に伝わりますが、開発者がそれを受け取ることはありません。
  GitHub による取り扱いは
  [GitHub のプライバシーステートメント](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)
  に従います。定期的な自動確認を行うかどうかは、Sparkle が表示する確認ダイアログで
  選べます (手動の「アップデートを確認」は押したときだけ通信します)
- **文字起こしの言語モデル (macOS 26 以降・すべての配布形態)**: 文字起こし機能は
  端末内で処理されますが、書き起こす言語のモデルがまだ端末に無い場合、kilde が
  Apple からその言語モデルをダウンロードします。モデルはシステムが管理しており、
  しばらく使われないものは削除されることがあるため、このダウンロードは再び起こる
  ことがあります。この通信では録音した
  音声も書き起こしテキストも送信されず、モデル本体の取得のみが行われます
  (一般的なネットワーク通信と同じく IP アドレスは Apple に伝わります。Apple による
  データの取り扱いは [Apple のプライバシーポリシー](https://www.apple.com/legal/privacy/)
  に従います)
- **Homebrew で入れた `kilde` コマンド (CLI)**: Sparkle を含みません。上の言語モデルの
  ダウンロードを除いてネットワーク通信は行わず、更新は `brew upgrade` を実行した
  ときに Homebrew が行います

### 第三者への提供

録画・録音したデータと、あなたがアプリに入力した内容 (保存先・ホットキーなどの設定) を
第三者へ提供することはありません (そもそも収集していません)。

ただし次の 4 点は通信が発生します:

- **GUI アプリが利用統計を送るとき**: 上の「収集する情報」のとおり Firebase Analytics
  が Google のサーバーへ接続します (直接配布版・Mac App Store 版とも)
- **GUI アプリがクラッシュレポートを送るとき**: 上の「収集する情報」のとおり、
  クラッシュした次の起動時に Firebase Crashlytics が Google のサーバーへ接続します
  (直接配布版・Mac App Store 版とも)
- **直接配布版の GUI が更新を確認するとき**: 上の「ネットワーク通信」のとおり
  GitHub へ接続します。この通信で IP アドレスやアプリのバージョンなどが
  GitHub に送信されます (取り扱いは GitHub のプライバシーステートメントに従います)
- **文字起こしの言語モデルをダウンロードするとき**: 上の「ネットワーク通信」の
  とおり Apple へ接続します。録音した音声と書き起こしテキストは送信されません
  (macOS 26 以降の文字起こし機能で、モデルが未取得の言語を文字起こしするとき。
  未使用のモデルはシステムが削除することがあるため、再び起こることがあります)

CLI には Firebase Analytics・Firebase Crashlytics と Sparkle の通信はありません。

### 本ポリシーの変更

内容を変更する場合は、このページを更新し、最終更新日を改めます。

### お問い合わせ

GitHub の Issues でお問い合わせください:
https://github.com/kilde-team/kilde/issues

---

<a id="english"></a>

## English

### Information we collect

kilde **never collects your recordings or your settings**. It shows no
advertising and collects nothing for advertising.

The GUI app (both the directly distributed and the Mac App Store version) uses
Google's **Firebase Analytics** to measure app usage. What is collected is usage
statistics such as launch counts, usage frequency, app version, OS version,
device model, and a coarse region estimated from your IP address. **It never
includes the content of your recordings (video, audio, file names, save
locations) or your settings (hotkeys, save locations, and so on).** These data
are sent to Google's servers and handled under
[Google's privacy policy](https://policies.google.com/privacy). The developer
only sees aggregated usage statistics. Usage of recording — the count of
completed recordings, coarse buckets for recording length, which version you
use (Mac App Store or direct download), a coarse bucket for the lifetime
count of completed recordings counted on your Mac, a yes/no attribute of
whether a recording start used app-specific audio capture, counts of
recordings that failed or were canceled and the kind of failure from a
predefined list (0.71.0 or later; the error text, file names, save locations
and device names are not included), and, when the
capture target is a window and its kind is recognized, that kind (one of a
predefined list: a Zoom, Google Meet, Microsoft Teams, Webex, or Slack
meeting; YouTube or another video streaming service; another browser window;
or another app window) — is part of the same
usage statistics. Usage of the transcription feature
(macOS 26 or later) — counts of starts, completions, failures, cancellations,
and automatic retries, coarse buckets for processing time and recording length,
and the kind of failure — is part of the same usage statistics. Usage of taking
transcripts out of the recording library (exporting to files and copying) —
the exported format bucket (text / SubRip / WebVTT), the copy unit (the whole
transcript or one segment's text), and their counts — is part of the same
usage statistics. It never includes the exported file's name or location or
the copied text itself. Usage of opening the app from Spotlight (the count of
times the app is opened from a Spotlight result; 0.33.0 or later) is part of
the same usage statistics. **It never includes which recording was opened, its
file name or save location, or the transcript content.** Usage of exporting to
Reminders (the count of times the summary's action items are added to
Reminders; 0.34.0 or later) is part of the same usage statistics. **It never
includes the text or count of the added items, or which recording they came
from (the recording's file name or save location).** Usage of the
meeting-summary feature (Pro) — counts of summary starts, completions, and
failures, coarse buckets for processing time and recording length, the kind of
failure, and the reason a summary was skipped — usage of the follow-up-draft
feature (Pro) — counts of draft starts, completions, and failures, coarse
buckets for processing time, and the kind of failure — usage of the transcript
question-and-answer feature (Pro) — counts of question starts, completions, and
failures, coarse buckets for processing time, and the kind of failure
(0.38.0 or later) — and usage of the Pro
purchase flow in the Mac App Store version — counts of lock-row displays, purchase
starts and their outcomes (completion, cancellation, pending approval, or
failure), entitlement grants, and failed purchase restores, plus the kind of
failure — are also part of the same usage statistics. **It never
includes transcript, summary, follow-up-draft, or question-and-answer text or the names or
locations of recording or sidecar files, which app was picked for
app-specific audio capture (no app names or bundle IDs), the bundle IDs or
titles of captured windows, or any purchase prices, amounts, or transaction
IDs.** The `kilde`
command-line
tool does no
analytics.

When the GUI app (both the directly distributed and the Mac App Store version)
terminates unexpectedly (crashes), it sends a crash report through Google's
**Firebase Crashlytics**. The report contains the stack trace at the time of
the crash (where the app crashed), the app and OS versions, the device model,
device state such as free memory and disk space, the time of the crash, and a
random identifier assigned to each installation of the app. **It never
includes the content of your recordings, file names, save locations, or your
settings.** The report is sent to Google's servers the next time you launch
the app and is handled under Google's privacy policy. The developer uses it
only to fix bugs. The `kilde` command-line tool sends no crash reports.

**You can turn off usage statistics and crash reports in the app's settings**
(0.24.0 or later). In the menu bar panel, under "Privacy", turn off "Send app
usage statistics and crash reports": usage statistics (Firebase Analytics) stop
**immediately**, while crash-report collection (Firebase Crashlytics) stops
**from the next launch** — and when the app is launched with the setting off,
the analytics and crash-reporting SDK (Firebase) is not initialized at all.
Any crash report recorded while the setting is off is deleted instead of sent
when you turn it back on. Like every other setting, this choice is stored only
on your Mac. The setting does not affect the app's other connections (the update
check on the directly distributed version, and downloading transcription
language models from Apple — see "Network access").

### Your recordings

- Screen video, system audio, and microphone audio are processed on your Mac and
  written **only to files in the location you choose** (`~/Movies` by default in the app; wherever you specify on the command line)
- The app never uploads your recordings. Sharing and deleting them is up to you
- **Transcription (macOS 26 or later)**: transcribing a recording's audio to text
  runs **on your Mac (on device)** using the speech recognition built into macOS.
  Neither your audio nor the transcript text is ever sent to kilde or to any
  third party, including Apple (except for the download of the transcription
  language model described under "Network access" below). The transcript is
  written only to sidecar files next to the recording
- **Auto-record meetings (off by default)**: when enabled, the app checks every few
  seconds, **on your Mac**, which apps are using the microphone and the titles of
  their windows, to detect when a meeting starts. This information is never stored
  or sent anywhere
- **Meeting names from your calendar (off by default)**: when "Use calendar event
  names" is enabled, the app accesses your calendar to find an event overlapping
  the detected meeting and uses its title for the recording file name, the
  recording-started notification, and the transcript heading. The permission macOS grants covers read-write access, but
  the app only reads events — it never creates, edits, or sends invitations for
  them. Nothing from your calendar (including event titles and times) is ever
  sent over the network
- When you record meetings or calls, follow the laws where you live, such as
  getting consent from other participants

- **Optional transcript export folder**: you can choose a folder (for example, an
  Obsidian vault) that transcript .md files are also copied into. This is a
  **local copy on your Mac only**; the content is never sent over the network
- **Spotlight index (on by default; you can turn it off in settings)**: to make
  recordings in the recording library findable from macOS Spotlight, the app
  registers the recording's name and save location (path), date, duration, and
  the transcript text with **macOS's Spotlight index**. kilde never sends the
  information it registers with the index off the Mac (the index lives inside
  Spotlight on this Mac. Whether Spotlight's own search behavior communicates
  off the device under some setting is not something kilde can verify from the
  app side, so this describes only what kilde itself registers — and that it
  sends nothing). Turning off "Settings > Recording library > Register
  recordings and transcripts with Spotlight" erases the registered index
  immediately
- **Exporting to Reminders (the "Add to Reminders" button)**: adds the action
  items from a transcript summary to the default list you use in Reminders
  (0.34.0 or later; access is requested only when you press the button). The
  app only adds items — it never reads, edits, or deletes your existing
  reminders. What is written is assembled entirely on this Mac, and kilde
  never sends it over the network (if the default list is an iCloud
  reminders list, syncing to your other devices is done by macOS itself —
  not by kilde)

### Permissions and why they are needed

| Permission | Purpose |
|---|---|
| Screen Recording | To capture screen or window video and system audio |
| Microphone | To record audio from the input devices you select — a built-in or external microphone, or a virtual device such as BlackHole. Requested only when you select at least one input device |
| Files and folders (save location) | To write recordings to the location you choose |
| Calendars | When "Use calendar event names" is enabled, to read the title of the event overlapping the detected meeting and use it in the recording file name, the recording-started notification, and the transcript heading. The macOS permission includes read-write access, but the app only reads events and never creates, edits, or sends invitations. Requested only when you explicitly enable it in settings |
| Reminders | When you press "Add to Reminders", to add the action items from a transcript summary to the default list you use in Reminders. The macOS permission includes read-write access, but the app only adds items and never reads, edits, or deletes existing ones. kilde never sends reminder contents over the network, and what is written is assembled entirely on this Mac. Requested only when you press the button |

Data obtained through these permissions is stored only in local files, as
described above.

### Settings

Settings such as the save location and audio sources are stored only on your Mac
(inside the app's container for the Mac App Store version).

### Network access

- **GUI app (both the directly distributed and the Mac App Store version)**:
  Firebase Analytics sends usage statistics, and Firebase Crashlytics sends
  crash reports (on the next launch after a crash), to Google's servers as
  described under "Information we collect"
- **Mac App Store version**: updates are delivered through the App Store
- **Directly distributed GUI (the `kilde-<version>-macos.zip` on GitHub Releases)**:
  to check for updates, the Sparkle update framework downloads the update feed from GitHub
  (`https://github.com/kilde-team/kilde/releases/latest/download/appcast.xml`).
  As with any HTTP request, GitHub receives information such as your IP address
  and the app version; the developer does not receive it. GitHub handles it under
  the [GitHub General Privacy Statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).
  Sparkle asks whether to check for updates automatically, and you can decline
  ("Check for Updates" connects only when you click it)
- **Transcription language models (macOS 26 or later, all distribution channels)**:
  transcription runs on device, but if the language model for the language you
  transcribe is not on your Mac, kilde downloads it from Apple. The system
  manages these models and may remove one that has not been used in a while, so
  this download can happen more than once. Your audio and the transcript text are not sent;
  only the model itself is transferred (as with any network request, your IP
  address reaches Apple, which handles it under
  [Apple's privacy policy](https://www.apple.com/legal/privacy/))
- **The `kilde` command-line tool installed with Homebrew**: does not include
  Sparkle. Apart from the language-model download above, the CLI makes no
  network connections; updates happen when you run `brew upgrade`

### Sharing with third parties

Your recordings, and what you enter in the app (the save location, the hotkey
and other settings), are never shared with third parties (none of it is
collected in the first place).

Four kinds of connections are made:

- **When the GUI app sends usage statistics**: Firebase Analytics connects to
  Google's servers as described under "Information we collect" (both the directly
  distributed and the Mac App Store version)
- **When the GUI app sends a crash report**: Firebase Crashlytics connects to
  Google's servers on the next launch after a crash, as described under
  "Information we collect" (both the directly distributed and the Mac App Store
  version)
- **When the directly distributed GUI checks for updates**: it connects to
  GitHub as described under "Network access", which sends information such as
  your IP address and the app version to GitHub (handled under the GitHub
  General Privacy Statement)
- **When a transcription language model is downloaded**: it connects to Apple
  as described under "Network access". Your audio and the transcript text are
  not sent (this happens when you transcribe in a language whose model is not
  yet on your Mac, on macOS 26 or later; it can happen again, because the
  system may remove a model that has not been used in a while)

The CLI makes none of the Firebase Analytics, Firebase Crashlytics, or Sparkle connections.

### Changes to this policy

If this policy changes, this page will be updated along with the "Last updated"
date.

### Contact

Please open an issue on GitHub: https://github.com/kilde-team/kilde/issues
