#!/usr/bin/env python3
"""App Store Connect の計測データを日次で取得して CSV に追記する。

GitHub Actions の metrics workflow (.github/workflows/metrics.yml) から使う。
標準ライブラリ + macOS/Linux 標準搭載の openssl だけで動く (asc-submit リポジトリの
auth.py と同じ方針 — pip install 不要)。

**アプリ固有の値 (ベンダー番号 / App ID / SKU) はここに書かない** — workflow の env
やコマンドライン引数で渡す。eyechecker など同じ ASC API キーで取得できる他アプリへは、
workflow の env 値を変えるだけで流用できる (kilde での設定値は metrics.yml の env を
参照。ベンダー番号は docs/metrics.md «IAP 販売数と DL の月次台帳» の取得方法に記載)。

サブコマンド:

  sales     ASC API の Sales Report (日次 SUMMARY) を取得して対象 SKU の行だけ
            CSV に追記する。Product Type Identifier は F1 (無料アプリの DL
            トランザクション = 初回 DL の代理指標) / F3 (同 再 DL) / F7 (同
            アップデート) / IA1・IA1-M・FI1 (IAP — 接尾辞 M は Mac) を対象にする。
            定義の詳細は docs/metrics.md «IAP 販売数と DL の月次台帳» を参照
  analytics App Analytics API (analyticsReportRequests) の ONGOING リクエストを
            (無ければ) 作成し、指定レポート名の日次インスタンスを CSV に反映する。
            データは `analyticsReportInstances/{id}/segments` のダウンロード URL
            (gzip TSV) から取得する — **これが ASC の実契約** (cubic レビュー指摘
            2026-11-19。instances 直下に data エンドポイントは存在しない)。
            インスタンスは Apple 側が翌日以降に生成するため、**未生成の日は 0 件で
            正常終了する** (ジョブを失敗させない)。
            CSV は **データ日 (Apple の Date 列) を鍵** にし、同じ日は一番新しい
            処理日付のインスタンスの行で上書く (日次インスタンスは数日分のローリング
            窓で、後から改訂されるため — 詳細は _fetch_instances の docstring)
            selftest  ネットワーク無しで CSV 反映ロジックを検証する

重複排除: 両サブコマンドとも、既存 CSV を読み込んで同一キーの行は追記しない。
Sales Report は配信が後になる地域があるため、同じ日付を複数回取得しても安全に
再実行できる (リトライ・バックフィルで二重計上しない設計)。
"""

from __future__ import annotations

import argparse
import base64
import csv
import datetime
import gzip
import http.client
import io
import json
import os
import re
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import zlib
from pathlib import Path

# API / セグメント (S3 の署名 URL) それぞれのリクエストのタイムアウト秒。S3 は
# まれに応答が戻らないことがあり (2026-12-12 実測)、タイムアウトが無いと日次ジョブが
# ジョブ全体の制限時間まで止まる
REQUEST_TIMEOUT = 120

# JWT は発行から 19 分有効 (Apple の上限は 20 分)。サブコマンド 1 回の実行で共有する
_TOKEN: dict[str, str] = {}

SALES_URL = "https://api.appstoreconnect.apple.com/v1/salesReports"
ANALYTICS_URL = "https://api.appstoreconnect.apple.com/v1/analyticsReportRequests"
# instances / segments は analyticsReportRequests ではなくこちらの配下 (実契約)
REPORT_INSTANCES_URL = "https://api.appstoreconnect.apple.com/v1/analyticsReports"
REPORT_INSTANCE_URL = "https://api.appstoreconnect.apple.com/v1/analyticsReportInstances"

# 計測対象の Product Type Identifier (docs/metrics.md の取得方法と同じ集合。
# F1/F3/F7 は無料アプリの DL / 再 DL / アップデート、IA1-M は Mac の IAP、
# FI1 は Mac の IAP 区分のひとつで無料/有料を表さない — 漏れ防止のため含める)
SALES_TYPES = {"F1", "F3", "F7", "IA1", "IA1-M", "FI1", "FI1-M"}

SALES_COLUMNS = ["date", "sku", "product_type", "units", "customer_price",
                 "customer_currency", "country", "proceeds", "proceeds_currency"]
# sales の重複排除キー。CSV 読み込み側と同じ集合を使う (順序は常に sorted で揃える)
# 返金は負の units / price で同じ日・SKU・国に現れるため、units と customer_price も
# キーに含める (CodeRabbit レビュー指摘 2026-11-19 — 含めないと返金行が捨てられる)
SALES_KEY_COLS = ("country", "date", "product_type", "sku", "units", "customer_price")


# ---------- 認証 (asc-submit の auth.py と同じ ES256 JWT) ----------


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _sign(p8_path: str, signing_input: bytes) -> bytes:
    """openssl で ES256 署名し、DER を RFC 7518 の生 R||S (32+32 バイト) に変換する。
    DER の INTEGER は先頭 0x00 パディングや 31 バイトに縮むことがあるため
    右詰めの下 32 バイトを取り、32 バイトに左ゼロパディングして正規化する。"""
    der = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", p8_path],
        input=signing_input, capture_output=True, check=True,
    ).stdout
    assert der[0] == 0x30, "unexpected DER signature layout"

    def read_int(buf: bytes, pos: int) -> tuple[bytes, int]:
        assert buf[pos] == 0x02, hex(buf[pos])
        length = buf[pos + 1]
        val = buf[pos + 2: pos + 2 + length]
        return val.lstrip(b"\x00")[-32:].rjust(32, b"\x00"), pos + 2 + length

    r, pos = read_int(der, 2)
    s, _ = read_int(der, pos)
    return r + s


def make_token(key_id: str, issuer_id: str, p8_path: str) -> str:
    cached = _TOKEN.get(p8_path)
    if cached:
        return cached
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    now = int(time.time())
    # aud と typ は必須 (無いと 401 NOT_AUTHORIZED になる — 2026-11-19 実測。
    # asc-submit の auth.py は同じ 2 クレームを付けている)
    payload = {"iss": issuer_id, "iat": now, "exp": now + 19 * 60,
               "aud": "appstoreconnect-v1"}
    signing_input = (
        _b64url(json.dumps(header).encode()).encode()
        + b"." + _b64url(json.dumps(payload).encode()).encode()
    )
    sig = _sign(p8_path, signing_input)
    tok = (signing_input + b"." + _b64url(sig).encode()).decode()
    _TOKEN[p8_path] = tok
    return tok


