shares_fixture <- function() {
  con <- loaded_store(); on.exit(gaw_store_close(con))
  gaw_supplier_shares(gaw_query(con, reporter_code = 392, cmd_code = "2846", flow_code = "M"), "2023")$table
}

test_that("供給途絶が手計算と一致する（Python版と同じ値）", {
  sim <- gaw_simulate_disruption(shares_fixture(), 156, 1, 0.5, c(`704` = 1300, `250` = 100, `36` = NA))
  r <- sim$result
  expect_equal(c(r$baseline_total, r$shortfall, r$substitutable, r$covered, r$residual_gap),
               c(1000, 600, 500, 500, 100))
  expect_equal(r$n_alternatives_unknown, 1)
  expect_equal(r$hhi_before, 4600)
  expect_equal(r$hhi_after, ((800 / 900)^2 + (100 / 900)^2) * 10000)
  after <- setNames(sim$detail$value_after, sim$detail$partner_code)
  expect_equal(unname(after[c("156", "704")]), c(0, 800))
})

test_that("部分途絶・代替データなし", {
  r <- gaw_simulate_disruption(shares_fixture(), 156, 0.5, 0.5)$result
  expect_equal(c(r$shortfall, r$covered, r$n_alternatives_unknown), c(300, 0, 3))
})

test_that("途絶の入力チェック", {
  s <- shares_fixture()
  expect_error(gaw_simulate_disruption(s, 156, 1.5, 0.5))
  expect_error(gaw_simulate_disruption(s, integer(0), 1, 0.5))
  expect_error(gaw_simulate_disruption(s, 156, 1, -0.1))
})

net_df <- function() records_df(rec(392, 156, 600), rec(392, 704, 300), rec(392, 0, 900),
                                rec(410, 156, 500), rec(410, 36, NULL), rec(410, 842, 0))

test_that("ネットワークはWorld・欠損・ゼロを除外し、配置は決定的", {
  e <- gaw_build_edges(net_df(), "2023", "2846")
  expect_equal(e$value, c(600, 500, 300))
  expect_false(0L %in% e$source_code)
  expect_identical(gaw_layout(e), gaw_layout(e[3:1, ]))
  expect_s3_class(gaw_network_figure(e, "t"), "plotly")
  expect_s3_class(gaw_network_figure(e[0, ], "t"), "plotly")
})

test_that("CSV出力: メタデータとNA/0の区別、ハッシュの再現性", {
  s <- shares_fixture()
  txt <- gaw_csv_text(s, c(list(title = "test"), gaw_provenance_of(s)), exported_at = FIXED_NOW)
  expect_match(txt, "# sources:", fixed = TRUE)
  expect_match(txt, "# fetch_ids:", fixed = TRUE)
  expect_match(txt, "# result_sha256:", fixed = TRUE)
  p <- tempfile(fileext = ".csv")
  gaw_write_csv(s, gaw_provenance_of(s), p)
  back <- read.csv(p, comment.char = "#", na.strings = "NA", fileEncoding = "UTF-8-BOM")
  v <- setNames(back$value, back$partner_code)
  expect_true(is.na(v[["842"]])); expect_equal(v[["36"]], 0)
  expect_equal(gaw_result_hash(s), gaw_result_hash(s[, , drop = FALSE]))
  expect_error(gaw_csv_text(data.frame(a = 1), list()))
})

test_that("参照リストの解析とキャッシュ", {
  d <- tempfile()
  h <- fake_http(list(resp(200, '{"results":[{"id":392,"text":"Japan"},{"id":null,"text":"x"}]}')))
  df <- gaw_fetch_reference("reporters", d, http_get = h$fn)
  expect_equal(df, data.frame(code = "392", label = "Japan"))
  cached <- gaw_load_cached_reference("reporters", d)
  expect_equal(cached$data, df)
  expect_match(cached$meta$source, "Reporters.json$")
  expect_error(gaw_parse_reference('{"data":[]}'))
})
