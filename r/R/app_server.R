# Shiny 画面（サーバー側）。計算は R/ 内の関数を呼ぶだけにし、画面側では値を作らない。

gaw_fmt_usd <- function(v) if (is.null(v) || is.na(v)) "データなし" else paste(format(round(v), big.mark = ",", scientific = FALSE), "USD")
gaw_fmt_pct <- function(v) if (is.null(v) || is.na(v)) "データなし" else sprintf("%.1f%%", v * 100)
gaw_fmt_num <- function(v) if (is.null(v) || is.na(v)) "データなし" else format(round(v), big.mark = ",", scientific = FALSE)

gaw_parse_codes <- function(text, as_int = TRUE) {
  items <- trimws(strsplit(gsub("、", ",", text), ",", fixed = TRUE)[[1]])
  items <- items[nzchar(items)]
  if (!as_int) return(items)
  out <- suppressWarnings(as.integer(items))
  if (anyNA(out)) stop("コードは数字で入力してください", call. = FALSE)
  out
}

gaw_metric <- function(label, value) {
  shiny::div(class = "metric", shiny::div(class = "lab", label), shiny::div(class = "val", value))
}

gaw_prov_text <- function(df) {
  p <- gaw_provenance_of(df)
  if (!length(p)) return(NULL)
  shiny::p(class = "note", sprintf("出典: %s ／ 取得日時(UTC): %s〜%s ／ 取得ID: %s",
                                   paste(p$sources, collapse = ", "), p$retrieved_at_min %||% "",
                                   p$retrieved_at_max %||% "", paste(p$fetch_ids, collapse = ", ")))
}

`%||%` <- function(a, b) if (is.null(a)) b else a

gaw_msg <- function(type, text) shiny::div(class = paste0("alert alert-", type), text)

gaw_dt <- function(df) DT::datatable(df, options = list(pageLength = 15, scrollX = TRUE), rownames = FALSE)