def _key_file(args: argparse.Namespace) -> str:
    """--key-b64 (CI: secrets から base64 で渡す) を優先し、無ければ --key-file (ローカル)。"""
    if args.key_b64:
        fd, path = tempfile.mkstemp(suffix=".p8")
        with os.fdopen(fd, "wb") as f:
            f.write(base64.b64decode(args.key_b64))
        os.chmod(path, 0o600)
        # ASC 秘密鍵を tmp に残さない — 呼び出し側はこのパスを finally で消す
        return path
    if args.key_file:
        return args.key_file
    raise SystemExit("--key-b64 か --key-file のどちらかは必須です")


def _get(url: str, token: str, gzip_ok: bool = False):
    """GET を実行して (body, next_url) を返す。gzip_ok は Sales Report 用
    (Accept: application/a-gzip 必須 — JSON だと 406 で拒否される)。
    next_url は HTTP の Link ヘッダと JSON 本文の links.next の両方を見る
    (Analytics 系は本文側でページングするため)。
    失敗はすべて SystemExit (HTTP エラーは AscHttpError) に揃える — 呼び出し側は
    «未生成» と «失敗» を例外の型で区別できる。"""
    headers = {"Authorization": f"Bearer {token}"}
    if gzip_ok:
        headers["Accept"] = "application/a-gzip"
    rq = urllib.request.Request(url, headers=headers)
    try:
        resp = urllib.request.urlopen(rq, timeout=REQUEST_TIMEOUT)
        raw = resp.read()
    except urllib.error.HTTPError as e:
        try:
            body = e.read().decode(errors="replace")
        except (OSError, http.client.HTTPException) as read_error:  # エラー本文の読み出し中の切断など
            body = f"<body unavailable: {read_error}>"
        raise AscHttpError(e.code, body, url) from e
    except (OSError, http.client.HTTPException) as e:  # URLError / TimeoutError / IncompleteRead など
        raise SystemExit(f"ASC API request failed for {url}: {type(e).__name__}: {e}") from e
    if gzip_ok:
        if raw[:2] == b"\x1f\x8b":
            raw = gzip.decompress(raw)
        return raw.decode(), None
    link = resp.headers.get("Link") or ""
    m = re.search(r'<([^>]+)>; rel="next"', link)
    next_url = m.group(1) if m else None
    try:
        data = json.loads(raw)
    except ValueError as e:
        raise SystemExit(f"ASC API returned invalid JSON for {url}: {e}") from e
    if not next_url:
        # 本文側のページング (Analytics の reports / instances / segments はこちら)
        body_next = (data.get("links", {}) or {}).get("next")
        if body_next:
            next_url = body_next
    return data, next_url


# ---------- 共通: CSV の重複排除 ----------


def _read_keys(csv_path: Path, key_cols: tuple[str, ...]) -> set[tuple]:
    seen: set[tuple] = set()
    if not csv_path.exists() or csv_path.stat().st_size == 0:
        return seen
    with csv_path.open(newline="") as f:
        for row in csv.DictReader(f):
            if set(key_cols) <= set(row.keys()):
                seen.add(tuple(row[c] for c in key_cols))
    return seen


def _read_header(csv_path: Path) -> list[str]:
    if not csv_path.exists() or csv_path.stat().st_size == 0:
        return []
    with csv_path.open(newline="") as f:
        reader = csv.reader(f)
        for row in reader:
            return row
    return []


# ---------- sales ----------


def cmd_sales(args: argparse.Namespace) -> None:
    token = make_token(args.key_id, args.issuer_id, _key_file(args))
    start = datetime.date.fromisoformat(args.from_date)
    end = datetime.date.fromisoformat(args.to_date)
    skus = {s.strip() for s in args.skus.split(",") if s.strip()}
    out_path = Path(args.csv)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    seen = _read_keys(out_path, SALES_KEY_COLS)
    new_rows: list[list[str]] = []
    d = start
    while d <= end:
        # 日次レポートは地域ごとに配信時刻が違い、未配信日は 404 を返す。
        # バックフィル範囲に未配信日が混ざるのは通常の経路なので 404 は黙ってスキップ
        url = (f"{SALES_URL}?filter[frequency]=DAILY&filter[reportType]=SALES"
               f"&filter[reportSubType]=SUMMARY&filter[vendorNumber]={args.vendor_number}"
               f"&filter[reportDate]={d.isoformat()}")
        try:
            raw, _ = _get(url, token, gzip_ok=True)
        except SystemExit as e:
            if isinstance(e, AscHttpError) and e.http_code == 404:
                print(f"sales: {d} レポート未配信 — スキップ")
                d += datetime.timedelta(days=1)
                continue
            raise
        lines = [l for l in raw.strip().split("\n") if l]
        if lines:
            header = lines[0].split("\t")
            for line in lines[1:]:
                row = dict(zip(header, line.split("\t")))
                # SKU で絞る: 同じベンダー番号には別アプリ (kilde では eyechecker)
                # の行が混在するため、Product Type だけでは除外できない。
                # **IAP の SKU (kilde.pro / kilde.tip.*) も workflow の env で
                # 指定する必要がある** — アプリ本体 SKU だけだと IAP 行が落ちる
                if row.get("SKU") not in skus:
                    continue
                pti = row.get("Product Type Identifier", "")
                if pti not in SALES_TYPES:
                    continue
                rec = [
                    d.isoformat(),
                    row.get("SKU", ""),
                    pti,
                    row.get("Units", ""),
                    row.get("Customer Price", ""),
                    row.get("Customer Currency", ""),
                    row.get("Country Code", ""),
                    row.get("Developer Proceeds", ""),
                    row.get("Currency of Proceeds", ""),
                ]
                key = (rec[6], rec[0], rec[2], rec[1], rec[3], rec[4])  # SALES_KEY_COLS と同じ順序
                if key in seen:
                    continue
                seen.add(key)
                new_rows.append(rec)
        d += datetime.timedelta(days=1)
    with out_path.open("a", newline="") as f:
        writer = csv.writer(f)
        if not out_path.exists() or out_path.stat().st_size == 0:
            writer.writerow(SALES_COLUMNS)
        writer.writerows(new_rows)
    # IAP の検知は **CSV から行う** (実行中のメモリに依存しない) — コミット後に
    # issue 起票が失敗しても、次回の実行が CSV を再検査して検知を回復できる
    print(f"sales: {len(new_rows)} 行追記 ({args.from_date}〜{args.to_date})")


