#!/usr/bin/env python3
"""kilde.site (GA4 Web ストリーム «kilde-site») の訪問・流入元・ストア遷移を JSON に出力する。

GA4 プロパティ 555463514 (kilde-a1ae7) にはアプリ (Firebase) のストリームと Web サイトの
ストリーム «kilde-site» が混在しているため、**streamName で切り分けてから**読む。
アプリ側の定着 KPI は fetch_ga4_metrics.py の担当で、このスクリプトは Web のみを見る。

認証はサービスアカウント (JWT RS256 + analytics.readonly)。鍵は環境変数
`GA4_SA_KEY_B64` (鍵 JSON 全体の base64) または `GA4_KEY_FILE` (鍵 JSON のパス) で渡す。
**鍵をリポジトリにコミットしない**。標準ライブラリ + openssl だけで動く (pip 不要)。

## 読み方の前提

- 内訳は種類ごとに 50,000 行まで (1,000 行ずつページング)。現在の規模で超える
  見込みはない。超えた場合は警告を出して打ち切る
- 日付は **プロパティのタイムゾーン** (2026-12-12 時点で Asia/Tokyo — 出力の
  `property_time_zone` に入る)。「直近 7 日 / 30 日」は実行日の前日で終わる。
- サイトは Consent Mode で `analytics_storage` を拒否している (cookieless)。この場合
  GA4 はユーザー数・セッション数を **モデル化値** で返し、戻った訪問者も新規ユーザーに
  数えられる。PV・イベント件数は送られたとおりに数える。**ユーザー数・セッション数は
  目安、PV とイベント件数を主に読む**。
- Do Not Track / Global Privacy Control を送る訪問者とアドブロッカー利用者は計測されない。

## ストリームにデータが無いときの切り分け

既定では同じ窓について **ストリームフィルタなし** の platform 別内訳も取得する
(`probe`)。ストリーム «kilde-site» にデータが無い場合は次のどれかを probe と
`--probe-days` (既定 365 日) の長期窓で切り分ける:

1. probe にも web が無い (長期窓でも 0) → サイトからの計測がプロパティに届いていない
   (タグの宛先・ストリームのデータ収集設定を GA4 管理画面で確認する必要がある)
2. probe に web があるが streamName が «kilde-site» ではない → ストリーム名が違う。
   `--stream-name` に実際の名前を渡す
3. 1・2 とも無くストリームに数日だけ無い → 訪問が無い (計測は正常)

## 取得対象 (窓ごと)

- `totals`: PV (screenPageViews) / セッション / ユーザー (totalUsers, activeUsers)
- `channel`: 既定チャネル グループ別
- `source_medium` / `source` / `medium`: セッションの参照元/メディア
- `utm`: 手動の UTM (sessionManualSource / Medium / CampaignName)
- `landing_pages`: ランディングページ別 PV
- `events`: イベント名別の件数
- `property_time_zone`: プロパティのタイムゾーン (上の日付の基準)
- `outbound_clicks`: `click` イベントのリンク先 URL 別 (拡張計測の離脱クリック)。
  リンク先で Mac App Store / 直接配布 (GitHub Releases) / Homebrew tap / その他 GitHub に
  分類した `funnel` も出す

使い方:

  export GA4_SA_KEY_B64=$(base64 < 鍵.json)
  python3 scripts/metrics/fetch_ga4_site.py --output data/metrics/ga4-site-snapshot.json
  python3 scripts/metrics/fetch_ga4_site.py --probe            # ストリームの内訳だけ表示
  python3 scripts/metrics/fetch_ga4_site.py --selftest         # オフライン検証

終了コード: 0 = 正常 (データが 0 件でも正常 — «未計測» は出力に記録される) /
2 = GA4 権限待ち (401/403) / 1 = その他の失敗。
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone
from urllib.parse import urlparse
from zoneinfo import ZoneInfo

DEFAULT_PROPERTY_ID = "555463514"
DEFAULT_STREAM_NAME = "kilde-site"
SCOPE = "https://www.googleapis.com/auth/analytics.readonly"
TOKEN_URL = "https://oauth2.googleapis.com/token"
# 1 クエリで読む行の上限 (ページングした合計)。現在の規模で超える見込みはない
MAX_REPORT_ROWS = 50000
RUN_REPORT_URL = "https://analyticsdata.googleapis.com/v1beta/properties/{property_id}:runReport"

DEFAULT_WINDOWS = (7, 30)
DEFAULT_PROBE_DAYS = 365
METRICS = ["screenPageViews", "sessions", "totalUsers", "activeUsers"]

EXIT_OK = 0
EXIT_ERROR = 1
EXIT_PERMISSION = 2


class Ga4PermissionError(RuntimeError):
    """プロパティへのアクセス権限が無い (401/403)。サービスアカウントの Viewer 追加待ち。"""


# ---------------------------------------------------------------------------
# 認証 (JWT RS256 + openssl 署名)
# ---------------------------------------------------------------------------

def _b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def get_access_token(key_json: str) -> str:
    svc = json.loads(key_json)
    if "private_key" not in svc or "client_email" not in svc:
        raise ValueError("鍵 JSON に private_key / client_email がありません")
    with tempfile.NamedTemporaryFile("w", suffix=".pem") as pem:
        pem.write(svc["private_key"])
        pem.flush()
        header = _b64(json.dumps({"alg": "RS256", "typ": "JWT"}, separators=(",", ":")).encode())
        now = int(time.time())
        claim = _b64(json.dumps({
            "iss": svc["client_email"], "scope": SCOPE, "aud": TOKEN_URL,
            "iat": now, "exp": now + 3600,
        }, separators=(",", ":")).encode())
        proc = subprocess.run(["openssl", "dgst", "-sha256", "-sign", pem.name],
                              input=f"{header}.{claim}".encode(), capture_output=True)
        if proc.returncode != 0:
            raise RuntimeError(f"openssl 署名に失敗しました (rc={proc.returncode}): "
                               f"{proc.stderr.decode(errors='replace').strip()[:300]}")
        signed = proc.stdout
    jwt = f"{header}.{claim}.{_b64(signed)}"
    data = urllib.parse.urlencode({
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": jwt}).encode()
    req = urllib.request.Request(TOKEN_URL, data=data)
    try:
        resp = json.load(urllib.request.urlopen(req, timeout=30))
    except urllib.error.HTTPError as e:
        raise RuntimeError(
            f"GA4 トークン発行に失敗しました (HTTP {e.code}): {e.read().decode(errors='replace')[:300]}\n"
            "サービスアカウント鍵が不正か、有効期限切れの可能性があります") from e
    try:
        token = resp["access_token"]
    except (KeyError, TypeError) as e:
        raise RuntimeError(f"GA4 トークン応答に access_token がありません: {json.dumps(resp)[:300]}") from e
    if not isinstance(token, str) or not token:
        # 空文字列・null は «権限待ち» ではなく不正な応答 — 後続の 401/403 と誤表示しないようにここで失敗させる
        raise RuntimeError(f"GA4 トークン応答の access_token が空です: {json.dumps(resp)[:300]}")
    return token


def load_key_json() -> str:
    b64 = os.environ.get("GA4_SA_KEY_B64", "").strip()
    if b64:
        return base64.b64decode(b64).decode()
    path = os.environ.get("GA4_KEY_FILE", "").strip()
    if path:
        with open(os.path.expanduser(path), encoding="utf-8") as f:
            return f.read()
    raise SystemExit("GA4_SA_KEY_B64 (鍵 JSON の base64) か GA4_KEY_FILE (鍵 JSON のパス) が必要です")


# ---------------------------------------------------------------------------
# クエリ
# ---------------------------------------------------------------------------

def build_payload(start: date, end: date, dimensions: list[str], metrics: list[str],
                  stream_name: str | None = None, event_name: str | None = None,
                  limit: int = 1000) -> dict:
    """runReport のリクエスト本文。stream_name / event_name は指定時のみフィルタに加える。"""
    exprs: list[dict] = []
    if stream_name:
        exprs.append({"filter": {"fieldName": "streamName",
                                 "stringFilter": {"matchType": "EXACT", "value": stream_name,
                                                  "caseSensitive": False}}})
    if event_name:
        exprs.append({"filter": {"fieldName": "eventName",
                                 "stringFilter": {"matchType": "EXACT", "value": event_name}}})
    payload: dict = {
        "dateRanges": [{"startDate": start.isoformat(), "endDate": end.isoformat()}],
        "metrics": [{"name": m} for m in metrics],
        "limit": limit,
    }
    if dimensions:
        payload["dimensions"] = [{"name": d} for d in dimensions]
    if exprs:
        payload["dimensionFilter"] = {"andGroup": {"expressions": exprs}}
    return payload


# 直近の runReport が返したプロパティのタイムゾーン (出力の property_time_zone に使う)
LAST_TIME_ZONE: str | None = None


def _post_report(token: str, property_id: str, payload: dict) -> dict:
    req = urllib.request.Request(
        RUN_REPORT_URL.format(property_id=property_id),
        data=json.dumps(payload).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(req, timeout=60))
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")
        if e.code in (401, 403):
            raise Ga4PermissionError(
                f"GA4 プロパティ {property_id} へのアクセス権限がありません (HTTP {e.code})。"
                "オーナーが読み取り用サービスアカウントを Viewer として追加するまで取得できません。"
                f"API 応答: {body[:300]}") from e
        raise RuntimeError(f"GA4 runReport 失敗 (HTTP {e.code}): {body[:300]}") from e


def run_report(token: str, property_id: str, payload: dict) -> dict:
    """runReport を実行し、行が limit を超えるときは offset でページングして連結する
    (rowCount は limit 以外の行も含む総行数)。戻り値は先頭ページの応答に全行を入れたもの。"""
    global LAST_TIME_ZONE
    result = _post_report(token, property_id, payload)
    LAST_TIME_ZONE = (result.get("metadata") or {}).get("timeZone") or LAST_TIME_ZONE
    rows = list(result.get("rows", []))
    total = int(result.get("rowCount", len(rows)))
    offset = len(rows)  # API は limit より少ない行を返すことがある → 受け取った行数だけ進める
    while len(rows) < total and offset < MAX_REPORT_ROWS:
        more = dict(payload, offset=offset)
        page = _post_report(token, property_id, more)
        if not page.get("rows"):
            # rowCount に達する前に空ページが来たら不完全 — スナップショットを書き換えず
            # 失敗させる (次回の実行で取り直す)
            raise RuntimeError(
                f"GA4 runReport のページングが途中で空になりました (取得 {len(rows)} / 全 {total} 行)")
        rows += page["rows"]
        offset += len(page["rows"])  # API の上限でページが短くなっても行を飛ばさない
    if offset >= MAX_REPORT_ROWS and len(rows) < total:
        print(f"ga4-site: 警告 — 行数が {len(rows)} で打ち切りました (全 {total} 行)", file=sys.stderr)
    result["rows"] = rows
    return result


def rows_of(result: dict) -> list[dict]:
    """行を [{"dims": [...], "metrics": [int, ...]}] にする (件数は整数化)。"""
    out = []
    for row in result.get("rows", []):
        out.append({"dims": [d["value"] for d in row.get("dimensionValues", [])],
                    "metrics": [int(float(m["value"])) for m in row["metricValues"]]})
    return out


def breakdown(result: dict, labels: list[str], metric_names: list[str] | None = None) -> list[dict]:
    """次元別の内訳を [{ラベル: 値, …}, …] にする (先頭の指標の降順)。
    metric_names を渡すと各指標をその名前で載せる (既定は先頭の指標だけを `count` に)。"""
    names = metric_names or ["count"]
    out = [dict(zip(labels, r["dims"])) | dict(zip(names, r["metrics"])) for r in rows_of(result)]
    return sorted(out, key=lambda r: (-r[names[0]], [r[l] for l in labels]))


def classify_link(url: str) -> str:
    """離脱クリックの遷移先を導線ごとに分類する (分類先は kilde.site の導線と揃える)。"""
    host = (urlparse(url).hostname or "").lower()
    path = urlparse(url).path or "/"
    if host == "apps.apple.com" or host.endswith(".apps.apple.com"):
        return "mac_app_store"
    if host == "github.com":
        if path.startswith("/kilde-team/kilde/releases"):
            return "direct_download"
        if path.startswith("/kilde-team/homebrew-kilde"):
            return "homebrew"
        if path.startswith("/kilde-team/kilde"):
            return "github_other"
    return "other"


def funnel_from_clicks(clicks: list[dict]) -> dict[str, int]:
    out: dict[str, int] = {}
    for c in clicks:
        kind = classify_link(c["link_url"])
        out[kind] = out.get(kind, 0) + c["clicks"]
    return out


# ---------------------------------------------------------------------------
# 集計
# ---------------------------------------------------------------------------

def compute_window(end: date, days: int) -> tuple[date, date]:
    """窓の終了日から «days 日» の (start, end) を返す (end を含む)。"""
    return end - timedelta(days=days - 1), end


def collect_window(token: str, property_id: str, stream_name: str,
                   start: date, end: date) -> dict:
    q = lambda dims, metrics, event=None: run_report(
        token, property_id, build_payload(start, end, dims, metrics, stream_name, event))
    totals = rows_of(q([], METRICS))
    clicks = breakdown(q(["linkUrl"], ["eventCount"], event="click"), ["link_url"])
    for c in clicks:
        c["clicks"] = c.pop("count")
    return {
        "start": start.isoformat(), "end": end.isoformat(), "days": (end - start).days + 1,
        "has_data": bool(totals) and any(totals[0]["metrics"]),
        "totals": dict(zip(METRICS, totals[0]["metrics"])) if totals else None,
        # 既定チャネルはセッション スコープの sessionDefaultChannelGroup を使う
        # (defaultChannelGroup はイベント単位で、セッション数とずれる)
        "channel": breakdown(q(["sessionDefaultChannelGroup"], ["sessions"]), ["channel_group"]),
        "source_medium": breakdown(q(["sessionSource", "sessionMedium"], ["sessions"]),
                                   ["source", "medium"]),
        # 手動の UTM は sessionManual* 系のディメンションに残る (campaign 名は
        # sessionManualCampaignName。sessionManualTerm は utm_term なので使わない)
        "utm": breakdown(q(["sessionManualSource", "sessionManualMedium", "sessionManualCampaignName"],
                           ["sessions"]), ["utm_source", "utm_medium", "utm_campaign"]),
        "landing_pages": breakdown(q(["landingPage"], ["screenPageViews", "sessions"]),
                                   ["landing_page"], ["page_views", "sessions"]),
        "events": breakdown(q(["eventName"], ["eventCount"]), ["event"]),
        "outbound_clicks": clicks,
        "funnel": funnel_from_clicks(clicks),
    }


def probe_streams(token: str, property_id: str, start: date, end: date) -> list[dict]:
    """ストリームフィルタなしの platform / streamName 別内訳 (切り分け用)。"""
    rows = rows_of(run_report(token, property_id,
                              build_payload(start, end, ["platform", "streamName"], METRICS)))
    return [dict(zip(["platform", "stream_name"], r["dims"])) | dict(zip(METRICS, r["metrics"]))
            for r in rows]


def _print_probe(rows: list[dict]) -> None:
    if not rows:
        print("ストリームは見つかりませんでした (窓内にデータなし)")
        return
    print("platform\tstream_name\t" + "\t".join(METRICS))
    for r in rows:
        print(f"{r['platform']}\t{r['stream_name']}\t" + "\t".join(str(r[m]) for m in METRICS))


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

def resolve_end(end_arg: str | None, time_zone: str | None = None) -> date:
    """集計終了日。未指定なら «実行日の前日» (当日は未確定のため)。
    time_zone (プロパティのタイムゾーン) が渡された場合はそのタイムゾーンでの前日にする —
    実行環境の時計が UTC などの場合でも、プロパティの日付基準と揃う。"""
    if end_arg:
        return date.fromisoformat(end_arg)
    now = datetime.now(ZoneInfo(time_zone)) if time_zone else datetime.now()
    return (now - timedelta(days=1)).date()


def resolve_windows(arg: str) -> list[int]:
    try:
        days = sorted({int(x) for x in arg.split(",") if x.strip()})
    except ValueError as e:
        raise SystemExit(f"--windows はカンマ区切りの日数にしてください: {arg!r}") from e
    if not days or any(d < 1 for d in days):
        raise SystemExit(f"--windows は 1 以上の日数にしてください: {arg!r}")
    return days


def main() -> int:
    ap = argparse.ArgumentParser(description="kilde.site (GA4 Web ストリーム) の訪問・流入元を JSON に出力する")
    ap.add_argument("--output", help="JSON の出力先 (未指定は stdout)")
    ap.add_argument("--property-id", default=os.environ.get("GA4_PROPERTY_ID", DEFAULT_PROPERTY_ID))
    ap.add_argument("--stream-name", default=DEFAULT_STREAM_NAME)
    ap.add_argument("--end-date", default=None, help="窓の終了日 YYYY-MM-DD (既定: 実行日の前日)")
    ap.add_argument("--windows", default=",".join(str(d) for d in DEFAULT_WINDOWS),
                    help="窓の日数 (カンマ区切り、既定: 7,30)")
    ap.add_argument("--probe", action="store_true", help="ストリームの内訳だけ表示して終了")
    ap.add_argument("--probe-days", type=int, default=DEFAULT_PROBE_DAYS,
                    help="probe で遡る日数 (既定: 365)")
    ap.add_argument("--selftest", action="store_true", help="オフライン検証")
    args = ap.parse_args()

    if args.selftest:
        return selftest()
    if args.probe_days < 1:
        raise SystemExit("--probe-days は 1 以上にしてください")
    windows = resolve_windows(args.windows)
    end = resolve_end(args.end_date)

    try:
        token = get_access_token(load_key_json())
        probe = probe_streams(token, args.property_id,
                              end - timedelta(days=args.probe_days - 1), end)
        tz_end = resolve_end(args.end_date, LAST_TIME_ZONE)
        if tz_end != end:
            # 実行環境の日付とプロパティの日付がずれていた場合はプロパティ基準に揃え直す
            # stdout は --output 未指定時に JSON なので、注記は stderr に出す
            print(f"# 終了日をプロパティのタイムゾーン ({LAST_TIME_ZONE}) に揃えました: {end} → {tz_end}",
                  file=sys.stderr)
            end = tz_end
            probe = probe_streams(token, args.property_id,
                                  end - timedelta(days=args.probe_days - 1), end)
        if args.probe:
            print(f"# {end - timedelta(days=args.probe_days - 1)} 〜 {end} (ストリームフィルタなし)")
            _print_probe(probe)
            return EXIT_OK
        data = {
            "property_id": args.property_id,
            "stream_name": args.stream_name,
            "fetched_at": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
            "property_time_zone": LAST_TIME_ZONE,
            "probe": {"days": args.probe_days, "rows": probe},
            "windows": {str(d): collect_window(token, args.property_id, args.stream_name,
                                               *compute_window(end, d)) for d in windows},
        }
    except Ga4PermissionError as e:
        print(str(e), file=sys.stderr)
        return EXIT_PERMISSION

    text = json.dumps(data, ensure_ascii=False, indent=2)
    if args.output:
        # 既存のスナップショットを書き込み失敗で失わないよう、一時ファイルに書いてから置換する
        out_dir = os.path.dirname(os.path.abspath(args.output))
        os.makedirs(out_dir, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=out_dir, suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                f.write(text + "\n")
            os.replace(tmp, args.output)
        except BaseException:
            os.unlink(tmp)
            raise
        print(f"ga4-site: {args.output} に書き出しました (窓: {', '.join(str(d) + '日' for d in windows)})")
    else:
        sys.stdout.write(text + "\n")
    return EXIT_OK


# ---------------------------------------------------------------------------
# selftest (オフライン)
# ---------------------------------------------------------------------------

def _fake_result(*rows: tuple[list[str], list[int]]) -> dict:
    return {"rows": [{"dimensionValues": [{"value": v} for v in d],
                      "metricValues": [{"value": str(m)} for m in ms]} for d, ms in rows]}


def selftest() -> int:
    global _post_report  # 4b) のページング検証で一時的に差し替える
    if not __debug__:
        # 検証は assert で書いているため、-O では全部が空振りになって SELFTEST_OK になる
        raise SystemExit("selftest は python -O を付けずに実行してください")
    # 1) 窓: 終了日を含む N 日
    s, e = compute_window(date(2026, 12, 11), 7)
    assert (s, e) == (date(2026, 12, 5), date(2026, 12, 11)), (s, e)
    # 現在時刻は 1 回だけ読み、評価の前後で許容する (日付境界での間欠失敗を防ぐ)
    before = datetime.now(ZoneInfo("UTC"))
    ended = resolve_end(None, "UTC")
    after = datetime.now(ZoneInfo("UTC"))
    assert (before - timedelta(days=1)).date() <= ended <= (after - timedelta(days=1)).date()
    assert resolve_end(None) <= date.today()
    assert resolve_end("2026-12-10") == date(2026, 12, 10)
    assert resolve_windows("30,7,7") == [7, 30]
    for bad in ("", "7,x", "0"):
        try:
            resolve_windows(bad)
        except SystemExit:
            pass
        else:
            raise AssertionError(f"拒否されるべき: {bad!r}")

    # 2) payload: フィルタは指定時だけ付き、次元なしのクエリも組める
    p = build_payload(s, e, [], METRICS)
    assert "dimensions" not in p and "dimensionFilter" not in p
    p = build_payload(s, e, ["linkUrl"], ["eventCount"], "kilde-site", "click")["dimensionFilter"]["andGroup"]["expressions"]
    assert [x["filter"]["fieldName"] for x in p] == ["streamName", "eventName"]

    # 3) 遷移先の分類 (kilde.site の導線: MAS / 直接配布 / Homebrew tap / GitHub)
    assert classify_link("https://apps.apple.com/app/id6812783176") == "mac_app_store"
    assert classify_link("https://apps.apple.com/jp/app/id6812783176") == "mac_app_store"
    assert classify_link("https://github.com/kilde-team/kilde/releases") == "direct_download"
    assert classify_link("https://github.com/kilde-team/homebrew-kilde") == "homebrew"
    assert classify_link("https://github.com/kilde-team/kilde") == "github_other"
    assert classify_link("https://example.com/apps.apple.com.evil/") == "other"
    assert classify_link("https://evilapps.apple.com/app/id6812783176") == "other"
    assert classify_link("https://www.github.com/kilde-team/kilde/releases") == "other"
    assert classify_link("") == "other"

    # 4) 内訳: 件数の降順、空行はそのまま (0 件の窓は has_data で判定する)
    b = breakdown(_fake_result((["b"], [1]), (["a"], [3])), ["k"])
    assert b == [{"k": "a", "count": 3}, {"k": "b", "count": 1}]
    two = breakdown(_fake_result((["/ja/"], [30, 4]), (["/"], [10, 9])), ["p"], ["pv", "s"])
    assert two == [{"p": "/ja/", "pv": 30, "s": 4}, {"p": "/", "pv": 10, "s": 9}], two
    assert funnel_from_clicks([
        {"link_url": "https://apps.apple.com/app/id6812783176", "clicks": 2},
        {"link_url": "https://github.com/kilde-team/kilde/releases", "clicks": 1},
        {"link_url": "https://github.com/kilde-team/kilde/releases/tag/v1", "clicks": 1},
    ]) == {"mac_app_store": 2, "direct_download": 2}

    # 4b) ページング: rowCount が limit を超えるときは offset で続ページを連結する
    pages = {0: {"rows": [{"dimensionValues": [], "metricValues": [{"value": "1"}]}] * 2,
                 "rowCount": "3", "metadata": {"timeZone": "Asia/Tokyo"}},
             2: {"rows": [{"dimensionValues": [], "metricValues": [{"value": "1"}]}]}}  # offset = 受け取った行数
    saved = _post_report
    _post_report = lambda _t, _p, pl: pages[pl.get("offset", 0)]
    try:
        r = run_report("t", "p", {"limit": 1000})
        assert len(r["rows"]) == 3 and LAST_TIME_ZONE == "Asia/Tokyo", r
    finally:
        _post_report = saved

    # 5) 権限不足は RuntimeError の一種 (呼び出し側の except が拾える)
    assert isinstance(Ga4PermissionError("テスト"), RuntimeError)

    print("SELFTEST_OK")
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
