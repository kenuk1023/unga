# Shiny 画面（UI）。文言はすべて日本語。

gaw_ui <- function() {
  shiny::fluidPage(
    shiny::tags$head(shiny::tags$style(shiny::HTML(
      ".metric{display:inline-block;margin:0 28px 12px 0}.metric .lab{color:#555;font-size:13px}
       .metric .val{font-size:26px;font-weight:600}.note{color:#666;font-size:12px}"))),
    shiny::titlePanel("Geopolitical Analysis Workbench（R版）"),
    shiny::p(class = "note", paste0("v", GAW_VERSION, " ／ 経済安全保障分析（公開情報: UN Comtrade のみ使用）")),
    shiny::tabsetPanel(
      id = "tabs",
      shiny::tabPanel(
        "① データ取得",
        shiny::h3("UN Comtrade から取得"),
        shiny::p("国コードは国連の数値コード（例: 日本=392, 中国=156, 米国=842, 韓国=410, ドイツ=276）。",
                 "正式な一覧は下の「参照リスト」で取得できます。品目は HS コード（例: 2846=希土類化合物, 8541=半導体デバイス）。"),
        shiny::fluidRow(
          shiny::column(6, shiny::textInput("f_reporters", "報告国コード（複数はカンマ区切り）", "392")),
          shiny::column(6, shiny::textInput("f_cmds", "HSコード（複数はカンマ区切り、TOTAL=全品目）", "2846"))),
        shiny::fluidRow(
          shiny::column(4, shiny::numericInput("f_from", "開始年", 2019, 1990, 2100)),
          shiny::column(4, shiny::numericInput("f_to", "終了年", 2023, 1990, 2100)),
          shiny::column(4, shiny::checkboxGroupInput("f_flows", "貿易の流れ", c("輸入" = "M", "輸出" = "X"),
                                                     selected = "M", inline = TRUE))),
        shiny::textInput("f_partners", "相手国コード（空欄=全ての相手国。0=World 計）", ""),
        shiny::passwordInput("f_key", "APIキー（任意。空欄なら .env の値、それも無ければ無料プレビュー）", ""),
        shiny::actionButton("f_go", "取得する", class = "btn-primary"),
        shiny::uiOutput("f_msg"),
        shiny::hr(),
        shiny::h3("Comtrade 公式サイトの CSV を取り込む"),
        shiny::p(class = "note", "comtradeplus.un.org でダウンロードした CSV を取り込めます。取得日は実際にダウンロードした日を入力してください。"),
        shiny::fileInput("c_file", "CSVファイル", accept = ".csv"),
        shiny::dateInput("c_date", "ダウンロードした日（初期値は今日。実際の日付に直してください）", value = NULL),
        shiny::actionButton("c_go", "CSVを取り込む"),
        shiny::uiOutput("c_msg"),
        shiny::hr(),
        shiny::h3("参照リスト（国・地域コード）"),
        shiny::actionButton("r_go", "Comtrade から国コード一覧を取得"),
        shiny::uiOutput("r_meta"),
        DT::DTOutput("r_table")
      ),
      shiny::tabPanel(
        "② 依存度分析",
        shiny::uiOutput("a_select"),
        shiny::uiOutput("a_metrics"),
        plotly::plotlyOutput("a_bar"),
        DT::DTOutput("a_table"),
        shiny::uiOutput("a_prov"),
        shiny::downloadButton("a_dl", "CSVで保存"),
        shiny::h3("推移"),
        plotly::plotlyOutput("a_ts"),
        shiny::uiOutput("a_partner_select"),
        plotly::plotlyOutput("a_dep"),
        shiny::p(class = "note", "データの無い期間は線が途切れます（ゼロではありません）。"),
        DT::DTOutput("a_ts_table"),
        shiny::downloadButton("a_ts_dl", "CSVで保存")
      ),
      shiny::tabPanel(
        "③ 貿易ネットワーク",
        shiny::uiOutput("n_select"),
        plotly::plotlyOutput("n_fig", height = "650px"),
        shiny::uiOutput("n_prov"),
        DT::DTOutput("n_table"),
        shiny::downloadButton("n_dl", "CSVで保存")
      ),
      shiny::tabPanel(
        "④ 供給途絶シミュレーション",
        shiny::div(class = "alert alert-info", "この試算は、入力した仮定に基づく機械的な計算であり、将来の予測ではありません。"),
        shiny::uiOutput("s_select"),
        shiny::uiOutput("s_controls"),
        shiny::uiOutput("s_alt"),
        shiny::uiOutput("s_metrics"),
        plotly::plotlyOutput("s_bar"),
        DT::DTOutput("s_table"),
        shiny::uiOutput("s_prov"),
        shiny::downloadButton("s_dl", "CSVで保存")
      ),
      shiny::tabPanel(
        "取得履歴",
        DT::DTOutput("h_table"),
        shiny::p(class = "note", "生の応答は data/raw フォルダに保存され、response_sha256 で改変がないか確認できます。")
      )
    )
  )
}
