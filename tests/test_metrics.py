import pandas as pd
import pytest

from gaw.metrics import (classify_hhi, concentration_over_time, hhi_from_values, net_import_ratio,
                         partner_dependence, supplier_shares)
from gaw.normalize import normalize_records
from tests.conftest import rec


def test_shares_and_hhi_match_hand_calculation(loaded_store):
    df = loaded_store.query(reporter_code=392, cmd_code="2846", flow_code="M")
    table, s = supplier_shares(df, "2023")
    # 合成値: CHN600 VNM300 FRA100 AUS0 USA欠損, World1000
    assert s.hhi == pytest.approx(3600 + 900 + 100)
    assert s.hhi_class == "高集中"
    assert s.cr1 == pytest.approx(0.6) and s.cr3 == pytest.approx(1.0)
    assert s.world_total == 1000 and s.coverage == pytest.approx(1.0)
    assert s.n_partners_missing == 1 and s.n_partners_zero == 1 and s.n_partners_valued == 4
    assert s.top_partner == "China"
    status = dict(zip(table["partner_code"], table["status"]))
    assert status[842] == "欠損" and status[36] == "ゼロ" and status[156] == "値あり"
    assert table["rank"].iloc[0] == 1 and table["partner_code"].iloc[0] == 156
    assert {"fetch_id", "source", "retrieved_at"} <= set(table.columns)


def test_all_missing_gives_none_not_zero():
    df = normalize_records([rec(1, 2, None), rec(1, 3, None)])
    _, s = supplier_shares(df, "2023")
    assert s.hhi is None and s.cr1 is None and s.partner_sum is None and s.n_partners_missing == 2


def test_all_zero_gives_none():
    df = normalize_records([rec(1, 2, 0.0), rec(1, 3, 0.0)])
    _, s = supplier_shares(df, "2023")
    assert s.hhi is None and s.partner_sum == 0


def test_world_missing_means_coverage_unknown():
    df = normalize_records([rec(1, 0, None), rec(1, 2, 5.0)])
    _, s = supplier_shares(df, "2023")
    assert s.world_total is None and s.coverage is None and s.hhi == pytest.approx(10000)


def test_ties_are_ordered_deterministically():
    df = normalize_records([rec(1, 9, 5.0), rec(1, 3, 5.0), rec(1, 7, 5.0)])
    t1, _ = supplier_shares(df, "2023")
    t2, _ = supplier_shares(df.iloc[::-1], "2023")
    assert t1["partner_code"].tolist() == [3, 7, 9] == t2["partner_code"].tolist()


def test_duplicates_rejected():
    df = normalize_records([rec(1, 2, 5.0), rec(1, 2, 6.0)])
    with pytest.raises(ValueError):
        supplier_shares(df, "2023")


def test_mixed_cmd_rejected():
    df = normalize_records([rec(1, 2, 5.0, cmd="01"), rec(1, 3, 6.0, cmd="02")])
    with pytest.raises(ValueError):
        supplier_shares(df, "2023")


def test_hhi_from_values():
    assert hhi_from_values([1, 1, 1, 1]) == pytest.approx(2500)
    assert hhi_from_values([None, 5]) == pytest.approx(10000)
    assert hhi_from_values([None]) is None
    with pytest.raises(ValueError):
        hhi_from_values([-1, 2])


def test_classify_boundaries():
    assert classify_hhi(999.9) == "低集中"
    assert classify_hhi(1000) == "中程度"
    assert classify_hhi(1800) == "中程度"
    assert classify_hhi(1800.1) == "高集中"
    assert classify_hhi(None) is None


def test_net_import_ratio():
    assert net_import_ratio(300, 100) == pytest.approx(0.5)
    assert net_import_ratio(None, 100) is None
    assert net_import_ratio(0, 0) is None
    assert net_import_ratio(0, 10) == -1


def test_time_series_and_partner_dependence():
    df = normalize_records([rec(1, 2, 8.0, period="2021"), rec(1, 3, 2.0, period="2021"),
                            rec(1, 3, 10.0, period="2022")])
    ts = concentration_over_time(df)
    assert ts["period"].tolist() == ["2021", "2022"]
    assert ts["hhi"].tolist() == pytest.approx([6800, 10000])
    dep = partner_dependence(df, 2)
    assert dep["share"].iloc[0] == pytest.approx(0.8)
    assert dep["status"].iloc[1] == "報告なし" and pd.isna(dep["share"].iloc[1])
