"""供給途絶シミュレーション（仮定に基づく機械的な試算であり、予測ではない）。"""
from __future__ import annotations

from dataclasses import asdict, dataclass

import pandas as pd

from .metrics import hhi_from_values


@dataclass(frozen=True)
class DisruptionResult:
    baseline_total: float
    shortfall: float                 # 途絶による不足額
    shortfall_share: float           # 不足額 / 途絶前合計
    substitutable: float             # 代替可能額（データのある国のみ）
    covered: float                   # 実際に埋まる額
    residual_gap: float              # 残る不足額
    residual_gap_share: float
    n_alternatives: int
    n_alternatives_unknown: int      # 世界向け輸出データが無い代替国の数
    hhi_before: float | None
    hhi_after: float | None
    disruption_rate: float
    redirect_ratio: float

    def as_dict(self) -> dict:
        return asdict(self)


def simulate_disruption(
    shares: pd.DataFrame,
    disrupted: list[int],
    disruption_rate: float,
    redirect_ratio: float,
    exporter_world_exports: dict[int, float | None] | None = None,
) -> tuple[DisruptionResult, pd.DataFrame]:
    """
    shares: metrics.supplier_shares の結果表（partner_code, partner_label, value を使用）
    disrupted: 途絶する相手国コード
    disruption_rate: 途絶率 0〜1
    redirect_ratio: 代替国が自国の（対象国以外への）輸出のうち振り向けられる割合 0〜1（仮定）
    exporter_world_exports: 代替国の当該品目の世界向け輸出額 {相手国コード: 額 or None}
    """
    if not 0 <= disruption_rate <= 1 or not 0 <= redirect_ratio <= 1:
        raise ValueError("途絶率・振替率は0〜1で指定してください")
    if not disrupted:
        raise ValueError("途絶する国を1つ以上選んでください")
    exporter_world_exports = exporter_world_exports or {}
    t = shares[shares["value"].notna()].copy()
    t["value"] = t["value"].astype(float)
    baseline = float(t["value"].sum())
    if baseline <= 0:
        raise ValueError("途絶前の輸入額が0またはデータがないため試算できません")
    dset = set(int(c) for c in disrupted)
    t["disrupted"] = t["partner_code"].astype(int).isin(dset)
    t["lost"] = t["value"].where(t["disrupted"], 0.0) * disruption_rate
    shortfall = float(t["lost"].sum())

    alt = t[~t["disrupted"]].copy()
    caps, unknown = [], 0
    for _, r in alt.iterrows():
        x = exporter_world_exports.get(int(r["partner_code"]))
        if x is None or pd.isna(x):
            caps.append(None)
            unknown += 1
        else:
            caps.append(redirect_ratio * max(float(x) - float(r["value"]), 0.0))
    alt["capacity"] = caps
    substitutable = float(sum(c for c in caps if c is not None))
    covered = min(shortfall, substitutable)
    # 代替分は能力に比例して配分（決定的）
    alt["added"] = [((c / substitutable) * covered) if (c is not None and substitutable > 0) else 0.0
                    for c in caps]

    after = t[["partner_code", "value"]].copy()
    after["value"] = after["value"] - t["lost"]
    add_map = dict(zip(alt["partner_code"].astype(int), alt["added"]))
    after["value"] = after["value"] + after["partner_code"].astype(int).map(add_map).fillna(0.0)

    detail = t[["partner_code", "partner_label", "value", "disrupted", "lost"]].merge(
        alt[["partner_code", "capacity", "added"]], on="partner_code", how="left")
    detail["value_after"] = after["value"].values
    detail = detail.sort_values(["value", "partner_code"], ascending=[False, True], kind="mergesort")

    gap = shortfall - covered
    res = DisruptionResult(
        baseline_total=baseline, shortfall=shortfall, shortfall_share=shortfall / baseline,
        substitutable=substitutable, covered=covered, residual_gap=gap,
        residual_gap_share=gap / baseline, n_alternatives=int(len(alt)),
        n_alternatives_unknown=unknown, hhi_before=hhi_from_values(t["value"].tolist()),
        hhi_after=hhi_from_values(after["value"].tolist()),
        disruption_rate=disruption_rate, redirect_ratio=redirect_ratio,
    )
    return res, detail.reset_index(drop=True)
