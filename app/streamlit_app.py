"""Geopolitical Analysis Workbench — 経済安全保障分析（Streamlit 画面）。

起動: streamlit run app/streamlit_app.py
"""
from __future__ import annotations

import sys
from datetime import datetime, time, timezone
from pathlib import Path

import pandas as pd
import plotly.express as px
import streamlit as st

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from gaw import __version__  # noqa: E402
from gaw.comtrade import ComtradeError, Query, fetch_and_store, import_csv  # noqa: E402
from gaw.config import load_settings  # noqa: E402
from gaw.export import provenance_of, to_csv_bytes  # noqa: E402
from gaw.metrics import (concentration_over_time, net_import_ratio, partner_dependence,  # noqa: E402
                         supplier_shares)
from gaw.network import build_edges, figure  # noqa: E402
from gaw.reference import fetch_reference, load_cached  # noqa: E402
from gaw.simulation import simulate_disruption  # noqa: E402
from gaw.storage import Store  # noqa: E402

st.set_page_config(page_title="Geopolitical Analysis Workbench", layout="wide")
settings = load_settings()
store = Store(settings.db_path)
REF_DIR = settings.data_dir / "reference"


# ---------- 共通部品 ----------
def parse_codes(text: str, as_int: bool = True) -> list:
    items = [t.strip() for t in text.replace("、", ",").split(",") if t.strip()]
    if as_int:
        return [int(t) for t in items]
    return items


def fmt_usd(v) -> str:
    return "データなし" if v is None or pd.isna(v) else f"{v:,.0f} USD"


def fmt_pct(v) -> str:
    return "データなし" if v is None or pd.isna(v) else f"{v * 100:.1f}%"


def provenance_caption(df: pd.DataFrame) -> None:
    p = provenance_of(df)
    if not p:
        return
    st.caption(
        f"出典: {', '.join(p.get('sources', []))} ／ 取得日時(UTC): {p.get('retrieved_at_min', '')}"
        f"〜{p.get('retrieved_at_max', '')} ／ 取得ID: {', '.join(p.get('fetch_ids', []))}"
    )


def download(df: pd.DataFrame, meta: dict, name: str, key: str) -> None:
    meta = {**meta, **provenance_of(df)}
    st.download_button("CSVで保存", to_csv_bytes(df, meta), file_name=name, mime="text/csv", key=key)


def options() -> pd.DataFrame:
    return store.options()


def select_series(prefix: str, flow_default: str = "M"):
    """保存済みデータから 報告国・品目・流れ を選ぶ。"""
    opt = options()
    if opt.empty:
        st.info("まだデータがありません。「① データ取得」タブで取得してください。")
        return None
    c1, c2, c3 = st.columns(3)
    reps = opt.drop_duplicates("reporter_code")
    rep = c1.selectbox("報告国（分析対象の国）", reps["reporter_code"].tolist(), key=prefix + "rep",
                       format_func=lambda c: f"{c} {reps.set_index('reporter_code').loc[c, 'reporter_desc'] or ''}")
    o2 = opt[opt["reporter_code"] == rep].drop_duplicates("cmd_code")
    cmd = c2.selectbox("品目（HSコード）", o2["cmd_code"].tolist(), key=prefix + "cmd",
                       format_func=lambda c: f"{c} {o2.set_index('cmd_code').loc[c, 'cmd_desc'] or ''}")
    flows = sorted(opt[(opt["reporter_code"] == rep) & (opt["cmd_code"] == cmd)]["flow_code"].unique())
    flow = c3.selectbox("貿易の流れ", flows, index=flows.index(flow_default) if flow_default in flows else 0,
                        key=prefix + "flow", format_func=lambda f: {"M": "M 輸入", "X": "X 輸出"}.get(f, f))
    df = store.query(reporter_code=int(rep), cmd_code=cmd, flow_code=flow)
    return int(rep), cmd, flow, df


# ---------- 画面 ----------
st.title("Geopolitical Analysis Workbench")
st.caption(f"v{__version__} ／ 経済安全保障分析（公開情報: UN Comtrade のみ使用）")

tabs = st.tabs(["① データ取得", "② 依存度分析", "③ 貿易ネットワーク", "④ 供給途絶シミュレーション", "取得履歴"])

