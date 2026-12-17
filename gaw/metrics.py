"""輸入依存度と集中度（HHI）の計算。全て副作用のない純粋関数。

欠損（NULL）はゼロとして扱わず、計算から除外したうえで件数を返す。
"""
from __future__ import annotations

from dataclasses import asdict, dataclass

import pandas as pd

from .normalize import WORLD_CODE

HHI_MODERATE = 1000.0  # 米DOJ/FTC 2023 Merger Guidelines の区分（参考値）
HHI_HIGH = 1800.0


@dataclass(frozen=True)
class ConcentrationSummary:
    period: str
    world_total: float | None       # Comtrade が報告した World 計（無ければ None）
    partner_sum: float | None       # 相手国別の合計（値のある国のみ）
    n_partners_valued: int          # 値のある相手国数（0 を含む）
    n_partners_zero: int            # 値が 0 の相手国数
    n_partners_missing: int         # 値が欠損の相手国数
    coverage: float | None          # partner_sum / world_total
    hhi: float | None               # 0〜10,000
    hhi_class: str | None
    cr1: float | None
    cr3: float | None
    top_partner: str | None

    def as_dict(self) -> dict:
        return asdict(self)


def classify_hhi(hhi: float | None) -> str | None:
    if hhi is None:
        return None
    if hhi > HHI_HIGH:
        return "高集中"
    if hhi >= HHI_MODERATE:
        return "中程度"
    return "低集中"


def _check_unique(df: pd.DataFrame) -> None:
    keys = ["period", "reporter_code", "flow_code", "cmd_code", "partner_code"]
    dup = df.duplicated(keys, keep=False)
    if dup.any():
        raise ValueError("同じ相手国の行が重複しています。取得IDを1つに絞るか最新版を使ってください")


def _labels(d: pd.DataFrame) -> list[str]:
    if "partner_desc" not in d.columns:
        return [f"コード {int(c)}" for c in d["partner_code"]]
    return [f"コード {int(c)}" if (x is None or pd.isna(x)) else str(x)
            for c, x in zip(d["partner_code"], d["partner_desc"])]


def supplier_shares(df: pd.DataFrame, period: str) -> tuple[pd.DataFrame, ConcentrationSummary]:
    """1つの報告国・品目・流れ・期間について、相手国別シェアと集中度を計算する。"""
    d = df[df["period"].astype(str) == str(period)].copy()
    for col in ("reporter_code", "cmd_code", "flow_code"):
        if d[col].nunique() > 1:
            raise ValueError(f"{col} が複数含まれています。1つに絞ってください")
    _check_unique(d)
    world = d[d["partner_code"] == WORLD_CODE]
    world_total = None
    if len(world) and not pd.isna(world["primary_value"].iloc[0]):
        world_total = float(world["primary_value"].iloc[0])

    p = d[d["partner_code"] != WORLD_CODE].copy()
    p["value"] = p["primary_value"].astype("Float64")
    missing = p["value"].isna()
    valued = p[~missing].copy()
    total = float(valued["value"].sum()) if len(valued) else None

    if total is not None and total > 0:
        valued["share"] = valued["value"].astype(float) / total
    else:
        valued["share"] = None
    valued["partner_label"] = _labels(valued)
    valued = valued.sort_values(["value", "partner_code"], ascending=[False, True], kind="mergesort")
    valued["rank"] = range(1, len(valued) + 1)

    miss = p[missing].copy()
    miss["share"] = None
    miss["partner_label"] = _labels(miss)
    miss["rank"] = pd.NA
    miss = miss.sort_values("partner_code", kind="mergesort")

    table = pd.concat([valued, miss], ignore_index=True)
    table["status"] = table["value"].apply(lambda v: "欠損" if pd.isna(v) else ("ゼロ" if v == 0 else "値あり"))
    keep = ["rank", "partner_code", "partner_iso", "partner_label", "value", "share", "status",
            "fetch_id", "source", "retrieved_at"]
    table = table[[c for c in keep if c in table.columns]]

    hhi = cr1 = cr3 = None
    top = None
    if total is not None and total > 0:
        s = valued["share"].astype(float)
        hhi = float(((s * 100) ** 2).sum())
        cr1 = float(s.iloc[0])
        cr3 = float(s.iloc[:3].sum())
        top = str(valued["partner_label"].iloc[0])
    coverage = (total / world_total) if (total is not None and world_total) else None
    summary = ConcentrationSummary(
        period=str(period), world_total=world_total, partner_sum=total,
        n_partners_valued=int(len(valued)), n_partners_zero=int((valued["value"] == 0).sum()),
        n_partners_missing=int(missing.sum()), coverage=coverage, hhi=hhi,
        hhi_class=classify_hhi(hhi), cr1=cr1, cr3=cr3, top_partner=top,
    )
    return table.reset_index(drop=True), summary


def hhi_from_values(values: list[float | None]) -> float | None:
    """値のリストから HHI（0〜10,000）を計算。欠損は除外、合計0以下なら None。"""
    v = [float(x) for x in values if x is not None and not pd.isna(x)]
    if any(x < 0 for x in v):
        raise ValueError("負の貿易額は扱えません")
    t = sum(v)
    if t <= 0:
        return None
    return sum((100 * x / t) ** 2 for x in v)


def concentration_over_time(df: pd.DataFrame) -> pd.DataFrame:
    periods = sorted(df["period"].astype(str).unique())
    rows = [supplier_shares(df, p)[1].as_dict() for p in periods]
    return pd.DataFrame(rows)


def net_import_ratio(imports: float | None, exports: float | None) -> float | None:
    """(輸入−輸出)/(輸入+輸出)。どちらかが欠損、または両方0なら None。"""
    if imports is None or exports is None or pd.isna(imports) or pd.isna(exports):
        return None
    if imports + exports == 0:
        return None
    return (imports - exports) / (imports + exports)


def partner_dependence(df: pd.DataFrame, partner_code: int) -> pd.DataFrame:
    """特定の相手国への依存度（シェア）の推移。データの無い期間は欠損として返す。"""
    out = []
    for p in sorted(df["period"].astype(str).unique()):
        table, s = supplier_shares(df, p)
        row = table[table["partner_code"] == partner_code]
        if len(row) == 0:
            out.append({"period": p, "value": None, "share": None, "status": "報告なし"})
        else:
            r = row.iloc[0]
            out.append({"period": p, "value": None if pd.isna(r["value"]) else float(r["value"]),
                        "share": None if r["share"] is None or pd.isna(r["share"]) else float(r["share"]),
                        "status": r["status"]})
    return pd.DataFrame(out)
