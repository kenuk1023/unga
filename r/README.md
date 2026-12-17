# Geopolitical Analysis Workbench（R / Shiny 版）

Python（Streamlit）版と同じ機能を、**R と RStudio だけ**で使えるようにしたものです。保存形式（`data/gaw.duckdb`）も同じなので、どちらの版で取得したデータも共通で使えます（ただし両方を同時に起動しないでください）。

## 1. 準備（最初の1回だけ）

1. **R をインストール**: https://cran.r-project.org/bin/windows/base/ から**最新版**をダウンロードしてインストールします。古い版（例: 4.2）では必要な部品の完成品が配布されておらず、インストールに1時間以上かかったり失敗したりします。
2. **RStudio をインストール**: https://posit.co/download/rstudio-desktop/ から無料版をインストールします。
3. **ツール一式をダウンロード**して展開します（GitHub の「Code」→「Download ZIP」）。
4. 展開したフォルダの中の **`r` フォルダにある `gaw.Rproj` をダブルクリック**します。RStudio が開きます。
5. RStudio 右下の「Files」で **`setup.R` をクリックして開き、エディタ右上の「Source」** を押します。必要なパッケージが自動でインストールされます（数分）。「セットアップが完了しました」と出たら完了です。
6. （任意・推奨）無料APIキー: https://comtradedeveloper.un.org で登録し、フォルダ直下（`r` の1つ上）の `.env` をメモ帳で開いて `COMTRADE_API_KEY=` の後ろに貼り付けます。

## 2. 起動

RStudio で **`app.R` を開き、エディタ右上の「▶ Run App」** を押します。画面が開きます（「Open in Browser」でブラウザ表示も可）。終了は RStudio のコンソール上部の赤い「Stop」ボタンです。

2回目以降は、`gaw.Rproj` をダブルクリック → `app.R` → 「Run App」だけです。

## 3. 使い方

画面の構成と操作は Python 版と同じです（詳しくはフォルダ直下の `README.md` の「3. 使い方」）。

1. **① データ取得**: 報告国 `392`（日本）、HS `2846`（希土類化合物）のまま「取得する」。
2. **② 依存度分析**: HHI（偏りの度合い、1,800超＝高集中）と供給国別シェア。表の「状態」で「欠損」と「ゼロ」を区別。
3. **③ 貿易ネットワーク**: 複数国（例 `392,410,842,276`）の輸入を取得すると、供給国→輸入国の流れを図示。
4. **④ 供給途絶シミュレーション**: 途絶する国・途絶率・代替の仮定を設定。結果は予測ではなく仮定に基づく試算です。
5. 各表の **「CSVで保存」**: 先頭の `#` 行に出典・取得日時・条件を記録。`NA` は「データなし」。

## 4. R から直接使う（コードを書く方向け）

```r
for (f in list.files("R", full.names = TRUE)) source(f, encoding = "UTF-8")
con <- gaw_store_open("../data/gaw.duckdb")
gaw_fetch_and_store(gaw_spec(392, as.character(2019:2023), "2846"), con, "../data/raw")
df <- gaw_query(con, reporter_code = 392, cmd_code = "2846", flow_code = "M")
gaw_supplier_shares(df, "2023")$summary   # HHI など
gaw_store_close(con)
```

## 5. テスト

`run_tests.R` を開いて「Source」。全テストに合格すると `DONE` と表示されます。

## 6. 困ったとき

| 症状 | 対処 |
|---|---|
| 「Run App」や `setup.R` の後、`g++ ... duckdb ...` という文字が延々と流れる | 古い R で DuckDB をコンパイルしています。コンソールの赤い「Stop」で止め、R を最新版に更新し、RStudio を再起動して `setup.R` を再度 Source |
| `setup.R` で duckdb のインストールに失敗 | RStudio を再起動して再度「Source」。会社のネットワークではプロキシ設定が必要な場合があります |
| 「Run App」が表示されない | `app.R` を開いているか確認。または コンソールで `shiny::runApp()` |
| 「database is locked」等のエラー | Python 版の画面が開いていれば閉じる（同じデータファイルは同時に1つの版しか使えません） |
| 取得時に「HTTP 401 / 403 / 429」 | フォルダ直下の `README.md` の「5. 困ったとき」を参照 |
