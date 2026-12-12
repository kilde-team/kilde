# App Store Connect のローカライズメタデータ (issue #137 / #160)

App レコード (`com.takezou621.KildeGUI`, Apple ID `6812783176`) の App Store
表示用テキストの正本。ASC 側で直接編集するとリポジトリと乖離するため、
**変更はまずここで行い、ASC へ転記する**。

## 対応ロケールとファイル

| ロケール | ファイル | 状態 |
|---|---|---|
| 日本語 (ja) | [metadata-ja.md](metadata-ja.md) | 0.3.0〜0.6.0 審査通過版から #160 で書き直し (2026-09-26、0.8.1 提出時に反映) |
| 英語 (en-US) | [metadata-en.md](metadata-en.md) | 同上 (#160 で書き直し) |
| 簡体字中国語 (zh-Hans) | [metadata-zh-Hans.md](metadata-zh-Hans.md) | 同上 (#160 で書き直し) |
| 韓国語 (ko) | [metadata-ko.md](metadata-ko.md) | 同上 (#160 で書き直し) |
| スペイン語 (es-ES) | [metadata-es.md](metadata-es.md) | 同上 (#160 で書き直し) |

#160 の書き直しの内容: ①文字起こし・要約 (0.8.1) を前面に出す構成、
②**他社の商標 (Zoom 等の会議サービス名・BlackHole 等の製品名) を説明と
キーワードから除去**、③サブタイトルを「録って文字起こし」系に変更
(ロケールごとの新サブタイトルは各ファイル)。変更前後の効果計測は
[metrics.md](metrics.md)。

## ASC の現状 (2026-09-26 時点)

- **0.6.0 が WAITING_FOR_REVIEW** (2026-09-26 に asc-submit の API 読み取りで確認)。
  0.5.0 (6) まで承認・配信中。**審査中のバージョンのメタデータは編集できず、
  次のバージョン (0.8.1) も 0.6.0 の承認まで作成できない**ため、#160 の新文面は
  0.8.1 のバージョンを作成してから反映する
- 0.6.0 に登録済みの文面は旧文面 (キーワードに Zoom を含む) で、そのまま審査に
  通る見込み (0.4.0 / 0.5.0 が同一キーワードで承認済み)
- ja は ASC が先にあった経緯があり、名前だけ「先頭を `kilde` に統一」の方針から
  外れているが、配信中のアプリ名を変えると検索・認知に影響するため、このまま
  → **2026-12-13 の 0.66.0 (issue #693) で `Kilde - 会議録画・文字起こし` に変更**
  (先頭の `Kilde` は維持。経緯は metadata-ja.md のアプリ名の項)
- App Privacy は Firebase Analytics + Crashlytics に合わせて「おおよその場所・
  デバイス ID・製品の操作 (アナリティクス) + 診断のクラッシュデータ」で公開済み
- **0.5.0 当時のスクリーンショットは 6 枚構成だった** (06 に文字起こしを追加、issue #155 系)。
  **現行は 7 枚** (0.30.0 で設定ウィンドウの 07 を追加 — `../README.md` §2)。
  ASC にアップロードするときは 1 枚ずつ順に上げる (まとめて上げると並び順が崩れる)

### #160 の新文面を ASC へ反映する手順 (0.6.0 承認後)

**全項目が asc-submit 経由で自動化済み** (keywords / subtitles 対応は
takezou621/asc-submit#1 → PR #2、v0.2.0 以降。spec は `appstore-spec.py`
が keywords・subtitles・**appNames (アプリ名 — 0.66.0 / issue #693 から)** も出力し、上限
(キーワード 100 文字・サブタイトル 30 文字・アプリ名 30 文字) を生成時に検証する)。
アプリ名は 5 ロケールすべてを spec に出す (他ロケールは ASC と同じ値なので冪等)。
`apply` モードの反映項目は 説明 / What's New / キーワード / サブタイトル / **アプリ名** / レビューノート
(`review-notes.md` の英語節) / スクショ (docs/RELEASE.md「提出の自動化」)。**既定の経路は GitHub Actions の「MAS (App Store)」
workflow (m1 self-hosted、`plan` / `apply` / `submit` / `submit-only` / `upload` の
5 モード。詳細と secrets は docs/RELEASE.md「提出の自動化」)**:

1. (ビルドが未アップロードなら) `upload` モードでアーカイブ + アップロード
2. `apply` モード (version + build 指定) でバージョン作成から説明・新着情報・
   キーワード・サブタイトル・スクリーンショットまで反映。**提出はしない**
3. 数分待って ASC 側の asset 処理 (スクリーンショット・build) が済んだのを
   確認してから、`submit-only` モードを実行 (dispatch を手で押すことが
   提出のゲート)。**スクリーンショットを触らずに** 提出する — 再アップロード直後の
   asset は «処理中» になるため、`submit` モードの «再アップロード → その場で提出» は
   `Asset is being processed` で拒否され続ける (0.36.0 実測 — issue #529)。
   サブタイトルは app レベルで編集可能な appInfo が必要なため、
   バージョン作成の**後**に適用される — run が順序を保証
4. 効果計測のため、反映日を [metrics.md](metrics.md) に記録する。**同じ ASC
   セッションで分析の CSV エクスポートも済ませる** (ベースライン取得)

手元の Mac から実行する場合 (フォールバック) は
`python3 scripts/release/appstore-spec.py --version 0.8.1 --build <N>` →
`asc-submit run 6812783176 --spec …` (提出は `--submit`)。asc-submit は
~/dev/asc-submit (main) を使用 — keywords/subtitles 対応 (v0.2.0) より古い
チェックアウトでは spec の該当フィールドが黙って無視されるため、実行前に
`git -C ~/dev/asc-submit pull --ff-only` で最新化すること

## ASC での追加手順 (手動転記の場合 — 通常は使わない)

1. App Store Connect → 対象 App →「App情報」→「ローカライズ」→「編集」
2. 各ロケールの「アプリ名」「サブタイトル」を**各ロケールのファイルの該当セクション (`## アプリ名 (≤30)` 等) の
   コードブロックから転記する** (0.66.0 / issue #693 で ja の名前を変更 — 自動経路 (`apply`) は
   `appNames` を反映するが、手動フォールバックのときはここで転記しないと変更が ASC に届かない)。
   名前・サブタイトルとも 30 文字上限
3. バージョンページで各ロケールに「説明」「キーワード」を転記する
   (上限: 名前 30 / サブタイトル 30 / 説明 4000 / キーワードは
   「キーワード欄の上限」参照)。
   **転記前に各ファイルの文字数を機械で確認すること** (CodeRabbit レビュー指摘:
   en の名前が 31 文字で超過していた)。確認コマンドは下の「キーワードの上限」参照。
   プロモーションテキストは正本が無いため入力しない (任意項目 — 使う場合は
   まずここにセクションを足してから転記する)
4. 「プライバシーポリシーの URL」「サポート URL」は**ロケールごとに**入力する
   (ローカライズ可能な項目。同じ URL を使う場合も各ロケールの入力欄へ)。
   現行値は `../README.md` §4 の表
5. 保存 → 次のバージョン提出時に反映される

## キーワード欄の上限

Apple の資料は揺れている: App Store Connect リファレンスには **100 バイト**、
製品ページガイドには **100 文字**と書かれている (2026-09-26 の CodeRabbit レビュー
指摘で確認)。一方、**このアプリでは ja の旧キーワード 71 文字 / 180 バイトが
0.3.0 に受理され審査も通過した実績**があり、少なくとも 180 バイトまでは入力できる
ことが確実。運用は次に従う:

- **ja**: 実績のあるエンベロープ内 = 180 バイトかつ 100 文字以内
  (100 バイトに合わせると日本語の語数が 1/3 になるため採らない)
- **zh-Hans / ko / es-ES / en-US**: 100 文字以内かつ、安全側として 100 バイト以内
- 転記時に ASC の入力欄が拒んだら (残数表示が足りなくなる) 語を減らし、
  各ファイルの文字数・バイト数の記録も同じ PR で更新する

各国語のファイルには文字数とバイト数の両方を記録する。確認コマンドは
**どのディレクトリから実行しても同じ結果になるよう冒頭で cd し、5 ロケール分の
ファイルが見つからなければ失敗する** (CodeRabbit レビュー指摘 — ルートから実行すると
glob が空になり、何も検証せず成功していた)。

```sh
cd "$(git rev-parse --show-toplevel)/docs/appstore/metadata"
python3 -c 'import re,glob,sys
fs=sorted(glob.glob("metadata-*.md"))
assert len(fs)==5, f"expected 5 metadata files, found {fs}"
for f in fs:
    for b in re.findall(r"```text\n(.*?)\n```", open(f).read(), re.S):
        print(f, len(b), len(b.encode("utf-8")))'
```

## 注意

- **Apple の製品・サービス名を比較・訴求に使わない** (Guideline 5.2.5)。en-US の
  サブタイトル `Record what QuickTime can't` で 0.4.0 (5) がリジェクトされた
  (2026-09-23、issue #179)。「QuickTime では録れない」のような比較は「標準の画面
  収録では録れない」(en: "the built-in screen recording") の一般表現で書く。
  **互換性の記述** (ScreenCaptureKit / Apple Intelligence / ショートカットアプリに
  対応する旨) は比較・訴求ではないので使ってよい
- **他社の商標を使わない** (issue #160)。キーワードの Zoom は 0.4.0/0.5.0 では
  受理されたが、他社商標を検索取り込みに使うのはリスク (Guideline 2.3.7:
  キーワードへの他社アプリ名の使用禁止) なので #160 で全ロケールから除去した。
  説明も「オンライン会議」等の一般表現に置換済み。転記前に下のコマンドが
  何も出力しないことを確認する。**機械チェックは網羅ではない** — 文面を変えたら
  人の目でも確認する (CodeRabbit レビュー指摘)

  ```sh
  # ASC に転記するコードブロックの中身だけを見る (見出しの「App Store」を拾わないため)。
  # Zoom / Google / Teams 等は単語境界付き (\bmeet\b は meeting にマッチしない)。
  # kilde-team は自社の GitHub org 名なので (?<!kilde-) で除外。
  # ヒットが 1 つでもあれば終了コード 1 で失敗する (何も出なければ OK)。
  # 新着情報 (What's New) のブロック内の «App Store» だけは除外する — Apple のストア名
  # そのもので、0.8.2 / 0.23.0 / 0.45.0 の審査通過版と MAS 未提出の 0.25.0 の下書きが「App Store の製品ページ」
  # 「App Store 版」という形で含む (検索取り込みではない)。直後に «Connect» が続く
  # «App Store Connect» は除外しない (ストア名単独ではない)。名前・サブタイトル・説明・
  # キーワードと、新着情報内のほかの語は従来どおり検出する。
  cd "$(git rev-parse --show-toplevel)/docs/appstore/metadata"
  python3 -c 'import re,glob,sys
fs=sorted(glob.glob("metadata-*.md"))
assert len(fs)==5, f"expected 5 metadata files, found {fs}"
pat=re.compile(r"quicktime|facetime|imovie|final cut|garageband|keynote|siri|icloud|airdrop|airplay|iphone|ipad|apple ?(tv|watch|music|vision|pay)|app store|\bzoom\b|google|microsoft|(?<!kilde-)\bteams?\b|\bmeet\b|blackhole|\bobs\b|notion|granola|audio ?hijack|\bloom\b|screenflow|camtasia",re.I)
# 見出しの先頭でのみ判定する («Descripción de novedades» のような説明欄の見出しを
# 新着情報と誤らないため)
whatsnew=re.compile(r"^\s*(?:what.?s.new|新着情報|새로운 기능|新功能|novedades)\b",re.I)
sections=[(f,h,body) for f in fs for h,body in re.findall(r"(?ms)^## (.*?)\n(.*?)(?=^## |\Z)",open(f).read())]
blocks=[(f,h,b) for f,h,body in sections for b in re.findall(r"```text\n(.*?)\n```",body,re.S)]
assert len(blocks)==sum(len(re.findall(r"```text\n.*?\n```",open(f).read(),re.S)) for f in fs), "a code block fell outside the sections — fix the section regex"
hits=[(f,m.group()) for f,h,b in blocks for m in pat.finditer(b) if not (whatsnew.search(h) and m.group().lower()=="app store" and not re.match(r"\s+connect(?![A-Za-z0-9_])",b[m.end():],re.I))]
print(hits or "no trademark hits")
sys.exit(1 if hits else 0)'
  ```

- **MAS 版の GUI で使えない機能を説明に書かない** (issue #140)。monitor モード
  (BlackHole でのモニタリング) と HDR 収録は CLI (`kilde rec --monitor` / `--hdr`)
  のみの機能。#160 の文面には含めていない — GUI に設定経路を足したら戻す
- **スクリーンショットはロケールごとに独立**。未登録のロケールは ASC が別ロケールの
  ものをフォールバック表示する。現行 7 枚は日本語 UI のモック (`../README.md` §2)
  なので、当面は ja のみ登録し、他ロケールはフォールバックに任せる。
  ローカライズ済みスクリーンショットはフォローアップ (モックの `tools/panel.py` の
  文言差し替えで作れる)
- **プレビュー動画は素材が完成済み** (2026-10-20、#399 / kilde-site#18 で生成・
  掲載。ja/en の 30 秒版 1920×1080 は kilde-site `public/assets/demo/appstore/` に
  置いてある) — **ASC への登録が残作業**。バージョンの素材は審査中・公開中は
  ロックされるため 0.20.0〜0.22.0 には登録できず、**次のバージョン (0.23.0) を
  作成した直後 (PREPARE_FOR_SUBMISSION の間) が最初の機会** (issue #426 /
  #160 の 2026-10-24 コメント。手順は [../README.md](../README.md) §4 と
  [launch/demo-video.md](../launch/demo-video.md))。App Store のプレビューは
  デバイスサイズ・ロケールごとに最大 3 本まで登録でき (2026-10 の Apple 仕様ページ
  で確認)、スクリーンショットと**差し替わらず、その前に表示される**。検索結果などで
  最初の 1〜3 枚の画像が表示されるのはプレビュー未提供時の挙動なので、
  ja にプレビューを登録すると製品ページの先頭が動画から始まる点に注意
- 「新着情報」(What's New) はバージョンごとに入力するものなので、ここには
  テンプレートを置く。提出時にその版の変更点を各言語で書く
  (appstore-spec.py は「What's New (<version>)」セクションを必須にする)
- アプリ名の先頭は全ロケールで `kilde` に統一する (brew / CLI / GitHub と
  同じ綴りで検索・参照できるようにするため)。ja のみ例外的に `Kilde` のまま
  (上の「ASC の現状」参照。0.66.0 (issue #693) から ja は `Kilde - 会議録画・文字起こし`
  (18 文字)。区切りは他ロケールの em dash ではなく、オーナーの確定文面どおり ASCII の
  ハイフン (` - `) を使う)
  (上の「ASC の現状」参照)
- アプリ名は 30 文字上限。en の `kilde: Screen & Voice Recorder` は
  em dash + 両側スペースで 31 文字になるためコロン形式 (ちょうど 30 文字) を
  使う — 他ロケールは em dash 形式のまま 30 文字以内に収まる
