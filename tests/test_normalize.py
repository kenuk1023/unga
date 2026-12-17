import pandas as pd
import pytest

from gaw.normalize import normalize_records
from tests.conftest import rec


def test_missing_stays_missing_and_zero_stays_zero():
    df = normalize_records([rec(392, 1, None), rec(392, 2, 0.0), rec(392, 3, "")])
    v = df.set_index("partner_code")["primary_value"]
    assert pd.isna(v[1]) and pd.isna(v[3])
    assert v[2] == 0.0


def test_breakdown_rows_are_excluded():
    df = normalize_records([rec(392, 1, 10.0), rec(392, 1, 5.0, motCode=1000),
                            rec(392, 1, 5.0, customsCode="C01"), rec(392, 1, 5.0, partner2Code=4)])
    assert len(df) == 1 and df["primary_value"].iloc[0] == 10.0


def test_csv_style_headers_case_insensitive_and_strings():
    df = normalize_records([{"PeriodX": 1, "Period": "2023", "ReporterCode": "392", "PartnerCode": "0",
                             "FlowCode": "m", "CmdCode": "2846", "PrimaryValue": "1,234.5", "FreqCode": "A"}])
    assert df["primary_value"].iloc[0] == 1234.5
    assert df["flow_code"].iloc[0] == "M"
    assert df["reporter_code"].iloc[0] == 392


def test_required_fields():
    with pytest.raises(ValueError):
        normalize_records([{"period": "2023", "reporterCode": 392}])


def test_cmd_code_keeps_leading_zero():
    df = normalize_records([rec(392, 1, 1.0, cmd="0101")])
    assert df["cmd_code"].iloc[0] == "0101"