# ① データ取得
with tabs[0]:
    st.subheader("UN Comtrade から取得")
    st.markdown(
        "国コードは国連の数値コード（例: 日本=392, 中国=156, 米国=842, 韓国=410, ドイツ=276）。"
        "正式な一覧は下の「参照リスト」で取得できます。品目は HS コード（例: 2846=希土類化合物, 8541=半導体デバイス）。"
    )
    with st.form("fetch"):
        c1, c2 = st.columns(2)
        reporters = c1.text_input("報告国コード（複数はカンマ区切り）", "392")
        cmds = c2.text_input("HSコード（複数はカンマ区切り、TOTAL=全品目）", "2846")
        c3, c4, c5 = st.columns(3)
        y_from = c3.number_input("開始年", 1990, 2100, 2019)
        y_to = c4.number_input("終了年", 1990, 2100, 2023)
        flows = c5.multiselect("貿易の流れ", ["M", "X"], default=["M"],
                               format_func=lambda f: {"M": "輸入", "X": "輸出"}[f])
        partners = st.text_input("相手国コード（空欄=全ての相手国。0=World 計）", "")
        key_in = st.text_input("APIキー（任意。空欄なら .env の値、それも無ければ無料プレビュー）", type="password")
        submitted = st.form_submit_button("取得する")
    if submitted:
        try:
            q = Query(
                reporter_codes=tuple(parse_codes(reporters)),
                periods=tuple(str(y) for y in range(int(y_from), int(y_to) + 1)),
                cmd_codes=tuple(parse_codes(cmds, as_int=False)),
                flow_codes=tuple(flows),
                partner_codes=tuple(parse_codes(partners)) if partners.strip() else None,
            )
            with st.spinner("取得中…"):
                rec = fetch_and_store(q, store, settings.raw_dir, api_key=key_in or settings.api_key)
            st.success(f"{rec.record_count} 件を取得しました（取得ID: {rec.fetch_id}）")
            if rec.truncated_suspected:
                st.warning("取得件数が上限に達しました。結果が途中で切れている可能性があります。"
                           "期間や品目を分けて取得するか、無料APIキーを設定してください。")
        except (ValueError, ComtradeError) as e:
            st.error(f"取得できませんでした: {e}")

    st.subheader("Comtrade 公式サイトの CSV を取り込む")
    st.caption("comtradeplus.un.org でダウンロードした CSV をそのまま取り込めます。取得日は実際にダウンロードした日を入力してください。")
    up = st.file_uploader("CSVファイル", type=["csv"])
    d = st.date_input("ダウンロードした日", value=None)
    if st.button("CSVを取り込む", disabled=up is None or d is None):
        tmp = settings.data_dir / "uploads" / up.name
        tmp.parent.mkdir(parents=True, exist_ok=True)
        tmp.write_bytes(up.getvalue())
        try:
            rec = import_csv(tmp, store, settings.raw_dir,
                             retrieved_at=datetime.combine(d, time(0, 0), tzinfo=timezone.utc))
            st.success(f"{rec.record_count} 行を取り込みました（取得ID: {rec.fetch_id}）")
        except ValueError as e:
            st.error(f"取り込めませんでした: {e}")

    st.subheader("参照リスト（国・地域コード）")
    ref, meta = load_cached("reporters", REF_DIR)
    if st.button("Comtrade から国コード一覧を取得"):
        try:
            ref = fetch_reference("reporters", REF_DIR)
            ref, meta = load_cached("reporters", REF_DIR)
        except Exception as e:  # noqa: BLE001
            st.error(f"取得できませんでした: {e}")
    if ref is not None:
        st.caption(f"出典: {meta.get('source') if meta else '不明'} ／ 取得日時: {meta.get('retrieved_at') if meta else '不明'}")
        kw = st.text_input("国名で検索（英語）", "")
        st.dataframe(ref[ref["label"].str.contains(kw, case=False)] if kw else ref, height=250)