# ---------- analytics ----------


def _pick_ongoing_request(token: str, app_id: str) -> str | None:
    """ONGOING かつ停止していないリクエストだけを選ぶ。
    ONE_TIME_SNAPSHOT を拾うと一回限りのデータしか取れないため。"""
    url = f"https://api.appstoreconnect.apple.com/v1/apps/{app_id}/analyticsReportRequests?limit=50"
    while url:
        data, url = _get(url, token)
        for d in data.get("data", []):
            attrs = d.get("attributes", {})
            if attrs.get("accessType") == "ONGOING" and not attrs.get("stoppedDueToInactivity"):
                return d["id"]
    return None


def _is_auth_error(error: BaseException) -> bool:
    """ASC API の 401 / 403 (鍵の失効・権限不足) かどうか。"""
    return isinstance(error, AscHttpError) and error.http_code in (401, 403)


def cmd_analytics(args: argparse.Namespace) -> None:
    if args.instances < 1:
        # レポート単位の例外処理に捕まらせず、ここで即座に拒否する
        raise SystemExit("--instances は 1 以上を指定してください")
    token = make_token(args.key_id, args.issuer_id, _key_file(args))
    # ONGOING のリクエストが無ければ作る。レポート一覧の生成は Apple 側で
    # 翌日以降に行われる (docs/appstore/metadata/metrics.md の既知制約)
    req_id = _pick_ongoing_request(token, args.app_id)
    if not req_id:
        body = json.dumps({"data": {"type": "analyticsReportRequests",
                                    "attributes": {"accessType": "ONGOING"},
                                    "relationships": {"app": {"data": {"type": "apps",
                                                                      "id": args.app_id}}}}}).encode()
        rq = urllib.request.Request(ANALYTICS_URL, data=body, method="POST",
                                    headers={"Authorization": f"Bearer {token}",
                                             "Content-Type": "application/json"})
        with urllib.request.urlopen(rq, timeout=REQUEST_TIMEOUT) as resp:
            req_id = json.load(resp)["data"]["id"]
        print(f"analytics: ONGOING リクエストを作成 ({req_id}) — レポート一覧は翌日以降に生成される")
        return
    reports: dict[str, str] = {}
    url = f"{ANALYTICS_URL}/{req_id}/reports?limit=200"
    while url:
        data, url = _get(url, token)
        for d in data.get("data", []):
            reports[d["attributes"]["name"]] = d["id"]
    wanted = [n.strip() for n in args.reports.split(",") if n.strip()]
    missing = [n for n in wanted if n not in reports]
    if missing:
        # レポート一覧は Apple 側の生成が終わるまで現れない名前がある — 0 件で続行
        print(f"analytics: レポート未生成 (0 件で続行): {', '.join(missing)}")
    failed: list[str] = []
    format_errors: list[str] = []
    for name in wanted:
        rid = reports.get(name)
        if not rid:
            continue
        try:
            _fetch_instances(token, rid, name, args, failed)
        except LedgerFormatError as e:
            # レポート/CSV の形式が前提と違い、放置しても直らない。他のレポートは
            # 続けて取得し、最後にまとめて失敗させる (手動確認が必要な状態)
            print(f"analytics: {name} は形式が前提と違います (要手動確認): {e}")
            format_errors.append(name)
        except (SystemExit, OSError, http.client.HTTPException) as e:
            if _is_auth_error(e):
                # 認証・権限の失敗は «未生成» とは別物。握りつぶすと権限が外れた間ずっと
                # 欠測に気づけないため、ジョブを失敗させる
                raise
            # レポート単位の失敗は他のレポートに波及させないが、最後に必ず失敗として
            # 表面化する (下の SystemExit) — «成功» のまま欠測を残さない
            print(f"analytics: {name} の取得に失敗しました: {e}")
            failed.append(name)
    if format_errors:
        raise LedgerFormatError(
            f"analytics: レポートの形式が前提と違います (手動確認が必要): {', '.join(format_errors)}")
    if failed:
        raise SystemExit(
            f"analytics: {len(failed)} 件の取得に失敗しました ({', '.join(failed[:8])}) — "
            "タイムアウト等は次回の実行で読み直されます。窓の外れた分は analytics-instances "
            "を広げた手動実行で補ってください")


# 1 回の実行で読む日次インスタンスの数。日次インスタンスは «処理日付の数日前〜前日» の
# ローリング窓で、**同じデータ日は最大 3 インスタンスに現れ、後のインスタンスで値が
# 改訂される** (2026-12-12 実測: 11-20 の表示が 3 → 5 に増えた)。直近 5 件を読めば
# 前回実行以降の新しい日と、改訂の入り切った直近日をカバーできる
ANALYTICS_LOOKBACK_INSTANCES = 5
# インスタンス一覧のページサイズ。**大きくしてはいけない** — limit=200 は応答まで
# 60 秒を超えるか一部のインスタンスしか返らないことを 2026-12-12 に実測した
# (limit=10 なら 1〜2 秒で全ページ取れる)。その結果、旧実装は最古の 2 インスタンス
# しか読めず、CSV が 2026-11-17 分で止まっていた
INSTANCE_PAGE_SIZE = 10
CSV_KEY_COLUMNS = ["date", "processing_date"]
# 集計値の列。行の同一判定 (改訂の上書き) には使わない — これ以外の列が同じ行は
# «同じ内訳の改訂» とみなす
COUNT_COLUMNS = ("Counts", "Unique Counts")


