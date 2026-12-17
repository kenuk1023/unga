"""貿易ネットワークの構築と可視化（決定的な円形レイアウト）。"""
from __future__ import annotations

import math

import pandas as pd
import plotly.graph_objects as go

from .normalize import WORLD_CODE


def build_edges(df: pd.DataFrame, period: str, cmd_code: str, top_n: int = 60) -> pd.DataFrame:
    """輸入報告（flow=M）から 供給国→輸入国 の辺を作る。欠損値の辺は除外し件数を属性に残す。"""
    d = df[(df["period"].astype(str) == str(period)) & (df["cmd_code"] == cmd_code)
           & (df["flow_code"] == "M") & (df["partner_code"] != WORLD_CODE)].copy()
    d = d[d["primary_value"].notna()]
    d["value"] = d["primary_value"].astype(float)
    d = d[d["value"] > 0]
    edges = pd.DataFrame({
        "source_code": d["partner_code"].astype(int),
        "source_label": d["partner_iso"].fillna(d["partner_desc"]).fillna(d["partner_code"].astype(str)),
        "target_code": d["reporter_code"].astype(int),
        "target_label": d["reporter_iso"].fillna(d["reporter_desc"]).fillna(d["reporter_code"].astype(str)),
        "value": d["value"],
    })
    edges = edges.sort_values(["value", "source_code", "target_code"], ascending=[False, True, True],
                              kind="mergesort").head(top_n)
    return edges.reset_index(drop=True)


def layout(edges: pd.DataFrame) -> pd.DataFrame:
    labels: dict[int, str] = {}
    for c, l in zip(edges["source_code"], edges["source_label"]):
        labels.setdefault(int(c), str(l))
    for c, l in zip(edges["target_code"], edges["target_label"]):
        labels.setdefault(int(c), str(l))
    through = {c: 0.0 for c in labels}
    for s, t, v in zip(edges["source_code"], edges["target_code"], edges["value"]):
        through[int(s)] += v
        through[int(t)] += v
    order = sorted(labels, key=lambda c: (-through[c], c))
    n = max(len(order), 1)
    rows = []
    for i, c in enumerate(order):
        a = 2 * math.pi * i / n
        rows.append({"code": c, "label": labels[c], "x": math.cos(a), "y": math.sin(a), "throughput": through[c]})
    return pd.DataFrame(rows)


def figure(edges: pd.DataFrame, title: str = "") -> go.Figure:
    fig = go.Figure()
    if edges.empty:
        fig.update_layout(title=title + "（表示できる取引がありません）")
        return fig
    nodes = layout(edges).set_index("code")
    vmax = float(edges["value"].max())
    for _, e in edges.iterrows():
        s, t = nodes.loc[int(e["source_code"])], nodes.loc[int(e["target_code"])]
        fig.add_trace(go.Scatter(
            x=[s.x, t.x], y=[s.y, t.y], mode="lines",
            line=dict(width=0.5 + 7.5 * e["value"] / vmax, color="rgba(70,100,160,0.45)"),
            hoverinfo="text", text=f"{e['source_label']} → {e['target_label']}: {e['value']:,.0f} USD",
            showlegend=False))
    fig.add_trace(go.Scatter(
        x=nodes["x"], y=nodes["y"], mode="markers+text", text=nodes["label"], textposition="top center",
        marker=dict(size=8 + 22 * (nodes["throughput"] / nodes["throughput"].max()), color="#1f4e79"),
        hovertext=[f"{l}: {v:,.0f} USD" for l, v in zip(nodes["label"], nodes["throughput"])],
        hoverinfo="text", showlegend=False))
    fig.update_layout(title=title, xaxis=dict(visible=False), yaxis=dict(visible=False, scaleanchor="x"),
                      height=650, margin=dict(l=10, r=10, t=50, b=10), plot_bgcolor="white")
    return fig
