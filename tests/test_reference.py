import json

import pytest

from gaw.reference import fetch_reference, load_cached, parse_reference
from tests.conftest import FakeResponse, FakeSession


def test_parse_and_cache(tmp_path):
    body = json.dumps({"results": [{"id": 392, "text": "Japan"}, {"id": None, "text": "x"}]}).encode()
    df = fetch_reference("reporters", tmp_path, session=FakeSession([FakeResponse(200, body)]))
    assert df.to_dict("records") == [{"code": "392", "label": "Japan"}]
    cached, meta = load_cached("reporters", tmp_path)
    assert cached.equals(df) and meta["source"].endswith("Reporters.json")


def test_bad_format():
    with pytest.raises(ValueError):
        parse_reference({"data": []})
