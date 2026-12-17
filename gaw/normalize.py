"""Comtrade の応答（JSON / 公式CSV）を内部の列名に統一する。

原則: 値が無いものは None（NULL）のまま残し、0 で埋めない。
"""
from __future__ import annotations

import math
from typing import Any, Iterable

import pandas as pd

# Comtrade の項目名 -> 内部列名
FIELD_MAP: dict[str, str] = {
    "freqCode": "freq_code",
    "classificationCode": "classification",
    "period": "period",
    "refYear": "ref_year",
    "refMonth": "ref_month",
    "reporterCode": "reporter_code",
    "reporterISO": "reporter_iso",
    "reporterDesc": "reporter_desc",
    "partnerCode": "partner_code",
    "partnerISO": "partner_iso",
    "partnerDesc": "partner_desc",
    "partner2Code": "partner2_code",
    "flowCode": "flow_code",
    "cmdCode": "cmd_code",
    "cmdDesc": "cmd_desc",
    "customsCode": "customs_code",
    "motCode": "mot_code",
    "primaryValue": "primary_value",
    "cifvalue": "cif_value",
    "fobvalue": "fob_value",
    "netWgt": "net_wgt",
    "qty": "qty",
    "qtyUnitCode": "qty_unit_code",
    "isReported": "is_reported",
    "isAggregate": "is_aggregate",
}

TRADE_COLUMNS: list[str] = [
    "freq_code", "classification", "period", "ref_year", "ref_month",
    "reporter_code", "reporter_iso", "reporter_desc",
    "partner_code", "partner_iso", "partner_desc",
    "flow_code", "cmd_code", "cmd_desc",
    "primary_value", "cif_value", "fob_value", "net_wgt", "qty", "qty_unit_code",
    "is_reported", "is_aggregate",
]

NUMERIC = {"primary_value", "cif_value", "fob_value", "net_wgt", "qty"}
INTS = {"reporter_code", "partner_code", "partner2_code", "mot_code", "ref_year", "ref_month", "qty_unit_code"}
STRS = {"period", "cmd_code", "flow_code", "freq_code", "classification", "customs_code"}
BOOLS = {"is_reported", "is_aggregate"}

WORLD_CODE = 0
_LOWER_MAP = {k.lower(): v for k, v in FIELD_MAP.items()}


def is_missing(v: Any) -> bool:
    if v is None:
        return True
    if isinstance(v, float) and math.isnan(v):
        return True
    if isinstance(v, str) and v.strip() in {"", "NA", "N/A", "null", "None", "nan"}:
        return True
    try:
        return bool(pd.isna(v))
    except (TypeError, ValueError):
        return False


def _num(v: Any) -> float | None:
    if is_missing(v):
        return None
    try:
        return float(str(v).replace(",", "")) if isinstance(v, str) else float(v)
    except ValueError:
        return None


def _int(v: Any) -> int | None:
    f = _num(v)
    return None if f is None else int(f)


def _bool(v: Any) -> bool | None:
    if is_missing(v):
        return None
    if isinstance(v, str):
        return v.strip().lower() in {"true", "1", "yes"}
    return bool(v)


def _str(v: Any) -> str | None:
    if is_missing(v):
        return None
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    return str(v).strip()


def normalize_record(rec: dict[str, Any]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in rec.items():
        col = _LOWER_MAP.get(str(k).strip().lower())
        if col is None:
            continue
        if col in NUMERIC:
            out[col] = _num(v)
        elif col in INTS:
            out[col] = _int(v)
        elif col in BOOLS:
            out[col] = _bool(v)
        elif col in STRS:
            out[col] = _str(v)
        else:
            out[col] = None if is_missing(v) else str(v).strip()
    return out


def _is_total_breakdown(r: dict[str, Any]) -> bool:
    """二次相手国・税関手続・輸送手段の内訳行を除外し、合計行のみ残す（二重計上防止）。"""
    p2 = r.get("partner2_code")
    mot = r.get("mot_code")
    cus = r.get("customs_code")
    return (p2 in (None, 0)) and (mot in (None, 0)) and (cus in (None, "C00"))


def normalize_records(records: Iterable[dict[str, Any]]) -> pd.DataFrame:
    rows = [normalize_record(r) for r in records]
    rows = [r for r in rows if _is_total_breakdown(r)]
    df = pd.DataFrame(rows)
    for c in TRADE_COLUMNS:
        if c not in df.columns:
            df[c] = None
    df = df[TRADE_COLUMNS].copy()
    for c in NUMERIC:
        df[c] = pd.to_numeric(df[c], errors="coerce").astype("Float64")
    for c in INTS & set(TRADE_COLUMNS):
        df[c] = pd.to_numeric(df[c], errors="coerce").astype("Int64")
    for c in BOOLS:
        df[c] = df[c].astype("boolean")
    # 年が無い場合は period から補完（period は YYYY または YYYYMM）
    if len(df):
        yr = df["period"].astype("string").str.slice(0, 4)
        df["ref_year"] = df["ref_year"].fillna(pd.to_numeric(yr, errors="coerce").astype("Int64"))
        df["flow_code"] = df["flow_code"].astype("string").str.upper()
    required = ["period", "reporter_code", "partner_code", "flow_code", "cmd_code"]
    bad = df[required].isna().any(axis=1)
    if bad.any():
        raise ValueError(f"必須項目（{', '.join(required)}）が欠けた行が {int(bad.sum())} 行あります")
    return df.reset_index(drop=True)