class AscHttpError(SystemExit):
    """HTTP エラー応答。code / body を持つ (呼び出し側が «未生成 404» と認証エラーを
    エラー本文・コードで判定するために、メッセージ文字列ではなく構造化して持つ)。"""

    def __init__(self, http_code: int, body: str, url: str) -> None:
        # SystemExit は第 1 引数を終了コードとして扱うため、HTTP ステータスは
        # 別属性 (http_code) に持たせる (未処理のときはメッセージが表示され、終了コードは 1)
        super().__init__(f"ASC API error {http_code} for {url}: {body[:300]}")
        self.http_code = http_code
        self.body = body
        self.url = url


class LedgerFormatError(SystemExit):
    """レポートまたは CSV の形式が前提と違う (Date 列の消失など)。放置しても直らず、
    «未生成» や «一時的な失敗» とは別に手動確認が必要な状態。"""


def _row_key(columns: list[str], row: list[str]) -> tuple:
    """行の同一判定に使う鍵 (集計値の列を除く全列)。"""
    return tuple(v for c, v in zip(columns, row) if c not in COUNT_COLUMNS)


def _fold_rows(columns: list[str], rows: list[list[str]]) -> list[list[str]]:
    """同じ内訳 (集計値以外の列が同じ) の行を 1 行に畳み、`Counts` は合算する
    (`Unique Counts` は加法的ではないため先頭の行の値を維持する)。
    1 つのインスタンス内に同じ内訳の行が複数あっても、初回の書き込みと
    再実行時の併合で行数が変わらないようにする。"""
    additive_idx = [i for i, c in enumerate(columns) if c == "Counts"]
    out: dict[tuple, list[str]] = {}
    for r in rows:
        k = _row_key(columns, r)
        if k in out:
            if not additive_idx:
                # 合算できる列が無いのに同じ内訳の行が重複している = どちらの値も捨てられない
                raise LedgerFormatError(
                    f"analytics: 集計値列 «Counts» が無いのに同じ内訳の行が重複しています «{r}» — 手動確認が必要")
            for i in additive_idx:
                try:
                    out[k][i] = str(int(out[k][i] or 0) + int(r[i] or 0))
                except ValueError:
                    # 数値でない集計値は、黙って一方を捨てて台帳に書かない — 形式の問題として失敗
                    raise LedgerFormatError(
                        f"analytics: 集計値列 {columns[i]} に数値でない値 «{r[i]}» / «{out[k][i]}» があります "
                        f"(同じ内訳の重複行) — 手動確認が必要") from None
        else:
            out[k] = list(r)
    return list(out.values())


def _list_daily_instances(token: str, rid: str, count: int) -> list[tuple[str, str]]:
    """日次インスタンスを (processingDate, id) の古い順で返す (新しいものほど count 件)。
    一覧は処理日付の昇順で (sort パラメータは API が拒否する)、本文の links.next で
    ページングする。新しい方を取るには末尾まで読む必要があるため、リクエスト数は
    日数とともに増える (1 ページ 10 件・0.5 秒程度)。ジョブの制限時間を押し上げる
    ようになったら、絞り込み (filter[processingDate]) の利用を検討する。"""
    if count < 1:
        raise SystemExit("--instances は 1 以上を指定してください")
    url = f"{REPORT_INSTANCES_URL}/{rid}/instances?filter[granularity]=DAILY&limit={INSTANCE_PAGE_SIZE}"
    instances: list[tuple[str, str]] = []
    while url:
        try:
            data, url = _get(url, token)
        except AscHttpError as e:
            if e.http_code == 404 and "instances" in e.body.lower() and not instances:
                # «relationship 'instances' does not exist» など、インスタンスが未生成である
                # ことを示す 404 だけを «0 件» にする。それ以外の 404 (レポート ID の誤り
                # など) は失敗として扱い、欠落を検知できるようにする
                print("analytics: インスタンス未生成 (404, 0 件)")
                return []
            raise  # 2 ページ目以降の 404 や別の 404 — 集めた分を捨てて «0 件» にしない
        for inst in data.get("data", []):
            pdate = (inst.get("attributes", {}) or {}).get("processingDate", "")
            if pdate:
                instances.append((pdate, inst["id"]))
    # 並びは API の昇順を前提にせず、処理日付順に並べ替える (同じ処理日付どうしは
    # 安定ソートで一覧の並びを保つ — 後に並ぶ方が新しい)
    instances.sort(key=lambda inst: inst[0])
    return instances[-count:]


def latest_rows_by_date(instance_rows: list[tuple[str, list[list[str]]]],
                        columns: list[str]) -> dict[str, tuple[str, list[list[str]]]]:
    """インスタンス別の行を **データ日 (Apple の Date 列) ごと**にまとめ、同じ日は
    一番新しい処理日付のインスタンスの行セットで上書きする → {データ日: (processingDate, 行)}。
    同じ処理日付のインスタンスが複数ある場合は **追加のみ** (既にある内訳の行の値は
    置き換えず、無い内訳の行だけ足す)。
    instance_rows は処理日付の古い順に渡す。Date 列が空の行は読み捨てる。"""
    if "Date" not in columns:
        raise LedgerFormatError(f"セグメントに Date 列がありません: {columns}")
    di = columns.index("Date")
    out: dict[str, tuple[str, list[list[str]]]] = {}
    for pdate, rows in instance_rows:
        # インスタンス内でまとめてから代入する (古いインスタンスの行に足さない)
        by_date: dict[str, list[list[str]]] = {}
        for row in rows:
            if len(row) == len(columns) and row[di]:
                by_date.setdefault(row[di], []).append(row)
        for ddate, grouped in by_date.items():
            grouped = _fold_rows(columns, grouped)
            prev = out.get(ddate)
            if prev is not None and prev[0] == pdate:
                # 同じ処理日付どうしは «追加のみ» (既にある内訳の値を置き換えない)。
                # 同じ処理日付の別インスタンスが今回は取得失敗していた場合に、
                # 取れた方の古い値で新しい値を巻き戻すのを防ぐ
                merged = {_row_key(columns, r): r for r in prev[1]}
                for r in grouped:
                    merged.setdefault(_row_key(columns, r), r)
                grouped = list(merged.values())
            out[ddate] = (pdate, grouped)
    return out


