# 画面ロジックの試験（shiny::testServer）。通信は模擬関数のみ。

make_settings <- function() {
  d <- tempfile("gawdata")
  list(data_dir = d, db_path = file.path(d, "gaw.duckdb"), raw_dir = file.path(d, "raw"),
       ref_dir = file.path(d, "reference"), api_key = NULL)
}

test_that("取得ボタン → 依存度分析 → 供給途絶 の流れが動く", {
  st <- make_settings()
  h <- fake_http(list(resp(200, fixture_bytes()),
                      payload(list(rec(704, 0, 1300, flow = "X"), rec(250, 0, 100, flow = "X")))))
  shiny::testServer(gaw_server_factory(st, http_get = h$fn), {
    session$setInputs(f_reporters = "392", f_cmds = "2846", f_from = 2023, f_to = 2023, f_flows = "M",
                      f_partners = "", f_key = "", f_go = 1)
    expect_equal(nrow(gaw_fetch_log(con)), 1)
    expect_match(h$calls[[1]]$url, "public/v1/preview")

    session$setInputs(a_rep = "392", a_cmd = "2846", a_flow = "M", a_period = "2023")
    s <- a_res()$summary
    expect_equal(s$hhi, 4600)
    expect_equal(s$n_partners_missing, 1)
    expect_true(grepl("4,600", paste(as.character(output$a_metrics$html), collapse = "")))

    session$setInputs(s_rep = "392", s_cmd = "2846", s_flow = "M", s_period = "2023",
                      s_disrupted = "156", s_rate = 100, s_alpha = 50)
    expect_equal(sort(s_alts()), c(36L, 250L, 704L))
    session$setInputs(s_fetch = 1)  # 代替国の世界向け輸出を取得
    expect_equal(nrow(gaw_fetch_log(con)), 2)
    r <- s_res()$result
    expect_equal(c(r$shortfall, r$covered, r$residual_gap, r$n_alternatives_unknown), c(600, 500, 100, 1))
  })
})

test_that("取得エラーは日本語で表示され、何も保存されない", {
  st <- make_settings()
  h <- fake_http(list(resp(401, "unauthorized"), resp(401, "unauthorized"), resp(401, "unauthorized")))
  shiny::testServer(gaw_server_factory(st, http_get = h$fn), {
    session$setInputs(f_reporters = "392", f_cmds = "2846", f_from = 2023, f_to = 2023, f_flows = "M",
                      f_partners = "", f_key = "", f_go = 1)
    expect_match(paste(as.character(output$f_msg$html), collapse = ""), "取得できませんでした")
    expect_equal(nrow(gaw_fetch_log(con)), 0)
    session$setInputs(f_reporters = "abc", f_go = 2)
    expect_match(paste(as.character(output$f_msg$html), collapse = ""), "数字で入力")
  })
})
