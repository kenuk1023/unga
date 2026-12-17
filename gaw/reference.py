"""Comtrade 公式の参照リスト（国・地域コード、HS品目）の取得とキャッシュ。"""
from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import pandas as pd
import requests

REF_BASE = "https://comtradeapi.un.org/files/v1/app/reference/"
REFERENCES = {"reporters": "Reporters.json", "partners": "partnerAreas.json", "hs": "HS.json"}


def parse_reference(payload: dict[str, Any]) -> pd.DataFrame:
    """{"results": [{"id": ..., "text": ...}, ...]} 形式を (code, label) 表にする。"""
    items = payload.get("results")
    if not isinstance(items, list):
        raise ValueError("参照リストの形式が想定と異なります（results がありません）")
    rows = [{"code": str(i.get("id")).strip(), "label": str(i.get("text")).strip()}
            for i in items if i.get("id") is not None and i.get("text") is not None]
    return pd.DataFrame(rows, columns=["code", "label"])


def fetch_reference(kind: str, cache_dir: Path, session: Any | None = None) -> pd.DataFrame:
    name = REFERENCES[kind]
    session = session or requests.Session()
    resp = session.get(REF_BASE + name, timeout=120)
    if resp.status_code != 200:
        raise RuntimeError(f"参照リストを取得できませんでした（HTTP {resp.status_code}）")
    payload = json.loads(resp.content.decode("utf-8-sig"))
    df = parse_reference(payload)
    cache_dir.mkdir(parents=True, exist_ok=True)
    (cache_dir / name).write_bytes(resp.content)
    meta = {"source": REF_BASE + name, "retrieved_at": datetime.now(timezone.utc).isoformat()}
    (cache_dir / (name + ".meta.json")).write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
    return df


def load_cached(kind: str, cache_dir: Path) -> tuple[pd.DataFrame | None, dict | None]:
    name = REFERENCES[kind]
    p, m = cache_dir / name, cache_dir / (name + ".meta.json")
    if not p.exists():
        return None, None
    df = parse_reference(json.loads(p.read_bytes().decode("utf-8-sig")))
    meta = json.loads(m.read_text(encoding="utf-8")) if m.exists() else None
    return df, meta