gaw_server_factory <- function(settings, http_get = gaw_http_get) {
  function(input, output, session) {
    con <- gaw_store_open(settings$db_path)
    shiny::onStop(function() try(gaw_store_close(con), silent = TRUE))
    version <- shiny::reactiveVal(0)
    bump <- function() version(version() + 1)
    opts <- shiny::reactive({ version(); gaw_options(con) })

    # ---------- ① 取得 ----------
    shiny::observeEvent(input$f_go, {
      msg <- tryCatch({
        spec <- gaw_spec(
          reporter_codes = gaw_parse_codes(input$f_reporters),
          periods = as.character(seq(as.integer(input$f_from), as.integer(input$f_to))),
          cmd_codes = gaw_parse_codes(input$f_cmds, as_int = FALSE),
          flow_codes = input$f_flows %||% character(0),
          partner_codes = if (nzchar(trimws(input$f_partners))) gaw_parse_codes(input$f_partners) else NULL)
        key <- if (nzchar(input$f_key %||% "")) input$f_key else settings$api_key
        r <- shiny::withProgress(message = "取得中…",
                                 gaw_fetch_and_store(spec, con, settings$raw_dir, api_key = key, http_get = http_get))
        bump()
        shiny::tagList(
          gaw_msg("success", sprintf("%d 件を取得しました（取得ID: %s）", r$record_count, r$fetch_id)),
          if (isTRUE(r$truncated_suspected)) gaw_msg("warning", paste(
            "取得件数が上限に達しました。結果が途中で切れている可能性があります。",
            "期間や品目を分けて取得するか、無料APIキーを設定してください。")))
      }, error = function(e) gaw_msg("danger", paste("取得できませんでした:", conditionMessage(e))))
      output$f_msg <- shiny::renderUI(msg)
    })

    shiny::observeEvent(input$c_go, {
      msg <- tryCatch({
        if (is.null(input$c_file)) stop("CSVファイルを選んでください", call. = FALSE)
        if (!length(input$c_date) || is.na(input$c_date)) stop("ダウンロードした日を入力してください", call. = FALSE)
        dest <- file.path(settings$data_dir, "uploads", input$c_file$name)
        dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
        file.copy(input$c_file$datapath, dest, overwrite = TRUE)
        r <- gaw_import_csv(dest, con, settings$raw_dir,
                            retrieved_at = as.POSIXct(format(input$c_date), tz = "UTC"))
        bump()
        gaw_msg("success", sprintf("%d 行を取り込みました（取得ID: %s）", r$record_count, r$fetch_id))
      }, error = function(e) gaw_msg("danger", paste("取り込めませんでした:", conditionMessage(e))))
      output$c_msg <- shiny::renderUI(msg)
    })

    ref <- shiny::reactiveVal(gaw_load_cached_reference("reporters", settings$ref_dir))
    shiny::observeEvent(input$r_go, {
      tryCatch({
        gaw_fetch_reference("reporters", settings$ref_dir, http_get = http_get)
        ref(gaw_load_cached_reference("reporters", settings$ref_dir))
      }, error = function(e) shiny::showNotification(paste("取得できませんでした:", conditionMessage(e)), type = "error"))
    })
    output$r_meta <- shiny::renderUI({
      r <- ref(); if (is.null(r)) return(NULL)
      shiny::p(class = "note", sprintf("出典: %s ／ 取得日時: %s", r$meta$source %||% "不明", r$meta$retrieved_at %||% "不明"))
    })
    output$r_table <- DT::renderDT({ r <- ref(); if (is.null(r)) return(NULL); gaw_dt(r$data) })

    # ---------- 系列選択（②④共通） ----------
    series_select_ui <- function(prefix) {
      o <- opts()
      if (!nrow(o)) return(gaw_msg("info", "まだデータがありません。「① データ取得」タブで取得してください。"))
      reps <- o[!duplicated(o$reporter_code), ]
      with_m <- reps$reporter_code[reps$reporter_code %in% o$reporter_code[o$flow_code == "M"]]
      shiny::fluidRow(
        shiny::column(4, shiny::selectInput(paste0(prefix, "rep"), "報告国（分析対象の国）",
                                            stats::setNames(reps$reporter_code, paste(reps$reporter_code, reps$reporter_desc)),
                                            selected = if (length(with_m)) with_m[1] else reps$reporter_code[1])),
        shiny::column(4, shiny::uiOutput(paste0(prefix, "cmd_ui"))),
        shiny::column(4, shiny::uiOutput(paste0(prefix, "flow_ui"))))
    }
    series_select_server <- function(prefix) {
      output[[paste0(prefix, "cmd_ui")]] <- shiny::renderUI({
        o <- opts(); rep <- input[[paste0(prefix, "rep")]]; shiny::req(rep)
        o <- o[o$reporter_code == as.integer(rep) & !duplicated(paste(o$reporter_code, o$cmd_code)), ]
        shiny::selectInput(paste0(prefix, "cmd"), "品目（HSコード）", stats::setNames(o$cmd_code, paste(o$cmd_code, o$cmd_desc)))
      })
      output[[paste0(prefix, "flow_ui")]] <- shiny::renderUI({
        o <- opts(); rep <- input[[paste0(prefix, "rep")]]; cmd <- input[[paste0(prefix, "cmd")]]; shiny::req(rep, cmd)
        f <- sort(unique(o$flow_code[o$reporter_code == as.integer(rep) & o$cmd_code == cmd]))
        shiny::selectInput(paste0(prefix, "flow"), "貿易の流れ",
                           stats::setNames(f, ifelse(f == "M", "M 輸入", ifelse(f == "X", "X 輸出", f))),
                           selected = if ("M" %in% f) "M" else f[1])
      })
      shiny::reactive({
        version()
        rep <- input[[paste0(prefix, "rep")]]; cmd <- input[[paste0(prefix, "cmd")]]; flow <- input[[paste0(prefix, "flow")]]
        shiny::req(rep, cmd, flow)
        list(rep = as.integer(rep), cmd = cmd, flow = flow,
             df = gaw_query(con, reporter_code = as.integer(rep), cmd_code = cmd, flow_code = flow))
      })
    }

    # ---------- ② 依存度分析 ----------
    output$a_select <- shiny::renderUI({
      shiny::tagList(series_select_ui("a_"), shiny::uiOutput("a_period_ui"))
    })
    a_series <- series_select_server("a_")
    output$a_period_ui <- shiny::renderUI({
      s <- a_series(); p <- sort(unique(as.character(s$df$period))); shiny::req(length(p))
      shiny::selectInput("a_period", "期間", p, selected = p[length(p)])
    })
    a_res <- shiny::reactive({
      s <- a_series(); shiny::req(input$a_period, input$a_period %in% s$df$period)
      gaw_supplier_shares(s$df, input$a_period)
    })
    output$a_metrics <- shiny::renderUI({
      s <- a_res()$summary; ser <- a_series()
      nir <- NULL
      if (ser$flow == "M") {
        ex <- gaw_query(con, reporter_code = ser$rep, cmd_code = ser$cmd, flow_code = "X",
                        periods = input$a_period, partner_code = 0)
        x <- if (nrow(ex)) ex$primary_value[1] else NA_real_
        v <- gaw_net_import_ratio(s$world_total, x)
        nir <- shiny::p(shiny::strong(sprintf("純輸入比率 (輸入−輸出)/(輸入+輸出): %s",
                                              if (is.na(v)) "データなし（輸出のWorld計が未取得）" else sprintf("%+.2f", v))),
                        "　※国内生産を含まないため「消費に占める輸入割合」ではありません。")
      }
      shiny::tagList(
        gaw_metric("HHI（0〜10,000）", gaw_fmt_num(s$hhi)),
        gaw_metric("集中度区分", if (is.na(s$hhi_class)) "データなし" else s$hhi_class),
        gaw_metric("最大供給国", if (is.na(s$top_partner)) "データなし" else s$top_partner),
        gaw_metric("最大供給国のシェア", gaw_fmt_pct(s$cr1)),
        gaw_metric("上位3か国シェア", gaw_fmt_pct(s$cr3)),
        gaw_metric("World 計（報告値）", gaw_fmt_usd(s$world_total)),
        shiny::p(class = "note", sprintf(paste0(
          "値のある相手国 %d（うちゼロ %d）／ 欠損 %d。相手国合計 / World 計（カバー率）: %s。",
          "欠損はゼロとして計算していません。HHI区分: 1,000未満=低集中、1,000〜1,800=中程度、1,800超=高集中",
          "（米司法省・FTC 2023年合併ガイドラインの区分を参考値として使用）。"),
          s$n_partners_valued, s$n_partners_zero, s$n_partners_missing, gaw_fmt_pct(s$coverage))),
        nir)
    })
    output$a_bar <- plotly::renderPlotly({
      t <- a_res()$table; v <- utils::head(t[!is.na(t$value), ], 15)
      shiny::validate(shiny::need(nrow(v) > 0, "相手国別のデータがありません（World 計のみ、または全て欠損）。"))
      v$partner_label <- factor(v$partner_label, levels = rev(v$partner_label))
      plotly::layout(plotly::plot_ly(v, x = ~share, y = ~partner_label, type = "bar", orientation = "h"),
                     title = paste(input$a_period, "相手国別シェア（上位15）"),
                     xaxis = list(title = "シェア", tickformat = ".0%"), yaxis = list(title = "相手国"))
    })
    output$a_table <- DT::renderDT(gaw_dt(a_res()$table))
    output$a_prov <- shiny::renderUI(gaw_prov_text(a_res()$table))
    output$a_dl <- shiny::downloadHandler(
      filename = function() { s <- a_series(); sprintf("shares_%s_%s_%s_%s.csv", s$rep, s$cmd, s$flow, input$a_period) },
      content = function(file) {
        s <- a_series(); t <- a_res()$table
        gaw_write_csv(t, c(list(title = "相手国別シェア", reporter = s$rep, cmd = s$cmd, flow = s$flow,
                                period = input$a_period, summary = a_res()$summary), gaw_provenance_of(t)), file)
      })
    a_ts <- shiny::reactive(gaw_concentration_over_time(a_series()$df))
    output$a_ts <- plotly::renderPlotly({
      ts <- a_ts(); shiny::req(nrow(ts) > 1)
      plotly::layout(plotly::plot_ly(ts, x = ~period, y = ~hhi, type = "scatter", mode = "lines+markers"),
                     title = "HHI の推移", xaxis = list(title = "期間"), yaxis = list(title = "HHI"))
    })
    output$a_partner_select <- shiny::renderUI({
      t <- a_res()$table; v <- t[!is.na(t$value), ]; shiny::req(nrow(v))
      shiny::selectInput("a_partner", "特定の相手国への依存度の推移", stats::setNames(v$partner_code, v$partner_label))
    })
    output$a_dep <- plotly::renderPlotly({
      shiny::req(input$a_partner)
      dep <- gaw_partner_dependence(a_series()$df, as.integer(input$a_partner))
      plotly::layout(plotly::plot_ly(dep, x = ~period, y = ~share, type = "scatter", mode = "lines+markers"),
                     title = "選んだ相手国のシェア", xaxis = list(title = "期間"),
                     yaxis = list(title = "シェア", tickformat = ".0%"))
    })
    output$a_ts_table <- DT::renderDT(gaw_dt(a_ts()))
    output$a_ts_dl <- shiny::downloadHandler(
      filename = function() { s <- a_series(); sprintf("timeseries_%s_%s_%s.csv", s$rep, s$cmd, s$flow) },
      content = function(file) {
        s <- a_series(); ts <- a_ts(); ts$reporter <- s$rep; ts$cmd <- s$cmd; ts$flow <- s$flow
        gaw_write_csv(ts, c(list(title = "集中度の推移", reporter = s$rep, cmd = s$cmd, flow = s$flow),
                            gaw_provenance_of(s$df)), file)
      })

    # ---------- ③ ネットワーク ----------
    output$n_select <- shiny::renderUI({
      o <- opts(); o <- o[o$flow_code == "M", ]
      if (!nrow(o)) return(gaw_msg("info", "輸入データがありません。複数の報告国の輸入を取得すると、供給国→輸入国のネットワークを表示します。"))
      shiny::fluidRow(
        shiny::column(4, shiny::selectInput("n_cmd", "品目", sort(unique(o$cmd_code)))),
        shiny::column(4, shiny::uiOutput("n_period_ui")),
        shiny::column(4, shiny::sliderInput("n_top", "表示する取引の数（金額の大きい順）", 10, 200, 60)))
    })
    output$n_period_ui <- shiny::renderUI({
      o <- opts(); shiny::req(input$n_cmd)
      shiny::selectInput("n_period", "期間", sort(unique(o$period[o$flow_code == "M" & o$cmd_code == input$n_cmd])))
    })
    n_data <- shiny::reactive({
      shiny::req(input$n_cmd, input$n_period, input$n_top); version()
      df <- gaw_query(con, cmd_code = input$n_cmd, flow_code = "M", periods = input$n_period)
      list(df = df, edges = gaw_build_edges(df, input$n_period, input$n_cmd, top_n = input$n_top))
    })
    output$n_fig <- plotly::renderPlotly({
      d <- n_data(); gaw_network_figure(d$edges, sprintf("%s %s 供給国 → 輸入国（輸入国側の報告値）", input$n_cmd, input$n_period))
    })
    output$n_prov <- shiny::renderUI({
      d <- n_data()
      shiny::tagList(shiny::p(class = "note", sprintf("表示中の輸入国: %d か国。欠損・ゼロの取引は線を引いていません。",
                                                      length(unique(d$df$reporter_code)))), gaw_prov_text(d$df))
    })
    output$n_table <- DT::renderDT(gaw_dt(n_data()$edges))
    output$n_dl <- shiny::downloadHandler(
      filename = function() sprintf("network_%s_%s.csv", input$n_cmd, input$n_period),
      content = function(file) {
        d <- n_data()
        gaw_write_csv(d$edges, c(list(title = "貿易ネットワーク", cmd = input$n_cmd, period = input$n_period,
                                      top_n = input$n_top), gaw_provenance_of(d$df)), file)
      })

    # ---------- ④ 供給途絶 ----------
    output$s_select <- shiny::renderUI(series_select_ui("s_"))
    s_series <- series_select_server("s_")
    s_base <- shiny::reactive({
      s <- s_series(); shiny::req(input$s_period, s$flow == "M", input$s_period %in% s$df$period)
      gaw_supplier_shares(s$df, input$s_period)
    })
    output$s_controls <- shiny::renderUI({
      s <- s_series()
      if (s$flow != "M") return(gaw_msg("warning", "供給途絶シミュレーションは輸入（M）データで行います。"))
      p <- sort(unique(as.character(s$df$period)), decreasing = TRUE)
      shiny::tagList(
        shiny::selectInput("s_period", "期間", p),
        shiny::uiOutput("s_disrupt_ui"),
        shiny::fluidRow(
          shiny::column(6, shiny::sliderInput("s_rate", "途絶率（%）", 0, 100, 100)),
          shiny::column(6, shiny::sliderInput("s_alpha", "代替国が他国向け輸出から振り向けられる割合（%・仮定）", 0, 100, 20))))
    })
    output$s_disrupt_ui <- shiny::renderUI({
      t <- s_base()$table; v <- t[!is.na(t$value), ]; shiny::req(nrow(v))
      shiny::selectizeInput("s_disrupted", "途絶する供給国", stats::setNames(v$partner_code, v$partner_label),
                            selected = v$partner_code[1], multiple = TRUE)
    })
    s_exports <- shiny::reactive({
      version(); shiny::req(input$s_period)
      xdf <- gaw_query(con, cmd_code = s_series()$cmd, flow_code = "X", periods = input$s_period, partner_code = 0)
      list(df = xdf, map = stats::setNames(xdf$primary_value, xdf$reporter_code))
    })
    s_alts <- shiny::reactive({
      t <- s_base()$table; v <- t$partner_code[!is.na(t$value)]
      setdiff(v, as.integer(input$s_disrupted %||% character(0)))
    })
    output$s_alt <- shiny::renderUI({
      missing <- setdiff(s_alts(), as.integer(names(s_exports()$map)))
      if (!length(missing)) return(NULL)
      shiny::tagList(
        shiny::p(sprintf("代替国 %d か国の世界向け輸出データが未取得です（未取得の国の代替能力は「不明」として扱い、ゼロとは見なしません）。",
                         length(missing))),
        shiny::actionButton("s_fetch", "代替国の世界向け輸出を Comtrade から取得"))
    })
    shiny::observeEvent(input$s_fetch, {
      missing <- setdiff(s_alts(), as.integer(names(s_exports()$map)))
      tryCatch({
        gaw_fetch_and_store(gaw_spec(missing, input$s_period, s_series()$cmd, flow_codes = "X", partner_codes = 0),
                            con, settings$raw_dir, api_key = settings$api_key, http_get = http_get)
        bump()
      }, error = function(e) shiny::showNotification(paste("取得できませんでした:", conditionMessage(e)), type = "error"))
    })
    s_res <- shiny::reactive({
      shiny::req(input$s_disrupted, input$s_rate, input$s_alpha)
      b <- s_base(); shiny::req(!is.na(b$summary$partner_sum), b$summary$partner_sum > 0)
      gaw_simulate_disruption(b$table, as.integer(input$s_disrupted), input$s_rate / 100, input$s_alpha / 100,
                              s_exports()$map)
    })
    output$s_metrics <- shiny::renderUI({
      r <- s_res()$result
      shiny::tagList(
        gaw_metric(sprintf("不足額（途絶前の %s）", gaw_fmt_pct(r$shortfall_share)), gaw_fmt_usd(r$shortfall)),
        gaw_metric("代替で埋まる額", gaw_fmt_usd(r$covered)),
        gaw_metric(sprintf("残る不足額（途絶前の %s）", gaw_fmt_pct(r$residual_gap_share)), gaw_fmt_usd(r$residual_gap)),
        gaw_metric("HHI 途絶前→後", sprintf("%s → %s", gaw_fmt_num(r$hhi_before), gaw_fmt_num(r$hhi_after))),
        shiny::p(class = "note", sprintf("代替国 %d か国中、輸出データ不明 %d か国（不明の国の代替能力は「代替で埋まる額」に含めていません）。",
                                         r$n_alternatives, r$n_alternatives_unknown)))
    })
    output$s_bar <- plotly::renderPlotly({
      d <- utils::head(s_res()$detail, 20)
      d$partner_label <- factor(d$partner_label, levels = rev(d$partner_label))
      p <- plotly::plot_ly(d, y = ~partner_label, x = ~value, type = "bar", orientation = "h", name = "途絶前")
      p <- plotly::add_trace(p, x = ~value_after, name = "途絶後")
      plotly::layout(p, barmode = "group", xaxis = list(title = "輸入額（USD）"), yaxis = list(title = "供給国"))
    })
    output$s_table <- DT::renderDT(gaw_dt(s_res()$detail))
    output$s_prov <- shiny::renderUI(gaw_prov_text(rbind_prov(s_series()$df, s_exports()$df)))
    output$s_dl <- shiny::downloadHandler(
      filename = function() sprintf("disruption_%s_%s_%s.csv", s_series()$rep, s_series()$cmd, input$s_period),
      content = function(file) {
        s <- s_series(); r <- s_res()
        gaw_write_csv(r$detail, c(list(title = "供給途絶シミュレーション", reporter = s$rep, cmd = s$cmd,
                                       period = input$s_period, disrupted = as.integer(input$s_disrupted),
                                       result = r$result, note = "仮定に基づく機械的試算であり予測ではない"),
                                  gaw_provenance_of(rbind_prov(s$df, s_exports()$df))), file)
      })

    # ---------- 取得履歴 ----------
    output$h_table <- DT::renderDT({ version(); gaw_dt(gaw_fetch_log(con)) })
  }
}

rbind_prov <- function(a, b) {
  cols <- c("fetch_id", "source", "retrieved_at")
  rbind(a[, cols, drop = FALSE], b[, cols, drop = FALSE])
}
