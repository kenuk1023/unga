import io

import pandas as pd
import pytest

from gaw.export import provenance_of, result_hash, to_csv_bytes
from gaw.metrics import supplier_shares
from gaw.network import build_edges, figure, layout
from gaw.normalize import normalize_records
from gaw.simulation import simulate_disruption
from tests.conftest import rec


@pytest.fixture
def shares(loaded_store):
    df = loaded_store.query(reporter_code=392, cmd_code="2846", flow_code="M")
    return supplier_shares(df, "2023")[0]


def test_disruption_hand_calculation(shares):
    res, detail = simulate_disruption(shares, [156], 1.0, 0.5, {704: 1300.0, 250: 100.0, 36: None})
    assert res.baseline_total == 1000 and res.shortfall == 600
    assert res.substitutable == pytest.approx(500)  # VNM 0.5*(1300-300), FRA 0
    assert res.covered == pytest.approx(500) and res.residual_gap == pytest.approx(100)
    assert res.n_alternatives_unknown == 1  # AUS
    assert res.hhi_before == pytest.approx(4600)
    assert res.hhi_after == pytest.approx(((800 / 900) ** 2 + (100 / 900) ** 2) * 10000)
    after = dict(zip(detail["partner_code"], detail["value_after"]))
    assert after[156] == 0 and after[704] == pytest.approx(800)


def test_disruption_partial_and_no_capacity(shares):
    res, _ = simulate_disruption(shares, [156], 0.5, 0.5)
    assert res.shortfall == 300 and res.covered == 0 and res.n_alternatives_unknown == 3


@pytest.mark.parametrize("args", [([156], 1.5, 0.5), ([], 1.0, 0.5), ([156], 1.0, -0.1)])
def test_disruption_validation(shares, args):
    with pytest.raises(ValueError):
        simulate_disruption(shares, *args)


def _net_df():
    return normalize_records([rec(392, 156, 600.0), rec(392, 704, 300.0), rec(392, 0, 900.0),
                              rec(410, 156, 500.0), rec(410, 36, None), rec(410, 842, 0.0)])


def test_edges_exclude_world_missing_zero():
    e = build_edges(_net_df(), "2023", "2846")
    assert len(e) == 3
    assert 0 not in e["source_code"].tolist()
    assert e["value"].tolist() == [600.0, 500.0, 300.0]


def test_layout_deterministic_and_figure():
    e = build_edges(_net_df(), "2023", "2846")
    l1, l2 = layout(e), layout(e.iloc[::-1].reset_index(drop=True))
    pd.testing.assert_frame_equal(l1, l2)
    fig = figure(e, "t")
    assert len(fig.data) == len(e) + 1
    assert "表示できる" in figure(e.iloc[0:0], "t").layout.title.text


def test_csv_export_metadata_and_na(shares):
    meta = {"title": "test", **provenance_of(shares)}
    b = to_csv_bytes(shares, meta, exported_at=pd.Timestamp("2026-01-01", tz="UTC"))
    text = b.decode("utf-8-sig")
    assert "# sources:" in text and "# fetch_ids:" in text and "# result_sha256:" in text
    back = pd.read_csv(io.StringIO(text), comment="#", na_values=["NA"], keep_default_na=False)
    v = dict(zip(back["partner_code"], back["value"]))
    assert pd.isna(v[842]) and v[36] == 0
    assert result_hash(shares) == result_hash(shares.copy())


def test_export_requires_source():
    with pytest.raises(ValueError):
        to_csv_bytes(pd.DataFrame({"a": [1]}), {})