# ② 依存度分析
with tabs[1]:
    sel = select_series("a_")
    if sel:
        rep, cmd, flow, df = sel
        periods = sorted(df["period"].astype(str).unique())
        period = st.selectbox("期間", periods, index=len(periods) - 1)
        table, s = supplier_shares(df, period)
        c = st.columns(6)
        c[0].metric("HHI（0〜10,000）", "データなし" if s.hhi is None else f"{s.hhi:,.0f}")
        c[1].metric("集中度区分", s.hhi_class or "データなし")
        c[2].metric("最大供給国", s.top_partner or "データなし")
        c[3].metric("最大供給国のシェア", fmt_pct(s.cr1))
        c[4].metric("上位3か国シェア", fmt_pct(s.cr3))
        c[5].metric("World 計（報告値）", fmt_usd(s.world_total))
        st.caption(
            f"値のある相手国 {s.n_partners_valued}（うちゼロ {s.n_partners_zero}）／ 欠損 {s.n_partners_missing}。"
            f"相手国合計 / World 計（カバー率）: {fmt_pct(s.coverage)}。"
            "欠損はゼロとして計算していません。HHI区分: 1,000未満=低集中、1,000〜1,800=中程度、1,800超=高集中"
            "（米司法省・FTC 2023年合併ガイドラインの区分を参考値として使用）。"
        )
        if flow == "M":
            ex = store.query(reporter_code=rep, cmd_code=cmd, flow_code="X", periods=[period], partner_code=0)
            x = float(ex["primary_value"].iloc[0]) if len(ex) and not pd.isna(ex["primary_value"].iloc[0]) else None
            nir = net_import_ratio(s.world_total, x)
            st.write(f"純輸入比率 (輸入−輸出)/(輸入+輸出): **{'データなし（輸出のWorld計が未取得）' if nir is None else f'{nir:+.2f}'}**"
                     "　※国内生産を含まないため「消費に占める輸入割合」ではありません。")
        valued = table[table["value"].notna()].head(15)
        if len(valued):
            fig = px.bar(valued, x="share", y="partner_label", orientation="h",
                         labels={"share": "シェア", "partner_label": "相手国"}, title=f"{period} 相手国別シェア（上位15）")
            fig.update_layout(yaxis={"categoryorder": "total ascending"}, xaxis_tickformat=".0%")
            st.plotly_chart(fig, use_container_width=True)
        st.dataframe(table, use_container_width=True)
        provenance_caption(table)
        download(table, {"title": "相手国別シェア", "reporter": rep, "cmd": cmd, "flow": flow, "period": period,
                         "summary": s.as_dict()}, f"shares_{rep}_{cmd}_{flow}_{period}.csv", "dl_shares")

        st.subheader("推移")
        ts = concentration_over_time(df)
        if len(ts) > 1:
            st.plotly_chart(px.line(ts, x="period", y="hhi", markers=True, title="HHI の推移",
                                    labels={"hhi": "HHI", "period": "期間"}), use_container_width=True)
        partner_opts = table[table["value"].notna()]["partner_code"].tolist()
        if partner_opts:
            labels = dict(zip(table["partner_code"], table["partner_label"]))
            pc = st.selectbox("特定の相手国への依存度の推移", partner_opts, format_func=lambda c: labels.get(c, str(c)))
            dep = partner_dependence(df, int(pc))
            st.plotly_chart(px.line(dep, x="period", y="share", markers=True, title=f"{labels.get(pc)} のシェア",
                                    labels={"share": "シェア", "period": "期間"}).update_yaxes(tickformat=".0%"),
                            use_container_width=True)
            st.caption("データの無い期間は線が途切れます（ゼロではありません）。")
        st.dataframe(ts, use_container_width=True)
        download(ts.assign(reporter=rep, cmd=cmd, flow=flow),
                 {"title": "集中度の推移", "reporter": rep, "cmd": cmd, "flow": flow, **provenance_of(df)},
                 f"timeseries_{rep}_{cmd}_{flow}.csv", "dl_ts")

# ③ 貿易ネットワーク
with tabs[2]:
    opt = options()
    opt_m = opt[opt["flow_code"] == "M"] if not opt.empty else opt
    if opt_m.empty:
        st.info("輸入データがありません。複数の報告国の輸入を取得すると、供給国→輸入国のネットワークを表示します。")
    else:
        c1, c2, c3 = st.columns(3)
        cmd = c1.selectbox("品目", sorted(opt_m["cmd_code"].unique()), key="n_cmd")
        per = c2.selectbox("期間", sorted(opt_m[opt_m["cmd_code"] == cmd]["period"].unique()), key="n_per")
        top_n = c3.slider("表示する取引の数（金額の大きい順）", 10, 200, 60)
        ndf = store.query(cmd_code=cmd, flow_code="M", periods=[per])
        edges = build_edges(ndf, per, cmd, top_n=top_n)
        st.plotly_chart(figure(edges, f"{cmd} {per} 供給国 → 輸入国（輸入国側の報告値）"), use_container_width=True)
        st.caption(f"表示中の輸入国: {ndf['reporter_code'].nunique()} か国。欠損・ゼロの取引は線を引いていません。")
        provenance_caption(ndf)
        st.dataframe(edges, use_container_width=True)
        download(edges, {"title": "貿易ネットワーク", "cmd": cmd, "period": per, "top_n": top_n, **provenance_of(ndf)},
                 f"network_{cmd}_{per}.csv", "dl_net")

