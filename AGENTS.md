# AGENTS.md — 開発エージェント／開発者向け規約

## プロジェクト
Geopolitical Analysis Workbench（GAW）: 公開情報のみを用いる地政学分析ツール。v0.1 は経済安全保障（貿易依存）分析に特化。
技術: Python 3.11+、Streamlit、DuckDB、Plotly。Windows でローカル動作。
R 版（`r/`）: R 4.3+、Shiny、duckdb、httr2、plotly、DT。RStudio で動作。Python 版と同じ DB スキーマ・同じ計算定義。

## 絶対に守ること
1. **架空データを実データとして扱わない。** アプリのコードにサンプル値・デモ値を埋め込まない。テスト用データは `tests/fixtures/` のみに置き、`"_fixture_note"` に合成である旨を書く。
2. **全データに出典と取得日を付ける。** `trade_flows` の全行に `source`, `fetch_id`, `retrieved_at` が必須。CSV出力にも必ず含める。
3. **欠損とゼロを区別する。** 値が無いときは `None`/NULL/NaN のまま。`fillna(0)` を分析値に使わない。欠損件数は別に数えて表示する。
4. **再現性を確保する。** 生応答は `data/raw/` に保存し SHA-256 を記録。計算関数は副作用なし・入力が同じなら出力も同じ。並び替えは同順位の扱いまで固定する。乱数を使う場合はシードを固定。
5. **APIキーを保存・出力しない。** URL・ログ・DB・CSV・コミットに含めない。`.env` はコミット禁止。
6. **主張には一次情報を。** 指標の閾値や仕様は公式文書を `docs/` に出典付きで記載。

## 構成
- `gaw/` 本体（comtrade, normalize, storage, metrics, network, simulation, export, config）
- `app/streamlit_app.py` 画面
- `tests/` pytest。`tests/fixtures/` は合成テストデータ
- `docs/` 調査・設計・計画・利用手順
- `r/` R / Shiny 版（`R/` 関数、`app.R` 画面、`tests/testthat/` テスト。合成フィクスチャは `tests/fixtures/` を共用）

## 開発手順
```
pip install -r requirements-dev.txt
pytest -q
streamlit run app/streamlit_app.py
```
- R 版のテスト: `cd r && Rscript run_tests.R`
- 変更時はテストを追加し、全テスト合格を確認してからコミットする。
- **計算定義を変えるときは Python 版と R 版の両方を変更し、両方のテストで同じ手計算値を確認する。** DB スキーマも両版で一致させる。
- 新しい指標は `docs/02_design.md` に定義（式・出典・限界）を追記する。
- 外部APIを呼ぶテストは書かない（模擬応答を使う）。実データ確認は手動の結合試験として記録する。
- ユーザー向け文言は日本語。非エンジニアに分かる表現にする。
