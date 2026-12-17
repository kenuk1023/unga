test_that("欠損は欠損のまま、ゼロはゼロのまま", {
  df <- records_df(rec(392, 1, NULL), rec(392, 2, 0), rec(392, 3, ""))
  v <- setNames(df$primary_value, df$partner_code)
  expect_true(is.na(v[["1"]]) && is.na(v[["3"]]))
  expect_equal(v[["2"]], 0)
})

test_that("内訳行は除外される", {
  df <- records_df(rec(392, 1, 10), rec(392, 1, 5, motCode = 1000), rec(392, 1, 5, customsCode = "C01"),
                   rec(392, 1, 5, partner2Code = 4))
  expect_equal(nrow(df), 1)
  expect_equal(df$primary_value, 10)
})

test_that("CSV風の列名（大文字小文字）と文字列値", {
  raw <- data.frame(Period = "2023", ReporterCode = "392", PartnerCode = "0", FlowCode = "m",
                    CmdCode = "2846", PrimaryValue = "1,234.5", FreqCode = "A", stringsAsFactors = FALSE)
  df <- gaw_normalize(raw)
  expect_equal(df$primary_value, 1234.5)
  expect_equal(df$flow_code, "M")
  expect_identical(df$reporter_code, 392L)
})

test_that("必須項目の欠落はエラー", {
  expect_error(gaw_normalize(data.frame(period = "2023", reporterCode = 392)))
})

test_that("HSコード先頭の0を保持", {
  expect_equal(records_df(rec(392, 1, 1, cmd = "0101"))$cmd_code, "0101")
})
