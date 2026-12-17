import json
from datetime import datetime, timezone

import pandas as pd
import pytest

from gaw.comtrade import ComtradeError, Query, fetch_and_store, import_csv, SOURCE_API, SOURCE_PREVIEW
from tests.conftest import FIXED_NOW, FakeResponse, FakeSession, fixture_bytes, make_payload, rec


def q(**kw):
    base = dict(reporter_codes=(392,), periods=("2023",), cmd_codes=("2846",))
    base.update(kw)
    return Query(**base)


def test_preview_fetch_saves_provenance_and_raw(store, tmp_path):
    s = FakeSession([FakeResponse(200, fixture_bytes())])
    r = fetch_and_store(q(), store, tmp_path, session=s, clock=lambda: FIXED_NOW)
    assert r.source == SOURCE_PREVIEW
    assert "public/v1/preview/C/A/HS" in s.calls[0]["url"]
    assert (tmp_path / f"{r.fetch_id}.json").read_bytes() == fixture_bytes()
    assert r.truncated_suspected is False
    flows = store.query(reporter_code=392)
    assert len(flows) == 6  # motCode=1000 の内訳行は除外
    assert flows["source"].eq(SOURCE_PREVIEW).all()
    assert flows["fetch_id"].eq(r.fetch_id).all()
    assert pd.to_datetime(flows["retrieved_at"], utc=True).eq(pd.Timestamp(FIXED_NOW)).all()
    log = store.fetch_log()
    assert log["response_sha256"].iloc[0] == r.response_sha256


def test_api_key_never_stored(store, tmp_path):
    s = FakeSession([FakeResponse(200, fixture_bytes())])
    r = fetch_and_store(q(), store, tmp_path, api_key="SECRET-KEY-123", session=s, clock=lambda: FIXED_NOW)
    assert r.source == SOURCE_API
    assert s.calls[0]["headers"]["Ocp-Apim-Subscription-Key"] == "SECRET-KEY-123"
    assert "SECRET" not in json.dumps(s.calls[0]["params"])
    dump = store.con.execute("SELECT * FROM fetch_log").df().to_csv()
    assert "SECRET" not in dump


def test_truncation_flag(store, tmp_path):
    records = [rec(392, i, 1.0) for i in range(1, 501)]
    s = FakeSession([FakeResponse(200, make_payload(records))])
    r = fetch_and_store(q(), store, tmp_path, session=s, clock=lambda: FIXED_NOW)
    assert r.truncated_suspected is True


def test_http_error_saves_nothing(store, tmp_path):
    s = FakeSession([FakeResponse(401, b"unauthorized")])
    with pytest.raises(ComtradeError, match="401"):
        fetch_and_store(q(), store, tmp_path, session=s, retries=0)
    assert store.fetch_log().empty


def test_api_error_field(store, tmp_path):
    body = json.dumps({"data": [], "error": "bad request"}).encode()
    with pytest.raises(ComtradeError):
        fetch_and_store(q(), store, tmp_path, session=FakeSession([FakeResponse(200, body)]))


@pytest.mark.parametrize("kw", [dict(periods=("23",)), dict(freq_code="Q"), dict(flow_codes=("Z",)),
                                dict(reporter_codes=())])
def test_query_validation(kw):
    with pytest.raises(ValueError):
        q(**kw).validate()


def test_latest_view_prefers_newest_fetch_but_keeps_history(store, tmp_path):
    t1 = datetime(2026, 1, 1, tzinfo=timezone.utc)
    t2 = datetime(2026, 2, 1, tzinfo=timezone.utc)
    s = FakeSession([FakeResponse(200, make_payload([rec(392, 156, 100.0)])),
                     FakeResponse(200, make_payload([rec(392, 156, 120.0)]))])
    r1 = fetch_and_store(q(), store, tmp_path, session=s, clock=lambda: t1)
    fetch_and_store(q(), store, tmp_path, session=s, clock=lambda: t2)
    assert store.query(reporter_code=392)["primary_value"].tolist() == [120.0]
    assert store.query(fetch_ids=[r1.fetch_id])["primary_value"].tolist() == [100.0]


def test_import_csv(store, tmp_path):
    p = tmp_path / "download.csv"
    pd.DataFrame([{"Period": "2022", "ReporterCode": 392, "PartnerCode": 156, "FlowCode": "M",
                   "CmdCode": "2846", "PrimaryValue": "", "FreqCode": "A"}]).to_csv(p, index=False)
    r = import_csv(p, store, tmp_path / "raw", retrieved_at=FIXED_NOW)
    df = store.query(reporter_code=392)
    assert pd.isna(df["primary_value"].iloc[0])
    assert df["source"].iloc[0] == r.source


def test_naive_timestamp_rejected(store, tmp_path):
    with pytest.raises(ValueError):
        import_csv(tmp_path / "x.csv", store, tmp_path, retrieved_at=datetime(2026, 1, 1))
