# テスト共通部品。ここで扱う数値はすべて合成テストデータであり、実在の統計ではない。
for (f in sort(list.files(file.path("..", "..", "R"), pattern = "\\.R$", full.names = TRUE))) source(f, encoding = "UTF-8")

FIXTURE <- file.path("..", "..", "..", "tests", "fixtures", "comtrade_preview_sample.json")  # Python版と共通
FIXED_NOW <- as.POSIXct("2026-01-02 03:04:05", tz = "UTC")

fixture_bytes <- function() readBin(FIXTURE, "raw", file.info(FIXTURE)$size)

fake_http <- function(responses) {
  env <- new.env()
  env$responses <- responses
  env$calls <- list()
  env$fn <- function(url, query = list(), headers = list()) {
    env$calls[[length(env$calls) + 1]] <- list(url = url, query = query, headers = headers)
    r <- env$responses[[1]]
    env$responses <- env$responses[-1]
    if (inherits(r, "error")) stop(r)
    r
  }
  env
}

resp <- function(status, body) list(status = status, body = if (is.raw(body)) body else charToRaw(enc2utf8(body)))

payload <- function(records) {
  resp(200, as.character(jsonlite::toJSON(list(`_fixture_note` = "合成テストデータ", count = length(records),
                                              data = records, error = ""), auto_unbox = TRUE, null = "null", na = "null")))
}

rec <- function(reporter, partner, value, period = "2023", flow = "M", cmd = "2846", ...) {
  r <- list(freqCode = "A", period = period, reporterCode = reporter, reporterISO = paste0("R", reporter),
            partnerCode = partner, partnerISO = paste0("P", partner), partnerDesc = paste("Partner", partner),
            flowCode = flow, cmdCode = cmd, classificationCode = "H6", primaryValue = if (is.null(value)) NA else value,
            partner2Code = 0, customsCode = "C00", motCode = 0)
  modifyList(r, list(...))
}

records_df <- function(...) gaw_normalize(jsonlite::fromJSON(jsonlite::toJSON(list(...), auto_unbox = TRUE, na = "null")))

spec_default <- function(...) {
  a <- modifyList(list(reporter_codes = 392, periods = "2023", cmd_codes = "2846"), list(...))
  do.call(gaw_spec, a)
}

loaded_store <- function() {
  con <- gaw_store_open(":memory:")
  h <- fake_http(list(resp(200, fixture_bytes())))
  gaw_fetch_and_store(spec_default(), con, tempfile("raw"), http_get = h$fn, clock = function() FIXED_NOW)
  con
}