# ④ 供給途絶シミュレーション
with tabs[3]:
    st.info("この試算は、入力した仮定に基づく機械的な計算であり、将来の予測ではありません。")
    sel = select_series("s_")
    if sel:
        rep, cmd, flow, df = sel
        if flow != "M":
            st.warning("供給途絶シミュレーションは輸入（M）データで行います。")
        else:
            per = st.selectbox("期間", sorted(df["period"].astype(str).unique())[::-1], key="s_per")
            table, s = supplier_shares(df, per)
            valued = table[table["value"].notna()]
            labels = dict(zip(valued["partner_code"], valued["partner_label"]))
            disrupted = st.multiselect("途絶する供給国", valued["partner_code"].tolist(),
                                       default=valued["partner_code"].tolist()[:1], format_func=lambda c: labels[c])
            c1, c2 = st.columns(2)
            rate = c1.slider("途絶率", 0, 100, 100, format="%d%%") / 100
            alpha = c2.slider("代替国が他国向け輸出から振り向けられる割合（仮定）", 0, 100, 20, format="%d%%") / 100
            alts = [c for c in valued["partner_code"].tolist() if c not in disrupted]
            xdf = store.query(cmd_code=cmd, flow_code="X", periods=[per], partner_code=0)
            xmap = {int(r.reporter_code): (None if pd.isna(r.primary_value) else float(r.primary_value))
                    for r in xdf.itertuples()}
            missing_alts = [c for c in alts if c not in xmap]
            if missing_alts:
                st.write(f"代替国 {len(missing_alts)} か国の世界向け輸出データが未取得です（未取得の国の代替能力は「不明」として扱い、ゼロとは見なしません）。")
                if st.button("代替国の世界向け輸出を Comtrade から取得"):
                    try:
                        fetch_and_store(Query(reporter_codes=tuple(int(c) for c in missing_alts), periods=(per,),
                                              cmd_codes=(cmd,), flow_codes=("X",), partner_codes=(0,)),
                                        store, settings.raw_dir, api_key=settings.api_key)
                        st.rerun()
                    except (ValueError, ComtradeError) as e:
                        st.error(f"取得できませんでした: {e}")
            if disrupted and s.partner_sum:
                res, detail = simulate_disruption(table, disrupted, rate, alpha, xmap)
                c = st.columns(4)
                c[0].metric(f"不足額（途絶前の {fmt_pct(res.shortfall_share)}）", fmt_usd(res.shortfall))
                c[1].metric("代替で埋まる額", fmt_usd(res.covered))
                c[2].metric(f"残る不足額（途絶前の {fmt_pct(res.residual_gap_share)}）", fmt_usd(res.residual_gap))
                c[3].metric("HHI 途絶前→後",
                            f"{res.hhi_before:,.0f} → {'—' if res.hhi_after is None else f'{res.hhi_after:,.0f}'}")
                st.caption(f"代替国 {res.n_alternatives} か国中、輸出データ不明 {res.n_alternatives_unknown} か国"
                           "（不明の国の代替能力は「代替で埋まる額」に含めていません）。")
                plot = detail.assign(label=detail["partner_label"]).melt(
                    id_vars="label", value_vars=["value", "value_after"], var_name="状態", value_name="輸入額")
                plot["状態"] = plot["状態"].map({"value": "途絶前", "value_after": "途絶後"})
                st.plotly_chart(px.bar(plot.head(40), x="輸入額", y="label", color="状態", barmode="group",
                                       orientation="h", labels={"label": "供給国"}), use_container_width=True)
                st.dataframe(detail, use_container_width=True)
                provenance_caption(df)
                download(detail, {"title": "供給途絶シミュレーション", "reporter": rep, "cmd": cmd, "period": per,
                                  "disrupted": disrupted, "result": res.as_dict(),
                                  "note": "仮定に基づく機械的試算であり予測ではない", **provenance_of(pd.concat([df, xdf]))},
                         f"disruption_{rep}_{cmd}_{per}.csv", "dl_sim")

# 取得履歴
with tabs[4]:
    log = store.fetch_log()
    st.dataframe(log, use_container_width=True)
    st.caption("生の応答は data/raw フォルダに保存され、response_sha256 で改変がないか確認できます。")

store.close()
