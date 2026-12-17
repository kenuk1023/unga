"""UN Comtrade API からの取得。

- キーあり: https://comtradeapi.un.org/data/v1/get/{type}/{freq}/{cl}
- キーなし: https://comtradeapi.un.org/public/v1/preview/{type}/{freq}/{cl}
キーは HTTP ヘッダで送り、URL・ログ・DB には残さない。
"""
from __future__ import annotations

import hashlib
import json
import time
import uuid
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable
from urllib.parse import urlencode

import pandas as pd
import requests

from . import __version__
from .normalize import normalize_records
from .storage import FetchRecord, Store

BASE = "https://comtradeapi.un.org"
SOURCE_API = "UN Comtrade API (comtradeapi.un.org)"
SOURCE_PREVIEW = "UN Comtrade Public Preview API (comtradeapi.un.org)"
SOURCE_CSV = "UN Comtrade (公式サイトからダウンロードしたCSV)"
PREVIEW_MAX_RECORDS = 500   # プレビューの上限（第三者情報。公式値は docs/01 参照）
DATA_MAX_RECORDS = 100_000  # 無料キーの1回上限（公式Wiki）


class ComtradeError(RuntimeError):
    pass


@dataclass(frozen=True)
class Query:
    reporter_codes: tuple[int, ...]
    periods: tuple[str, ...]
    cmd_codes: tuple[str, ...]
    flow_codes: tuple[str, ...] = ("M",)
    partner_codes: tuple[int, ...] | None = None  # None = 全相手国（World=0 を含む）
    freq_code: str = "A"
    type_code: str = "C"
    cl_code: str = "HS"

    def validate(self) -> None:
        if not self.reporter_codes or not self.periods or not self.cmd_codes:
            raise ValueError("報告国・期間・品目は少なくとも1つ指定してください")
        if self.freq_code not in {"A", "M"}:
            raise ValueError("頻度は A（年次）または M（月次）です")
        n = 4 if self.freq_code == "A" else 6
        for p in self.periods:
            if not (p.isdigit() and len(p) == n):
                raise ValueError(f"期間 '{p}' の形式が不正です（{'YYYY' if n == 4 else 'YYYYMM'}）")
        for f in self.flow_codes:
            if f not in {"M", "X", "RM", "RX"}:
                raise ValueError(f"貿易の流れ '{f}' が不正です")

    def params(self, max_records: int) -> dict[str, str]:
        p = {
            "reporterCode": ",".join(str(c) for c in self.reporter_codes),
            "period": ",".join(self.periods),
            "cmdCode": ",".join(self.cmd_codes),
            "flowCode": ",".join(self.flow_codes),
            "partner2Code": "0",
            "customsCode": "C00",
            "motCode": "0",
            "breakdownMode": "classic",
            "includeDesc": "true",
            "maxRecords": str(max_records),
        }
        if self.partner_codes is not None:
            p["partnerCode"] = ",".join(str(c) for c in self.partner_codes)
        return p


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def new_fetch_id(now: datetime) -> str:
    return now.strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:8]


def fetch_and_store(
    query: Query,
    store: Store,
    raw_dir: Path,
    api_key: str | None = None,
    session: Any | None = None,
    clock: Callable[[], datetime] = _utcnow,
    retries: int = 2,
) -> FetchRecord:
    """取得 → 生応答保存 → 正規化 → DB保存。保存した FetchRecord を返す。"""
    query.validate()
    session = session or requests.Session()
    if api_key:
        endpoint = f"{BASE}/data/v1/get/{query.type_code}/{query.freq_code}/{query.cl_code}"
        max_records, source = DATA_MAX_RECORDS, SOURCE_API
        headers = {"Ocp-Apim-Subscription-Key": api_key}
    else:
        endpoint = f"{BASE}/public/v1/preview/{query.type_code}/{query.freq_code}/{query.cl_code}"
        max_records, source = PREVIEW_MAX_RECORDS, SOURCE_PREVIEW
        headers = {}
    params = query.params(max_records)
    request_url = endpoint + "?" + urlencode(params)  # キーを含まない

    resp = None
    for attempt in range(retries + 1):
        try:
            resp = session.get(endpoint, params=params, headers=headers, timeout=120)
        except requests.RequestException as e:
            if attempt == retries:
                raise ComtradeError(f"Comtrade に接続できませんでした: {e}") from e
            time.sleep(2 ** attempt)
            continue
        if resp.status_code in (429, 500, 502, 503, 504) and attempt < retries:
            time.sleep(2 ** attempt)
            continue
        break
    retrieved_at = clock()
    if resp.status_code != 200:
        body = resp.text[:300] if hasattr(resp, "text") else ""
        hint = {401: "APIキーが無効です", 403: "アクセスが拒否されました（キーまたは利用枠）",
                429: "利用回数の上限に達しました。時間をおいて再実行してください"}.get(resp.status_code, "")
        raise ComtradeError(f"HTTP {resp.status_code} {hint} {body}".strip())

    content: bytes = resp.content
    try:
        payload = json.loads(content.decode("utf-8-sig"))
    except ValueError as e:
        raise ComtradeError("応答がJSONとして読めませんでした") from e
    if payload.get("error"):
        raise ComtradeError(f"Comtrade がエラーを返しました: {payload['error']}")
    data = payload.get("data")
    if data is None:
        raise ComtradeError("応答に data 項目がありません")

    fetch_id = new_fetch_id(retrieved_at)
    raw_dir.mkdir(parents=True, exist_ok=True)
    raw_path = raw_dir / f"{fetch_id}.json"
    raw_path.write_bytes(content)
    sha = hashlib.sha256(content).hexdigest()

    flows = normalize_records(data)
    rec = FetchRecord(
        fetch_id=fetch_id, source=source, retrieved_at=retrieved_at, endpoint=endpoint,
        request_url=request_url, params=params, http_status=resp.status_code,
        record_count=len(data), max_records=max_records,
        truncated_suspected=len(data) >= max_records,
        response_sha256=sha, raw_path=str(raw_path), app_version=__version__,
    )
    store.save(rec, flows)
    return rec


def import_csv(
    path: Path,
    store: Store,
    raw_dir: Path,
    retrieved_at: datetime,
    clock: Callable[[], datetime] = _utcnow,
) -> FetchRecord:
    """Comtrade 公式サイトからダウンロードしたCSVを取り込む。取得日は利用者が指定する。"""
    if retrieved_at.tzinfo is None:
        raise ValueError("取得日時はタイムゾーン付きで指定してください")
    content = Path(path).read_bytes()
    df = pd.read_csv(Path(path), dtype=str, keep_default_na=False, encoding="utf-8-sig")
    records = df.to_dict(orient="records")
    flows = normalize_records(records)
    fetch_id = new_fetch_id(clock())
    raw_dir.mkdir(parents=True, exist_ok=True)
    raw_path = raw_dir / f"{fetch_id}.csv"
    raw_path.write_bytes(content)
    rec = FetchRecord(
        fetch_id=fetch_id, source=SOURCE_CSV, retrieved_at=retrieved_at,
        endpoint="manual_csv", request_url=None, params={"file_name": Path(path).name},
        record_count=len(records), response_sha256=hashlib.sha256(content).hexdigest(),
        raw_path=str(raw_path), app_version=__version__,
        note="取得日時は利用者の申告値",
    )
    store.save(rec, flows)
    return rec
