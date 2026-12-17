"""画面の起動試験（Streamlit AppTest）。外部通信は行わない。"""
from pathlib import Path

import pytest
from streamlit.testing.v1 import AppTest

from gaw.comtrade import Query, fetch_and_store
from gaw.storage import Store
from tests.conftest import FIXED_NOW, FakeResponse, FakeSession, fixture_bytes, make_payload, rec

APP = str(Path(__file__).resolve().parent.parent / "app" / "streamlit_app.py")


def _run(monkeypatch, data_dir):
    monkeypatch.setenv("GAW_DATA_DIR", str(data_dir))
    monkeypatch.setenv("COMTRADE_API_KEY", "")
    at = AppTest.from_file(APP, default_timeout=60)
    at.run()
    return at


def test_app_starts_with_empty_db(monkeypatch, tmp_path):
    at = _run(monkeypatch, tmp_path)
    assert not at.exception
    assert any("まだデータがありません" in i.value for i in at.info)


def test_app_with_data(monkeypatch, tmp_path):
    s = Store(tmp_path / "gaw.duckdb")
    fetch_and_store(Query(reporter_codes=(392,), periods=("2023",), cmd_codes=("2846",)), s, tmp_path / "raw",
                    session=FakeSession([FakeResponse(200, fixture_bytes())]), clock=lambda: FIXED_NOW)
    fetch_and_store(Query(reporter_codes=(704,), periods=("2023",), cmd_codes=("2846",), flow_codes=("X",)),
                    s, tmp_path / "raw",
                    session=FakeSession([FakeResponse(200, make_payload([rec(704, 0, 1300.0, flow="X")]))]),
                    clock=lambda: FIXED_NOW)
    s.close()
    at = _run(monkeypatch, tmp_path)
    assert not at.exception
    labels = [m.label for m in at.metric]
    assert "HHI（0〜10,000）" in labels and any(l.startswith("不足額") for l in labels)
    hhi = next(m for m in at.metric if m.label == "HHI（0〜10,000）")
    assert hhi.value == "4,600"
