test_that("シェアとHHIが手計算と一致する（Python版と同じ値）", {
  con <- loaded_store(); on.exit(gaw_store_close(con))
  df <- gaw_query(con, reporter_code = 392, cmd_code = "2846", flow_code = "M")
  r <- gaw_supplier_shares(df, "2023"); s <- r$summary; t <- r$table
  expect_equal(s$hhi, 3600 + 900 + 100)
  expect_equal(s$hhi_class, "高集中")
  expect_equal(s$cr1, 0.6); expect_equal(s$cr3, 1.0)
  expect_equal(s$world_total, 1000); expect_equal(s$coverage, 1)
  expect_equal(c(s$n_partners_missing, s$n_partners_zero, s$n_partners_valued), c(1, 1, 4))
  expect_equal(s$top_partner, "China")
  st <- setNames(t$status, t$partner_code)
  expect_equal(unname(st[c("842", "36", "156")]), c("欠損", "ゼロ", "値あり"))
  expect_equal(t$partner_code[1], 156L)
  expect_true(all(c("fetch_id", "source", "retrieved_at") %in% names(t)))
})

test_that("全て欠損ならNA（ゼロにしない）", {
  s <- gaw_supplier_shares(records_df(rec(1, 2, NULL), rec(1, 3, NULL)), "2023")$summary
  expect_true(is.na(s$hhi) && is.na(s$cr1) && is.na(s$partner_sum))
  expect_equal(s$n_partners_missing, 2)
})

test_that("全てゼロならHHIはNA", {
  s <- gaw_supplier_shares(records_df(rec(1, 2, 0), rec(1, 3, 0)), "2023")$summary
  expect_true(is.na(s$hhi)); expect_equal(s$partner_sum, 0)
})

test_that("World欠損ならカバー率は不明", {
  s <- gaw_supplier_shares(records_df(rec(1, 0, NULL), rec(1, 2, 5)), "2023")$summary
  expect_true(is.na(s$world_total) && is.na(s$coverage)); expect_equal(s$hhi, 10000)
})

test_that("同順位の並びが決定的", {
  df <- records_df(rec(1, 9, 5), rec(1, 3, 5), rec(1, 7, 5))
  expect_equal(gaw_supplier_shares(df, "2023")$table$partner_code, c(3L, 7L, 9L))
  expect_equal(gaw_supplier_shares(df[3:1, ], "2023")$table$partner_code, c(3L, 7L, 9L))
})

test_that("重複・品目混在はエラー", {
  expect_error(gaw_supplier_shares(records_df(rec(1, 2, 5), rec(1, 2, 6)), "2023"))
  expect_error(gaw_supplier_shares(records_df(rec(1, 2, 5, cmd = "01"), rec(1, 3, 6, cmd = "02")), "2023"))
})

test_that("HHI関数・区分・純輸入比率", {
  expect_equal(gaw_hhi_from_values(c(1, 1, 1, 1)), 2500)
  expect_equal(gaw_hhi_from_values(c(NA, 5)), 10000)
  expect_true(is.na(gaw_hhi_from_values(NA)))
  expect_error(gaw_hhi_from_values(c(-1, 2)))
  expect_equal(c(gaw_classify_hhi(999.9), gaw_classify_hhi(1000), gaw_classify_hhi(1800), gaw_classify_hhi(1800.1)),
               c("低集中", "中程度", "中程度", "高集中"))
  expect_true(is.na(gaw_classify_hhi(NA)))
  expect_equal(gaw_net_import_ratio(300, 100), 0.5)
  expect_true(is.na(gaw_net_import_ratio(NA, 100)))
  expect_true(is.na(gaw_net_import_ratio(0, 0)))
  expect_equal(gaw_net_import_ratio(0, 10), -1)
})

test_that("推移と特定国依存", {
  df <- records_df(rec(1, 2, 8, period = "2021"), rec(1, 3, 2, period = "2021"), rec(1, 3, 10, period = "2022"))
  ts <- gaw_concentration_over_time(df)
  expect_equal(ts$period, c("2021", "2022")); expect_equal(ts$hhi, c(6800, 10000))
  dep <- gaw_partner_dependence(df, 2)
  expect_equal(dep$share[1], 0.8)
  expect_equal(dep$status[2], "報告なし"); expect_true(is.na(dep$share[2]))
})
