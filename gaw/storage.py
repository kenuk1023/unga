"""DuckDB による保存。取得履歴を消さずに保持し、最新版はビューで参照する。"""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any

import duckdb
import pandas as pd

from .normalize import TRADE_COLUMNS

SCHEMA = """
CREATE TABLE IF NOT EXISTS fetch_log (
    fetch_id VARCHAR PRIMARY KEY,
    source VARCHAR NOT NULL,
    endpoint VARCHAR,
    request_url VARCHAR,
    params_json VARCHAR,
    retrieved_at TIMESTAMPTZ NOT NULL,
    http_status INTEGER,
    record_count INTEGER,
    max_records INTEGER,
    truncated_suspected BOOLEAN,
    response_sha256 VARCHAR,
    raw_path VARCHAR,
    app_version VARCHAR,
    note VARCHAR
);
CREATE TABLE IF NOT EXISTS trade_flows (
    fetch_id VARCHAR NOT NULL,
    source VARCHAR NOT NULL,
    retrieved_at TIMESTAMPTZ NOT NULL,
    freq_code VARCHAR,
    classification VARCHAR,
    period VARCHAR NOT NULL,
    ref_year INTEGER,
    ref_month INTEGER,
    reporter_code INTEGER NOT NULL,
    reporter_iso VARCHAR,
    reporter_desc VARCHAR,
    partner_code INTEGER NOT NULL,
    partner_iso VARCHAR,
    partner_desc VARCHAR,
    flow_code VARCHAR NOT NULL,
    cmd_code VARCHAR NOT NULL,
    cmd_desc VARCHAR,
    primary_value DOUBLE,
    cif_value DOUBLE,
    fob_value DOUBLE,
    net_wgt DOUBLE,
    qty DOUBLE,
    qty_unit_code INTEGER,
    is_reported BOOLEAN,
    is_aggregate BOOLEAN
);
CREATE OR REPLACE VIEW v_trade_latest AS
SELECT * EXCLUDE (rn) FROM (
    SELECT t.*, ROW_NUMBER() OVER (
        PARTITION BY freq_code, classification, period, reporter_code, partner_code, flow_code, cmd_code
        ORDER BY retrieved_at DESC, fetch_id DESC) AS rn
    FROM trade_flows t
) WHERE rn = 1;
"""

PROVENANCE_COLUMNS = ["fetch_id", "source", "retrieved_at"]


@dataclass
class FetchRecord:
    fetch_id: str
    source: str
    retrieved_at: datetime
    endpoint: str | None = None
    request_url: str | None = None
    params: dict[str, Any] = field(default_factory=dict)
    http_status: int | None = None
    record_count: int | None = None
    max_records: int | None = None
    truncated_suspected: bool | None = None
    response_sha256: str | None = None
    raw_path: str | None = None
    app_version: str | None = None
    note: str | None = None


class Store:
    def __init__(self, db_path: str | Path = ":memory:"):
        if db_path != ":memory:":
            Path(db_path).parent.mkdir(parents=True, exist_ok=True)
        self.con = duckdb.connect(str(db_path))
        self.con.execute("SET TimeZone='UTC'")
        self.con.execute(SCHEMA)

    def close(self) -> None:
        self.con.close()

    def save(self, rec: FetchRecord, flows: pd.DataFrame) -> int:
        """取得履歴と明細を1トランザクションで保存する。"""
        if rec.retrieved_at.tzinfo is None:
            raise ValueError("retrieved_at はタイムゾーン付き（UTC）で指定してください")
        if not rec.source:
            raise ValueError("source（出典）は必須です")
        df = flows.copy()
        for c in TRADE_COLUMNS:
            if c not in df.columns:
                df[c] = None
        df = df[TRADE_COLUMNS]
        df.insert(0, "retrieved_at", rec.retrieved_at)
        df.insert(0, "source", rec.source)
        df.insert(0, "fetch_id", rec.fetch_id)
        self.con.execute("BEGIN")
        try:
            self.con.execute(
                "INSERT INTO fetch_log VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                [rec.fetch_id, rec.source, rec.endpoint, rec.request_url,
                 json.dumps(rec.params, sort_keys=True, ensure_ascii=False),
                 rec.retrieved_at, rec.http_status, rec.record_count, rec.max_records,
                 rec.truncated_suspected, rec.response_sha256, rec.raw_path, rec.app_version, rec.note],
            )
            if len(df):
                self.con.register("_incoming", df)
                cols = ", ".join(df.columns)
                self.con.execute(f"INSERT INTO trade_flows ({cols}) SELECT {cols} FROM _incoming")
                self.con.unregister("_incoming")
            self.con.execute("COMMIT")
        except Exception:
            self.con.execute("ROLLBACK")
            raise
        return len(df)

    def fetch_log(self) -> pd.DataFrame:
        return self.con.execute("SELECT * FROM fetch_log ORDER BY retrieved_at DESC, fetch_id").df()

    def query(
        self,
        reporter_code: int | None = None,
        cmd_code: str | None = None,
        flow_code: str | None = None,
        periods: list[str] | None = None,
        freq_code: str | None = None,
        partner_code: int | None = None,
        fetch_ids: list[str] | None = None,
    ) -> pd.DataFrame:
        """条件に合う明細を返す。fetch_ids を指定すると、その取得分だけで再計算できる（再現用）。"""
        if fetch_ids:
            base = "(SELECT * FROM trade_flows WHERE fetch_id IN (SELECT UNNEST(?)))"
            params: list[Any] = [list(fetch_ids)]
        else:
            base, params = "v_trade_latest", []
        where = []
        for col, val in [("reporter_code", reporter_code), ("cmd_code", cmd_code),
                         ("flow_code", flow_code), ("freq_code", freq_code), ("partner_code", partner_code)]:
            if val is not None:
                where.append(f"{col} = ?")
                params.append(val)
        if periods:
            where.append("period IN (SELECT UNNEST(?))")
            params.append(list(periods))
        sql = f"SELECT * FROM {base}"
        if where:
            sql += " WHERE " + " AND ".join(where)
        sql += " ORDER BY period, reporter_code, flow_code, cmd_code, partner_code, fetch_id"
        return self.con.execute(sql, params).df()

    def options(self) -> pd.DataFrame:
        """画面の選択肢用: 保存済みの報告国・品目・期間・流れの組み合わせ。"""
        return self.con.execute(
            """SELECT reporter_code, MIN(reporter_desc) AS reporter_desc,
                      cmd_code, MIN(cmd_desc) AS cmd_desc, flow_code, freq_code, period,
                      COUNT(*) AS n_rows
               FROM v_trade_latest GROUP BY ALL
               ORDER BY reporter_code, cmd_code, flow_code, period"""
        ).df()
