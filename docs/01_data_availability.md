# データ入手可能性調査（UN Comtrade）

調査日: 2026-12-17 ／ 対象: Geopolitical Analysis Workbench v0.1（経済安全保障分析）

## 1. 結論

UN Comtrade は **無料で、キーなしでも少量のデータを取得可能** であり、初期バージョンの全機能（輸入依存度・HHI・貿易ネットワーク・供給途絶シミュレーション）に必要な「国×相手国×品目×期間」の貿易額を提供している。ただし無料枠には **1回あたりの取得件数上限** があり、上限到達時には結果が途中で切れている可能性があるため、アプリ側で「切り捨ての疑い」を必ず表示する設計とする。国内生産量は Comtrade に含まれないため、「消費に占める輸入の割合」という厳密な輸入依存度は算出できず、本ツールでは貿易データのみで定義できる指標に限定する。

## 2. 出典（一次情報を優先）

| 情報 | 出典 | 信頼度 |
|---|---|---|
| 無料個人アカウント: 1回10万件、API 500回/日 | UN Comtrade 公式Wiki「Which subscriptions can I choose from?」 https://comtradewiki.azurewebsites.net/?p=78 | 公式 |
| APIエンドポイント・パラメータ名 | UN Comtrade 公式Pythonパッケージ `comtradeapicall`（GitHub: uncomtrade/comtradeapicall, v1.3.1） | 公式 |
| API仕様全体 | UN Comtrade Developer Portal https://comtradedeveloper.un.org | 公式（本環境から未到達・要確認） |
| HHIの集中度区分（1,000／1,800） | 米司法省・FTC「2023 Merger Guidelines」 | 公式 |

## 3. エンドポイント

| 用途 | URL | キー |
|---|---|---|
| プレビュー（無料・キー不要） | `https://comtradeapi.un.org/public/v1/preview/{typeCode}/{freqCode}/{clCode}` | 不要 |
| 本取得 | `https://comtradeapi.un.org/data/v1/get/{typeCode}/{freqCode}/{clCode}` | 必要（無料登録で発行） |
| 参照リスト（国コード・HS） | `.../files/v1/app/reference/Reporters.json` 等（応答形式 `results[{id,text}]`、2026-12-17 実取得で確認、256件） | 不要 |
| 公開日などのメタデータ | `.../public/v1/getMetadata/...` | 不要 |

- `typeCode`: C（財）、`freqCode`: A（年次）/ M（月次）、`clCode`: HS
- 主なクエリ: `reporterCode`, `partnerCode`（0=World）, `period`, `cmdCode`（TOTAL, 2桁/4桁/6桁HS）, `flowCode`（M=輸入, X=輸出）, `partner2Code`, `customsCode`, `motCode`, `maxRecords`, `breakdownMode`, `includeDesc`
- キーは `Ocp-Apim-Subscription-Key` ヘッダ（または `subscription-key` パラメータ）で渡す。本ツールはURLやログにキーが残らないようヘッダ方式を採用する。

## 4. 主な取得項目

`period, refYear, refMonth, reporterCode/ISO/Desc, partnerCode/ISO/Desc, flowCode, cmdCode/Desc, primaryValue（米ドル）, cifvalue, fobvalue, netWgt, qty, qtyUnitCode, partner2Code, customsCode, motCode, isReported, isAggregate` など。

## 5. 制約と対応

| 制約 | 影響 | 本ツールの対応 |
|---|---|---|
| プレビューは件数上限あり（第三者情報では500件。公式値は要確認） | 結果が途中で切れる | 取得件数が上限に達したら「切り捨ての疑い」フラグを保存・表示 |
| 国内生産データなし | 消費ベースの依存度は算出不可 | 「供給国シェア」「純輸入比率」など貿易のみの指標に限定し明記 |
| 統計の欠損・未報告 | ゼロと混同する危険 | 値が無い場合は NULL のまま保持し、0 とは別に表示 |
| 重量・数量が未提供でも 0.0 と返る例がある（公式パッケージの出力例で確認） | 重量ゼロを誤解 | 分析は金額（primaryValue）のみを使用し、重量は参考値扱い |
| 報告国と相手国で値が一致しない（ミラー統計の不一致、CIF/FOBの差） | 比較時の誤差 | 原則「輸入国側の報告値」を使用し、画面に明記 |
| 最新年はデータ公表が遅れる | 直近年が空 | 「データなし」と「ゼロ」を区別して表示 |
| 自動テストでは外部APIを呼ばない | — | 自動テストは模擬応答（テスト専用であることを明記）で実施。実データは手動の結合試験で確認（§7） |

## 6. 架空データの扱い

テスト用の応答データは `tests/fixtures/` のみに置き、`"_fixture_note"` で「合成テストデータ」であることを明記する。アプリ本体はテストデータを読み込む経路を持たない。

## 7. 実データ結合試験の記録（手動）

実施日: 2026-12-17（UTC）／ 環境: 開発用クラウド環境（Linux, Python 3.13）／ キーなし（プレビューAPI）

| 試験 | 結果 |
|---|---|
| 日本(392)・HS2846・2023年・輸入・全相手国 | 17件取得、切り捨てなし、World計とカバー率100%、HHI・シェアを計算できた |
| 中国(156)・フランス(251)・エストニア(233)の HS2846 世界向け輸出（2023） | 3件取得、供給途絶シミュレーションの代替能力として利用可能 |
| 国コード一覧 Reporters.json | 256件取得、`results[{id,text}]` 形式を確認 |

数値は UN Comtrade の実データであり、取得IDと生応答は試験環境の `data/` に保存（リポジトリには含めない）。

### R 版の結合試験（2026-12-17 UTC）

| 試験 | 結果 |
|---|---|
| R 版で韓国(410)・HS2846・2023年・輸入を実取得 | 28件取得、HHI 3,218 |
| Python 版が保存した DB を R 版で読む（日本 HS2846 2023） | HHI 5,424（Python 版と一致） |
| R 版が保存した行を Python 版で読む（韓国） | 28件、出典・取得日時・HHI が一致 |
| Shiny 画面で依存度分析・供給途絶シミュレーションを表示 | 実データで表示を確認 |
