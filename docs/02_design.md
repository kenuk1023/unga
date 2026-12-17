# 設計書 — Geopolitical Analysis Workbench v0.1

## 1. 目的と範囲

公開情報（UN Comtrade）のみを用いて、特定国の特定品目における**供給国への依存と集中度**を可視化し、**特定の供給国からの輸入が途絶した場合の影響**を試算する。Windows PC 上でローカルに動作し、外部へ送信するのは Comtrade API への問い合わせのみである。

## 2. 構成

```
Streamlit 画面 (app/streamlit_app.py)
   │
   ├─ gaw/comtrade.py   … API取得（キー管理・切り捨て検知・生応答の保存）
   ├─ gaw/normalize.py  … 列名の統一、欠損(NULL)とゼロの区別、重複内訳の除外
   ├─ gaw/storage.py    … DuckDB（取得履歴・貿易データ・最新版ビュー）
   ├─ gaw/metrics.py    … シェア、HHI、CR3、純輸入比率
   ├─ gaw/network.py    … 貿易ネットワーク（決定的な円形レイアウト）
   ├─ gaw/simulation.py … 供給途絶シミュレーション
   ├─ gaw/export.py     … CSV出力（出典・取得日・計算条件を併記）
   └─ gaw/reference.py  … 公式の国コード一覧（Reporters.json 等）の取得とキャッシュ
```

## 3. データモデル（DuckDB: `data/gaw.duckdb`）

**fetch_log**（取得1回 = 1行）: `fetch_id, source, endpoint, request_url（キーなし）, params_json, retrieved_at（UTC）, http_status, record_count, max_records, truncated_suspected, response_sha256, raw_path, app_version`

**trade_flows**（明細）: `fetch_id, source, retrieved_at, freq_code, classification, period, reporter_code/iso/desc, partner_code/iso/desc, flow_code, cmd_code/desc, primary_value, cif_value, fob_value, net_wgt, qty, qty_unit_code, is_reported, is_aggregate`

**v_trade_latest**（ビュー）: 同じキー（報告国・相手国・品目・期間・流れ・頻度・分類）について最新の取得のみを返す。過去の取得は削除せず保持するため、後から同じ結果を再現できる。

## 4. 開発原則の実現方法

| 原則 | 実装 |
|---|---|
| 架空データを使わない | アプリはComtradeまたは利用者が指定したComtrade公式CSVのみを取り込む。テストデータは `tests/` 内に限定し合成である旨を明記 |
| 出典と取得日 | 全行に `source, fetch_id, retrieved_at` を付与。画面とCSVに必ず表示 |
| 欠損とゼロの区別 | 値が無い場合は NULL。集計時は「欠損件数」を別に数え、欠損を0として計算しない。報告の無い相手国は「データなし」と表示 |
| 再現性 | 生応答JSONを `data/raw/` に保存し SHA-256 を記録。計算は純粋関数で並び順を固定。出力CSVに使用した fetch_id と計算条件、計算結果のハッシュを記載 |
| 自動テスト | pytest（単体・結合・画面の起動試験） |

## 5. 指標の定義

- **供給国シェア** s_j = 相手国 j からの輸入額 ÷ 相手国別輸入額の合計（World行・欠損は除外）
- **HHI** = Σ (100·s_j)²（0〜10,000）。1,000未満=低集中、1,000〜1,800=中程度、1,800超=高集中（米司法省・FTC 2023年合併ガイドラインの区分を参考値として使用）
- **CR1 / CR3** = 上位1か国 / 上位3か国のシェア合計
- **カバー率** = 相手国別合計 ÷ World計（Comtradeの報告値）。100%から大きく外れる場合は注意表示
- **純輸入比率** = (輸入 − 輸出) ÷ (輸入 + 輸出)（−1〜+1）。国内生産を含まないため「消費に占める輸入割合」ではない

## 6. 供給途絶シミュレーション

入力: 対象国 i、品目、期間、途絶する供給国の集合 D と途絶率 r（0〜100%）、代替供給国が振り向けられる輸出の割合 α（利用者が設定する仮定）。

1. 不足額 = Σ_{j∈D} M_ij × r
2. 代替可能額 = Σ_{k∉D} α × (k の世界向け輸出 − k から i への既存輸入)（データがある国のみ。無い国は「不明」として0扱いせず件数を表示）
3. 充足額 = min(不足額, 代替可能額)、残る不足 = 不足額 − 充足額
4. 途絶後のHHIを再計算

結果は「予測」ではなく、入力した仮定に基づく**機械的な試算**である旨を画面に表示する。

## 7. 画面構成

1. **データ取得**（API取得・CSV取り込み・取得履歴）
2. **依存度分析**（国・品目・期間を選択 → シェア表、HHI、推移グラフ）
3. **貿易ネットワーク**
4. **供給途絶シミュレーション**
5. **エクスポート**（各画面の結果をCSVで保存）

## 8. セキュリティ

APIキーは `.env` または画面入力（セッション内のみ）で扱い、リポジトリ・DB・ログ・CSVには保存しない。

## 9. R / Shiny 版（`r/`）

Python 版と同じ機能を R だけで提供する。`r/R/` に Python の各モジュールと1対1で対応する関数群（`normalize.R`, `storage.R`, `comtrade.R`, `metrics.R`, `simulation.R`, `network.R`, `export.R`, `reference.R`）を置き、`app.R` が Shiny 画面を構成する。

- DB スキーマ・ビュー・出典の付け方・欠損の扱い・指標の式は Python 版と同一。同じ `data/gaw.duckdb` を読み書きできる（DuckDB の仕様上、同時に開けるのは一方のみ）。
- 両版のテストは同じ合成フィクスチャ（`tests/fixtures/`）と同じ手計算値（HHI 4,600、途絶試算の不足600・充足500 など）を検証し、計算の一致を保証する。
- CSV の `result_sha256` は数値の書式が言語ごとに異なるため、版をまたいでは一致しない（同じ版の中では再現する）。