def merge_by_date(existing: dict[str, tuple[str, list[dict]]],
                  latest: dict[str, tuple[str, list[dict]]]) -> list[str]:
    """既存 CSV に最新インスタンスの行セットを日付単位で反映し、変更のあったデータ日を返す。
    既存に無い日、または **より新しい処理日付** で生成し直された日だけを上書きする
    (Apple は数日遅れで値を改訂するため)。同じ処理日付どうしは、内訳が同じ行があっても
    置き換えず、無い内訳の行だけ足す («追加のみ») 。行は dict (列名 → 値)。"""
    def key(row: dict) -> tuple:
        return tuple(sorted((c, v) for c, v in row.items() if c not in COUNT_COLUMNS))

    changed = []
    for ddate in sorted(latest):
        pdate = latest[ddate][0]
        if ddate not in existing or existing[ddate][0] < pdate:
            existing[ddate] = latest[ddate]
            changed.append(ddate)
        elif existing[ddate][0] == pdate:
            # 同じ処理日付のインスタンスが複数ある場合 (実在する — 同じ処理日付でも
            # 別の ID で生成されることがある)。片方だけ残すと行が欠けるため併せる
            # 追加のみ — 既にある内訳の値は置き換えない (同じ処理日付の別インスタンスが
            # 今回取得失敗していた場合に、取れた方の値で巻き戻すのを防ぐ)
            merged = {key(v): v for v in existing[ddate][1]}
            for v in latest[ddate][1]:
                merged.setdefault(key(v), v)
            rows = list(merged.values())
            if rows != existing[ddate][1]:
                existing[ddate] = (pdate, rows)
                changed.append(ddate)
    return changed


def _read_ledger(csv_path: Path) -> tuple[list[str], dict[str, tuple[str, list[list[str]]]], int]:
    """既存 CSV を (Apple の列, {データ日: (processing_date, 行のリスト)}, 旧形式の行数) に読む。
    2026-12-11 までの実装は `date` 列を空のまま行を追記していたため、date が空の行は
    **重複した無効行** として除外する (元の行は metrics-data ブランチの git 履歴に残る)。"""
    header = _read_header(csv_path)
    if not header:
        return [], {}, 0
    if "date" not in header:
        # 中身が有るのに date 列が無い = このスクリプトの CSV ではない (壊れている)。
        # ここで «全行が旧形式» と扱って消すと台帳が無言で空になるため、失敗させる
        raise LedgerFormatError(f"{csv_path}: ヘッダに date 列がありません — 手動確認が必要")
    columns = [c for c in header if c not in CSV_KEY_COLUMNS]
    rows: dict[str, tuple[str, list[list[str]]]] = {}
    legacy = 0
    with csv_path.open(newline="") as f:
        for row in csv.DictReader(f):
            if not (row.get("date") or ""):
                if any((v or "") for v in row.values()):
                    legacy += 1
                continue
            pdate = row.get("processing_date", "")
            rows.setdefault(row["date"], (pdate, []))[1].append([row.get(c, "") for c in columns])
    return columns, rows, legacy


