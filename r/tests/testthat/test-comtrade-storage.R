test_that("プレビュー取得で出典・取得日・生応答が保存される", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  raw_dir <- tempfile("raw")
  h <- fake_http(list(resp(200, fixture_bytes())))
  r <- gaw_fetch_and_store(spec_default(), con, raw_dir, http_get = h$fn, clock = function() FIXED_NOW)
  expect_equal(r$source, GAW_SOURCE_PREVIEW)
  expect_match(h$calls[[1]]$url, "public/v1/preview/C/A/HS", fixed = TRUE)
  expect_identical(readBin(file.path(raw_dir, paste0(r$fetch_id, ".json")), "raw", 1e6), fixture_bytes())
  expect_false(r$truncated_suspected)
  flows <- gaw_query(con, reporter_code = 392)
  expect_equal(nrow(flows), 6)
  expect_true(all(flows$source == GAW_SOURCE_PREVIEW))
  expect_true(all(flows$fetch_id == r$fetch_id))
  expect_true(all(flows$retrieved_at == FIXED_NOW))
  expect_equal(gaw_fetch_log(con)$response_sha256[1],
               digest::digest(fixture_bytes(), algo = "sha256", serialize = FALSE))
})

test_that("APIキーはヘッダでのみ送られ、保存されない", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(resp(200, fixture_bytes())))
  r <- gaw_fetch_and_store(spec_default(), con, tempfile(), api_key = "SECRET-KEY-123", http_get = h$fn)
  expect_equal(r$source, GAW_SOURCE_API)
  expect_equal(h$calls[[1]]$headers[["Ocp-Apim-Subscription-Key"]], "SECRET-KEY-123")
  expect_false(grepl("SECRET", paste(unlist(h$calls[[1]]$query), collapse = "")))
  expect_false(any(grepl("SECRET", unlist(gaw_fetch_log(con)))))
})

test_that("上限件数に達したら切り捨ての疑い", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(payload(lapply(1:500, function(i) rec(392, i, 1)))))
  r <- gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn)
  expect_true(r$truncated_suspected)
})

test_that("HTTPエラーでは何も保存しない", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(resp(401, "unauthorized")))
  expect_error(gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn, retries = 0), "401")
  expect_equal(nrow(gaw_fetch_log(con)), 0)
})

test_that("一時的な障害は再試行する", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(resp(503, "busy"), simpleError("timeout"), resp(200, fixture_bytes())))
  r <- gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn, wait = function(s) NULL)
  expect_equal(length(h$calls), 3)
  expect_equal(r$http_status, 200L)
})

test_that("APIのerror項目はエラーになる", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(resp(200, '{"data": [], "error": "bad request"}')))
  expect_error(gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn), "bad request")
})

test_that("入力チェック", {
  expect_error(gaw_validate_spec(spec_default(periods = "23")))
  expect_error(gaw_validate_spec(spec_default(freq_code = "Q")))
  expect_error(gaw_validate_spec(spec_default(flow_codes = "Z")))
  expect_error(gaw_validate_spec(spec_default(reporter_codes = integer(0))))
})

test_that("最新版ビューは新しい取得を優先し、履歴も残る", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  h <- fake_http(list(payload(list(rec(392, 156, 100))), payload(list(rec(392, 156, 120)))))
  r1 <- gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn,
                            clock = function() as.POSIXct("2026-01-01", tz = "UTC"))
  gaw_fetch_and_store(spec_default(), con, tempfile(), http_get = h$fn,
                      clock = function() as.POSIXct("2026-02-01", tz = "UTC"))
  expect_equal(gaw_query(con, reporter_code = 392)$primary_value, 120)
  expect_equal(gaw_query(con, fetch_ids = r1$fetch_id)$primary_value, 100)
})

test_that("CSV取り込みで欠損が保たれる", {
  con <- gaw_store_open(); on.exit(gaw_store_close(con))
  p <- tempfile(fileext = ".csv")
  write.csv(data.frame(Period = "2022", ReporterCode = 392, PartnerCode = 156, FlowCode = "M",
                       CmdCode = "2846", PrimaryValue = "", FreqCode = "A"), p, row.names = FALSE)
  r <- gaw_import_csv(p, con, tempfile(), retrieved_at = FIXED_NOW)
  df <- gaw_query(con, reporter_code = 392)
  expect_true(is.na(df$primary_value))
  expect_equal(df$source, r$source)
  expect_error(gaw_import_csv(p, con, tempfile(), retrieved_at = "2026-01-01"))
})
