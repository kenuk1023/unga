"""テスト共通部品。ここで扱う数値はすべて合成テストデータであり、実在の統計ではない。"""
import json
from datetime import datetime, timezone
from pathlib import Path

import pytest

from gaw.comtrade import Query, fetch_and_store
from gaw.storage import Store

FIXTURES = Path(__file__).parent / "fixtures"
FIXED_NOW = datetime(2026, 1, 2, 3, 4, 5, tzinfo=timezone.utc)


class FakeResponse:
    def __init__(self, status_code: int, content: bytes):
        self.status_code = status_code
        self.content = content
        self.text = content.decode("utf-8", errors="replace")


class FakeSession:
    """requests.Session の代わり。呼び出し内容を記録し、決められた応答を返す。"""

    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []

    def get(self, url, params=None, headers=None, timeout=None):
        self.calls.append({"url": url, "params": params, "headers": headers})
        return self.responses.pop(0)


def fixture_bytes(name: str = "comtrade_preview_sample.json") -> bytes:
    return (FIXTURES / name).read_bytes()


def make_payload(records) -> bytes:
    return json.dumps({"_fixture_note": "合成テストデータ", "count": len(records),
                       "data": records, "error": ""}).encode()


def rec(reporter, partner, value, period="2023", flow="M", cmd="2846", **kw):
    r = {"freqCode": "A", "period": period, "reporterCode": reporter, "reporterISO": f"R{reporter}",
         "partnerCode": partner, "partnerISO": f"P{partner}", "partnerDesc": f"Partner {partner}",
         "flowCode": flow, "cmdCode": cmd, "classificationCode": "H6", "primaryValue": value,
         "partner2Code": 0, "customsCode": "C00", "motCode": 0}
    r.update(kw)
    return r


@pytest.fixture
def store():
    s = Store(":memory:")
    yield s
    s.close()


@pytest.fixture
def loaded_store(store, tmp_path):
    session = FakeSession([FakeResponse(200, fixture_bytes())])
    q = Query(reporter_codes=(392,), periods=("2023",), cmd_codes=("2846",))
    fetch_and_store(q, store, tmp_path / "raw", session=session, clock=lambda: FIXED_NOW)
    return store