def _write_ledger(csv_path: Path, columns: list[str],
                  rows: dict[str, tuple[str, list[list[str]]]]) -> None:
    """{データ日: (processing_date, 行のリスト)} を日付順で書き出す (一時ファイル → 置換)。
    書き込みに失敗したときは一時ファイルを残さない (ワークフローが $DATA_DIR 全体を
    コミットするため)。"""
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = csv_path.with_suffix(csv_path.suffix + ".tmp")
    try:
        with tmp.open("w", newline="") as f:
            writer = csv.writer(f)
            writer.writerow(CSV_KEY_COLUMNS + columns)
            for ddate in sorted(rows):
                pdate, values = rows[ddate]
                for row in values:
                    writer.writerow([ddate, pdate] + row)
        tmp.replace(csv_path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


def _merged_columns(existing_columns: list[str], existing: dict, seg_columns: list[str]) -> list | None:
    """CSV に書き出す Apple の列順を返す。既存の有効な行が無い (空ファイル、または旧形式の
    行だけ) 場合は新データの列に合わせて作り直す。既存の有効な行に有る列が新データに
    無い場合は None (後退 — 何も書かない)。
    旧形式だけのファイルで既存ヘッダをそのまま «既存列» にすると、初期に一度だけ
    取れた別の列構成のせいで以後の行がすべて «後退» で弾かれるため、有効な行で判定する。"""
    if not existing:
        return list(seg_columns)
    if set(existing_columns) - set(seg_columns):
        return None
    return existing_columns + [c for c in seg_columns if c not in existing_columns]


def _rows_as_dicts(columns: list[str], source_columns: list[str], rows: list[list[str]]) -> list[dict]:
    """行 (リスト) を、指定した列順の dict に揃える (無い列は空欄)。既存行と新行で
    列集合が違っても同じ鍵で比べられるようにする。"""
    return [{c: dict(zip(source_columns, r)).get(c, "") for c in columns} for r in rows]


def _fetch_instances(token: str, rid: str, name: str, args: argparse.Namespace,
                     failed: list[str] | None = None) -> None:
    """日次インスタンスの新しい方から N 件のセグメント (gzip TSV) を読み、
    **データ日ごとに一番新しいインスタンスの行** を CSV に反映する。

    CSV の列は `date` (データ日 = Apple の Date 列) / `processing_date` (生成した
    インスタンスの処理日付) + Apple が出した列をそのまま保持する。1 データ日 = 複数行
    (イベント × ソース × 地域…) で、**データ日はファイル内で一意**。反映は日付単位の
    上書きなので、巻き戻ることはない (古い処理日付の行が新しい行を置くことはない)。
    セグメントを取得できなかったインスタンスは `failed` に記録する (呼び出し側が
    ジョブを失敗として表面化する)。"""
    slug = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")
    out_path = Path(args.csv_dir) / f"{slug}.csv"
    instances = _list_daily_instances(token, rid, args.instances)
    if not instances:
        print(f"analytics: {name} — インスタンス未生成 (0 件)")
        return
    downloaded: list[tuple[str, list[list[str]], list[str]]] = []
    n_failed = 0
    for pdate, iid in instances:
        try:
            rows, cols = _download_segment_rows(token, iid)
        except SystemExit as e:
            if _is_auth_error(e):
                raise  # インスタンス単位の失敗ではなく、ジョブ全体を失敗させる
            if isinstance(e, LedgerFormatError):
                raise  # 形式の問題は «一部分だけ書いて先へ» にせず、手動確認させる
            print(f"analytics: {name} {iid} データ取得失敗 (スキップ — 窓の外れた場合は "
                  f"analytics-instances を広げて再実行): {e}")
            if failed is not None:
                failed.append(f"{name}/{iid}")
            n_failed += 1
            continue
        if cols:
            # セグメントに本文が無い日 (cols が空 = 集計中) は記録しない — 次回に再取得される
            downloaded.append((pdate, rows, cols))
    if not downloaded:
        print(f"analytics: {name} — {len(instances)} インスタンス中 0 件取得 "
              f"({n_failed} 件失敗, 残りは集計中)")
        if n_failed and failed is not None:
            failed.append(name)
        return
    # 列は **一番新しいインスタンスを基準に列名で正規化** する。古いインスタンスを
    # 基準にしたり列順の違いで行を捨てると、Apple が列を増やした/並べ替えた日に
    # 新しい側や古い側の値が丸ごと欠けるため。新しい基準に無い列 (後退) を持つ
    # インスタンスだけは読まない — 値が行ごとにずれて入るのを防ぐ
    seg_columns = list(downloaded[-1][2])
    fetched: list[tuple[str, list[list[str]]]] = []
    for pdate, rows, cols in downloaded:
        if set(cols) - set(seg_columns):
            print(f"analytics: {name} {pdate} が新しいインスタンスに無い列を持つ — スキップ (要手動確認): "
                  f"{sorted(set(cols) - set(seg_columns))}")
            if failed is not None:
                failed.append(f"{name}/{pdate}")
            continue
        missing = set(seg_columns) - set(cols)
        if missing:
            # 列が増えた直後など、古いインスタンスにだけ新しい列が無い場合。空欄で読み込むが
            # 黙って入れないよう通知する (該当データ日は次の処理日付のインスタンスで置き換わる)
            print(f"analytics: {name} {pdate} は新しいインスタンスにある列を持たない — 空欄で読み込む "
                  f"(要手動確認): {sorted(missing)}")
        fetched.append((pdate, [[dict(zip(cols, r)).get(c, "") for c in seg_columns] for r in rows]))
    if not fetched:
        raise LedgerFormatError(
            f"analytics: {name} — {len(downloaded)} 件すべての列構成が新しいインスタンスと一致しません")
    existing_columns, existing, legacy = _read_ledger(out_path)
    if legacy:
        print(f"analytics: {name} 旧形式の行 (date 空) {legacy} 行を除外しました "
              f"(重複した無効行 — 元は metrics-data の git 履歴に残る)")
    columns = _merged_columns(existing_columns, existing, seg_columns)
    if columns is None:
        # 既存の列が新データに無い = レポート定義が変わった。毎回 «成功» のままスキップ
        # され続けると欠測に気づけないため、失敗 (手動確認が必要) にする
        raise LedgerFormatError(
            f"analytics: {name} 列構成の後退を検知 — スキップ (手動確認が必要): "
            f"{sorted(set(existing_columns) - set(seg_columns))}")
    # 既存行と新行を同じ列順の dict に揃えてから比べる (列が増えた直後にキーがずれて
    # 同じ行を «別の行» と誤判定しないため)
    by_name = {d: (p, _rows_as_dicts(columns, existing_columns, rs)) for d, (p, rs) in existing.items()}
    latest = {d: (p, _rows_as_dicts(columns, seg_columns, rs))
              for d, (p, rs) in latest_rows_by_date(fetched, seg_columns).items()}
    changed = merge_by_date(by_name, latest)
    if not changed and not legacy:
        print(f"analytics: {name} — {len(instances)} インスタンス中 {len(fetched)} 件取得・"
              f"変更なし ({len(by_name)} 日分)")
        return
    rows = {d: (p, [[v[c] for c in columns] for v in vs]) for d, (p, vs) in by_name.items()}
    _write_ledger(out_path, columns, rows)
    n_rows = sum(len(rs) for _, rs in rows.values())
    what = f"{len(changed)} 日を反映 ({changed[0]} 〜 {changed[-1]})" if changed else "変更なし (旧形式の行を除外)"
    print(f"analytics: {name} — {len(instances)} インスタンス中 {len(fetched)} 件取得・"
          f"{what}, 全 {len(rows)} 日・{n_rows} 行")


def _download_segment_rows(token: str, instance_id: str) -> tuple[list[list[str]], list[str]]:
    """`analyticsReportInstances/{id}/segments` の各セグメントから gzip TSV を
    ダウンロードして (rows, columns) を返す。セグメントが無い・本文が空の場合は
    ([], []) (集計中 — 未生成扱い)。ダウンロードの失敗は SystemExit (インスタンス単位の
    «失敗» として呼び出し側で扱う)。"""
    url = f"{REPORT_INSTANCE_URL}/{instance_id}/segments?limit=200"
    rows: list[list[str]] = []
    columns: list[str] = []
    while url:
        data, url = _get(url, token)
        for seg in data.get("data", []):
            dl = (seg.get("attributes", {}) or {}).get("url", "")
            if not dl:
                continue
            rq = urllib.request.Request(dl)
            try:
                with urllib.request.urlopen(rq, timeout=REQUEST_TIMEOUT) as resp:
                    raw = resp.read()
            except (OSError, http.client.HTTPException) as e:
                # 署名 URL の期限切れ・一時障害 (403/404 など) とタイムアウト・切断。
                # ここで失敗を返し、呼び出し側がそのインスタンスを «失敗» として
                # 記録する (次回の実行で読み直す)
                raise SystemExit(
                    f"segment download failed for instance {instance_id}: {type(e).__name__}: {e}") from e
            if raw[:2] == b"\x1f\x8b":
                try:
                    raw = gzip.decompress(raw)
                except (OSError, EOFError, zlib.error) as e:  # 切断・破損した gzip (トレーラ欠け、deflate の破綻)
                    raise SystemExit(
                        f"segment decompression failed for instance {instance_id}: "
                        f"{type(e).__name__}: {e}") from e
            # Analytics レポートのセグメントは **タブ区切り** (CodeRabbit レビュー
            # 指摘 2026-11-19 — csv.reader の既定はカンマで、列が 1 つに潰れる)
            if b"\x00" in raw:
                # NUL は csv の引用符の解釈を外していても検出できる — 破損したセグメントとして失敗
                raise SystemExit(f"segment contains NUL for instance {instance_id}")
            try:
                text = raw.decode("utf-8-sig")
                # タブ区切りの生データ: 引用符 «"» は区切り文字ではなく文字列の一部
                # (キャンペーン名などに現れ得る)。csv.reader の既定の «" で囲まれたフィールド»
                # 解釈を止め (QUOTE_NONE)、NUL 入りなどの壊れた行だけを csv.Error にする
                seg_rows = [r for r in csv.reader(io.StringIO(text), delimiter="\t",
                                                  quoting=csv.QUOTE_NONE) if r]
            except (UnicodeDecodeError, csv.Error) as e:  # 破損したセグメント
                raise SystemExit(
                    f"segment decode/parse failed for instance {instance_id}: "
                    f"{type(e).__name__}: {e}") from e
            if not seg_rows:
                continue
            if not columns:
                columns = seg_rows[0]
            elif seg_rows[0] != columns:
                # 同じインスタンス内でセグメントごとに列が違う — どの列に入れるべきか分からない
                raise LedgerFormatError(
                    f"analytics: instance {instance_id} のセグメント間で列が違います "
                    f"({columns} != {seg_rows[0]}) — 手動確認が必要")
            # 列名はセグメント間で同一のはず (列数が違う行は壊れ防止のため読み捨てる)
            before = len(rows)
            for r in seg_rows[1:]:
                if len(r) == len(columns):
                    rows.append(r)
            dropped = len(seg_rows) - 1 - (len(rows) - before)
            if dropped:
                # 列数が合わない行は、どの列に入れるべきか分からない。黙って捨てると
                # 欠測になるため、失敗 (手動確認が必要) にする
                raise LedgerFormatError(
                    f"analytics: 列数が合わない行 {dropped} 行があります "
                    f"(instance {instance_id}) — 手動確認が必要")
    return rows, columns


def main() -> None:
    ap = argparse.ArgumentParser(description="ASC の計測データを日次 CSV に追記する")
    ap.add_argument("--key-id", default=os.environ.get("ASC_KEY_ID", ""))
    ap.add_argument("--issuer-id", default=os.environ.get("ASC_ISSUER", ""))
    ap.add_argument("--key-file", default=os.environ.get("ASC_KEY_FILE", ""))
    ap.add_argument("--key-b64", default=os.environ.get("ASC_KEY_B64", ""))
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("sales", help="Sales Report (日次 SUMMARY) を CSV に追記")
    s.add_argument("--vendor-number", required=True)
    s.add_argument("--skus", required=True, help="カンマ区切りの対象 SKU (本体 + IAP)")
    s.add_argument("--from-date", required=True, help="YYYY-MM-DD (含む)")
    s.add_argument("--to-date", required=True, help="YYYY-MM-DD (含む)")
    s.add_argument("--csv", required=True, help="追記先 CSV パス")
    s.set_defaults(func=cmd_sales)

    a = sub.add_parser("analytics", help="App Analytics API の日次インスタンスを CSV に追記")
    a.add_argument("--app-id", required=True)
    a.add_argument("--reports", required=True, help="カンマ区切りのレポート名")
    a.add_argument("--csv-dir", required=True, help="CSV の保存先ディレクトリ")
    a.add_argument("--instances", type=int, default=ANALYTICS_LOOKBACK_INSTANCES,
                   help=f"読む日次インスタンスの数 (既定: {ANALYTICS_LOOKBACK_INSTANCES}。"
                        "遡って補完するときは大きくする)")
    a.set_defaults(func=cmd_analytics)

    t = sub.add_parser("selftest", help="オフライン検証 (CSV 反映ロジック)")
    t.set_defaults(func=lambda _args: selftest())

    args = ap.parse_args()
    if args.cmd == "selftest":
        args.func(args)
        return
    if not (args.key_id and args.issuer_id):
        raise SystemExit("--key-id / --issuer-id (または ASC_KEY_ID / ASC_ISSUER 環境変数) は必須です")
    tmp_key = None
    try:
        # 一時鍵はここで 1 回だけ生成する (サブコマンド内の _key_file が再生成しない
        # よう key_b64 を空にして key_file へ差し替える — CodeRabbit レビュー指摘
        # 2026-11-19: 2 回生成すると片方が tmp に残る)。--key-file が明示された
        # 場合は呼び出し主の所有物なので消さない
        if args.key_b64 and not args.key_file:
            tmp_key = _key_file(args)
            args.key_file = tmp_key
            args.key_b64 = ""
        args.func(args)
    finally:
        if tmp_key and os.path.exists(tmp_key):
            os.unlink(tmp_key)




def selftest() -> None:
    """オフライン検証: CSV 反映ロジック (ローリング窓・日付単位の上書き・旧形式の除外)。"""
    import tempfile

    if not __debug__:
        # 検証は assert で書いているため、-O では全部が空振りになって SELFTEST_OK になる
        raise SystemExit("selftest は python -O を付けずに実行してください")

    cols = ["Date", "Event", "Counts"]
    # 1) ローリング窓: 同じデータ日は一番新しい処理日付のインスタンスの «行セット» で
    #    上書く (行を足さない)。Date が空の行は読み捨てる
    latest = latest_rows_by_date([
        ("2026-11-19", [["2026-11-17", "Impression", "3"], ["2026-11-17", "Tap", "1"]]),
        ("2026-11-20", [["2026-11-17", "Impression", "5"], ["2026-11-18", "Impression", "4"],
                        ["", "x", "1"]]),
        ("2026-11-21", [["2026-11-18", "Impression", "7"]]),
    ], cols)
    assert latest == {
        "2026-11-17": ("2026-11-20", [["2026-11-17", "Impression", "5"]]),
        "2026-11-18": ("2026-11-21", [["2026-11-18", "Impression", "7"]]),
    }, latest

    # 1a) 1 インスタンス内の同じ内訳の行は畳めて集計値を合算する (再実行で行数が変わらない)
    assert _fold_rows(cols, [["2026-11-17", "Impression", "3"], ["2026-11-17", "Impression", "2"],
                             ["2026-11-17", "Tap", "1"]]) == \
        [["2026-11-17", "Impression", "5"], ["2026-11-17", "Tap", "1"]]

    # 1b) 同じ処理日付の複数インスタンス: 追加のみ (内訳が同じ行の値は置き換えない)
    both = latest_rows_by_date([
        ("2026-11-20", [["2026-11-18", "Impression", "3"], ["2026-11-18", "Page view", "9"]]),
        ("2026-11-20", [["2026-11-18", "Impression", "5"], ["2026-11-18", "Tap", "1"]]),
    ], cols)
    assert both == {"2026-11-18": ("2026-11-20", [["2026-11-18", "Impression", "3"],
                                                   ["2026-11-18", "Page view", "9"],
                                                   ["2026-11-18", "Tap", "1"]])}, both

    # 2) 反映 (行は dict): 新しい日と、より新しい処理日付の日は上書き。同じ・古い処理日付は
    #    触らない。同じ処理日付は追加のみ (内訳が同じ行の値は置き換えない)
    existing = {"2026-11-17": ("2026-11-19", [{"Event": "Impression", "Counts": "3"}]),
                "2026-11-18": ("2026-11-22", [{"Event": "Impression", "Counts": "9"}]),
                "2026-11-19": ("2026-11-21", [{"Event": "Tap", "Counts": "2"}])}
    cand = {"2026-11-17": ("2026-11-19", [{"Event": "Impression", "Counts": "3"}]),
            "2026-11-18": ("2026-11-21", [{"Event": "Impression", "Counts": "5"}]),
            "2026-11-19": ("2026-11-21", [{"Event": "Tap", "Counts": "4"},
                                           {"Event": "Page view", "Counts": "10"}]),
            "2026-11-20": ("2026-11-21", [{"Event": "Impression", "Counts": "1"}])}
    assert merge_by_date(existing, cand) == ["2026-11-19", "2026-11-20"], existing
    assert existing["2026-11-17"][1] == [{"Event": "Impression", "Counts": "3"}]
    assert existing["2026-11-18"][1] == [{"Event": "Impression", "Counts": "9"}]
    assert existing["2026-11-19"][1] == [{"Event": "Tap", "Counts": "2"},
                                         {"Event": "Page view", "Counts": "10"}]
    assert merge_by_date(existing, cand) == []  # 同じ内容なら変更なし

    # 2b) 列集合が違う行も、同じ列順の dict に揃えれば同じ行と判定できる
    a = _rows_as_dicts(["Event", "Counts"], ["Event", "Counts"], [["Tap", "1"]])
    b = _rows_as_dicts(["Event", "Counts"], ["Counts", "Event"], [["1", "Tap"]])
    assert a == b == [{"Event": "Tap", "Counts": "1"}]
    assert _rows_as_dicts(["Event", "Counts"], ["Event"], [["Tap"]]) == [{"Event": "Tap", "Counts": ""}]

    # 3) 旧形式の行 (date 空) は除外し、有効な行は 1 データ日複数行で読む。書き出しは日付順
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "x.csv"
        p.write_text("date,processing_date,Date,Event,Counts\n"
                     ",,2026-11-17,Impression,5\n"
                     ",,2026-11-17,Impression,5\n"
                     "2026-11-18,2026-11-21,2026-11-18,Impression,4\n"
                     "2026-11-18,2026-11-21,2026-11-18,Page view,10\n"
                     "2026-11-19,2026-11-21,2026-11-19,Tap,2\n", encoding="utf-8")
        columns, rows, legacy = _read_ledger(p)
        assert columns == ["Date", "Event", "Counts"] and legacy == 2, (columns, legacy)
        assert rows == {"2026-11-18": ("2026-11-21", [["2026-11-18", "Impression", "4"],
                                                       ["2026-11-18", "Page view", "10"]]),
                        "2026-11-19": ("2026-11-21", [["2026-11-19", "Tap", "2"]])}, rows
        del rows["2026-11-19"]
        _write_ledger(p, columns, rows)
        assert p.read_text(encoding="utf-8").splitlines() == [
            "date,processing_date,Date,Event,Counts",
            "2026-11-18,2026-11-21,2026-11-18,Impression,4",
            "2026-11-18,2026-11-21,2026-11-18,Page view,10"], p.read_text(encoding="utf-8")
        assert _read_ledger(p)[1] == rows
        assert _read_ledger(Path(tmp) / "none.csv") == ([], {}, 0)
        assert not list(Path(tmp).glob("*.tmp"))

        # 3b) date 列が無い中身ありの CSV は «全行が旧形式» として消さず、失敗させる
        bad = Path(tmp) / "bad.csv"
        bad.write_text("foo,bar\n1,2\n", encoding="utf-8")
        try:
            _read_ledger(bad)
        except LedgerFormatError:
            pass
        else:
            raise AssertionError("date 列が無い場合は失敗すべき")

    # 4) 列構成: 有効な行が無ければ作り直す / 後退は None / 追加は末尾に足す
    assert _merged_columns(["Campaign", "Date"], {}, ["Date", "Event"]) == ["Date", "Event"]
    assert _merged_columns(["Date", "Event"], {"2026-11-18": ("x", [])}, ["Date"]) is None
    assert _merged_columns(["Event", "Date"], {"2026-11-18": ("x", [])},
                           ["Date", "Event", "Counts"]) == ["Event", "Date", "Counts"]

    # 5) Date 列が無いセグメントは «直らない失敗» (LedgerFormatError)
    try:
        latest_rows_by_date([("2026-11-19", [])], ["Event", "Counts"])
    except LedgerFormatError:
        pass
    else:
        raise AssertionError("Date 列が無い場合は失敗すべき")

    # 6) HTTP エラーは構造化され、認証エラー (401/403) だけを «権限» として扱う
    try:
        raise AscHttpError(401, "x", "https://x")
    except SystemExit as e:
        assert _is_auth_error(e) and "ASC API error 401" in str(e)
    try:
        raise AscHttpError(404, "x", "https://x")
    except SystemExit as e:
        assert not _is_auth_error(e)
    assert not _is_auth_error(SystemExit("ASC API error 403 for https://x"))

    print("SELFTEST_OK")


if __name__ == "__main__":
    main()
