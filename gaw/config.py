"""設定の読み込み。APIキーは環境変数または画面入力からのみ受け取り、保存しない。"""
from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

try:
    from dotenv import load_dotenv
except ImportError:  # python-dotenv は任意
    load_dotenv = None

PROJECT_ROOT = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Settings:
    data_dir: Path
    api_key: str | None

    @property
    def db_path(self) -> Path:
        return self.data_dir / "gaw.duckdb"

    @property
    def raw_dir(self) -> Path:
        return self.data_dir / "raw"


def load_settings(env_file: Path | None = None) -> Settings:
    if load_dotenv is not None:
        load_dotenv(env_file or PROJECT_ROOT / ".env", override=False)
    data_dir = (os.getenv("GAW_DATA_DIR") or "").strip()
    key = (os.getenv("COMTRADE_API_KEY") or "").strip() or None
    path = Path(data_dir).expanduser() if data_dir else PROJECT_ROOT / "data"
    return Settings(data_dir=path, api_key=key)
