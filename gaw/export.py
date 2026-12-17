"""CSVエクスポート。出典・取得日・計算条件・結果ハッシュを先頭の # 行に記載する。

- 欠損は "NA"、ゼロは "0" と書き分ける。
- Windows の Excel で文字化けしないよう UTF-8（BOM付き）で出力する。
- 読み戻し: pandas.read_csv(path, comment="#", na_values=["NA"], keep_default_na=False)
"""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from typing import Any

import pandas as pd

from . import __version__

NA_REP = "NA"


def body_csv(df: pd.DataFrame) -> str:
    return df.to_csv(index=False, na_rep=NA_REP, lineterminator="\n")


def result_hash(df: pd.DataFrame) -> str:
    return hashlib.sha256(body_csv(df).encode("utf-8")).hexdigest()


def provenance_of(df: pd.DataFrame) -> dict[str, Any]:
    out: dict[str, Any] = {}
    if "source" in df.columns:
        out["sources"] = sorted(str(s) for s in df["source"].dropna().unique())
    if "fetch_id" in df.columns:
        out["fetch_ids"] = sorted(str(s) for s in df["fetch_id"].dropna().unique())
    if "retrieved_at" in df.columns and df["retrieved_at"].notna().any():
        ts = pd.to_datetime(df["retrieved_at"], utc=True)
        out["retrieved_at_min"] = ts.min().isoformat()
        out["retrieved_at_max"] = ts.max().isoformat()
    return out


def to_csv_bytes(df: pd.DataFrame, meta: dict[str, Any], exported_at: datetime | None = None) -> bytes:
    if not meta.get("sources") and "source" not in df.columns:
        raise ValueError("出典（sources）が無いデータは出力できません")
    m = dict(meta)
    m.setdefault("exported_at", (exported_at or datetime.now(timezone.utc)).isoformat())
    m["app"] = f"Geopolitical Analysis Workbench {__version__}"
    m["missing_value_marker"] = NA_REP
    m["result_sha256"] = result_hash(df)
    header = "".join(f"# {k}: {json.dumps(v, ensure_ascii=False, sort_keys=True, default=str)}\n"
                     for k, v in m.items())
    return ("\ufeff" + header + body_csv(df)).encode("utf-8")
