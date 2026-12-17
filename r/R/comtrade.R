# UN Comtrade API からの取得。キーは HTTP ヘッダで送り、URL・ログ・DB には残さない。

GAW_BASE <- "https://comtradeapi.un.org"
GAW_SOURCE_API <- "UN Comtrade API (comtradeapi.un.org)"
GAW_SOURCE_PREVIEW <- "UN Comtrade Public Preview API (comtradeapi.un.org)"
GAW_SOURCE_CSV <- "UN Comtrade (公式サイトからダウンロードしたCSV)"
GAW_PREVIEW_MAX_RECORDS <- 500L   # プレビュー上限（第三者情報。docs/01 参照）
GAW_DATA_MAX_RECORDS <- 100000L   # 無料キーの1回上限（公式Wiki）

gaw_spec <- function(reporter_codes, periods, cmd_codes, flow_codes = "M", partner_codes = NULL,
                     freq_code = "A", type_code = "C", cl_code = "HS") {
  list(reporter_codes = as.integer(reporter_codes), periods = as.character(periods),
       cmd_codes = as.character(cmd_codes), flow_codes = as.character(flow_codes),
       partner_codes = if (is.null(partner_codes)) NULL else as.integer(partner_codes),
       freq_code = freq_code, type_code = type_code, cl_code = cl_code)
}

gaw_validate_spec <- function(spec) {
  if (!length(spec$reporter_codes) || !length(spec$periods) || !length(spec$cmd_codes) ||
      anyNA(spec$reporter_codes)) {
    stop("報告国・期間・品目は少なくとも1つ指定してください", call. = FALSE)
  }
  if (!spec$freq_code %in% c("A", "M")) stop("頻度は A（年次）または M（月次）です", call. = FALSE)
  n <- if (spec$freq_code == "A") 4 else 6
  for (p in spec$periods) {
    if (!grepl(sprintf("^[0-9]{%d}$", n), p)) {
      stop(sprintf("期間 '%s' の形式が不正です（%s）", p, if (n == 4) "YYYY" else "YYYYMM"), call. = FALSE)
    }
  }
  bad <- setdiff(spec$flow_codes, c("M", "X", "RM", "RX"))
  if (length(bad) || !length(spec$flow_codes)) stop("貿易の流れの指定が不正です", call. = FALSE)
  invisible(TRUE)
}

gaw_spec_params <- function(spec, max_records) {
  p <- list(reporterCode = paste(spec$reporter_codes, collapse = ","),
            period = paste(spec$periods, collapse = ","),
            cmdCode = paste(spec$cmd_codes, collapse = ","),
            flowCode = paste(spec$flow_codes, collapse = ","),
            partner2Code = "0", customsCode = "C00", motCode = "0",
            breakdownMode = "classic", includeDesc = "true", maxRecords = as.character(max_records))
  if (!is.null(spec$partner_codes)) p$partnerCode <- paste(spec$partner_codes, collapse = ",")
  p
}

gaw_build_url <- function(endpoint, params) {
  q <- paste(names(params), vapply(params, function(v) utils::URLencode(v, reserved = TRUE), ""),
             sep = "=", collapse = "&")
  paste0(endpoint, "?", q)
}

# 実際の通信。list(status, body = raw) を返す。テストでは同じ形の関数に差し替える。
gaw_http_get <- function(url, query = list(), headers = list()) {
  req <- httr2::request(url)
  if (length(query)) req <- httr2::req_url_query(req, !!!query)
  if (length(headers)) req <- httr2::req_headers(req, !!!headers)
  req <- httr2::req_timeout(req, 120)
  req <- httr2::req_error(req, is_error = function(resp) FALSE)
  resp <- httr2::req_perform(req)
  list(status = httr2::resp_status(resp), body = httr2::resp_body_raw(resp))
}

gaw_utc_now <- function() as.POSIXct(format(Sys.time(), tz = "UTC"), tz = "UTC")

gaw_new_fetch_id <- function(now) {
  salt <- digest::digest(list(as.numeric(Sys.time()), Sys.getpid(), proc.time()[["elapsed"]]), algo = "md5")
  paste0(format(now, "%Y%m%dT%H%M%SZ", tz = "UTC"), "-", substr(salt, 1, 8))
}

gaw_raw_to_text <- function(body) {
  txt <- rawToChar(body)
  Encoding(txt) <- "UTF-8"
  sub("^\ufeff", "", txt)
}

gaw_parse_payload <- function(body) {
  payload <- tryCatch(jsonlite::fromJSON(gaw_raw_to_text(body), simplifyVector = TRUE),
                      error = function(e) stop("応答がJSONとして読めませんでした", call. = FALSE))
  err <- payload$error
  if (!is.null(err) && length(err) && !is.na(err[1]) && nzchar(err[1])) {
    stop(paste("Comtrade がエラーを返しました:", err[1]), call. = FALSE)
  }
  if (!"data" %in% names(payload)) stop("応答に data 項目がありません", call. = FALSE)
  d <- payload$data
  if (is.null(d) || length(d) == 0) return(data.frame())
  as.data.frame(d, stringsAsFactors = FALSE)
}

# 取得 → 生応答保存 → 正規化 → DB保存。保存した記録（list）を返す。
gaw_fetch_and_store <- function(spec, con, raw_dir, api_key = NULL, http_get = gaw_http_get,
                                clock = gaw_utc_now, retries = 2, wait = function(s) Sys.sleep(s)) {
  gaw_validate_spec(spec)
  if (!is.null(api_key) && nzchar(api_key)) {
    endpoint <- sprintf("%s/data/v1/get/%s/%s/%s", GAW_BASE, spec$type_code, spec$freq_code, spec$cl_code)
    max_records <- GAW_DATA_MAX_RECORDS; source <- GAW_SOURCE_API
    headers <- list(`Ocp-Apim-Subscription-Key` = api_key)
  } else {
    endpoint <- sprintf("%s/public/v1/preview/%s/%s/%s", GAW_BASE, spec$type_code, spec$freq_code, spec$cl_code)
    max_records <- GAW_PREVIEW_MAX_RECORDS; source <- GAW_SOURCE_PREVIEW
    headers <- list()
  }
  params <- gaw_spec_params(spec, max_records)
  request_url <- gaw_build_url(endpoint, params)  # キーを含まない

  resp <- NULL
  for (attempt in 0:retries) {
    resp <- tryCatch(http_get(endpoint, params, headers), error = function(e) e)
    if (inherits(resp, "error")) {
      if (attempt == retries) stop(paste("Comtrade に接続できませんでした:", conditionMessage(resp)), call. = FALSE)
      wait(2^attempt); next
    }
    if (resp$status %in% c(429, 500, 502, 503, 504) && attempt < retries) { wait(2^attempt); next }
    break
  }
  retrieved_at <- clock()
  if (resp$status != 200) {
    hint <- switch(as.character(resp$status), "401" = "APIキーが無効です",
                   "403" = "アクセスが拒否されました（キーまたは利用枠）",
                   "429" = "利用回数の上限に達しました。時間をおいて再実行してください", "")
    stop(trimws(sprintf("HTTP %d %s %s", resp$status, hint, substr(gaw_raw_to_text(resp$body), 1, 300))),
         call. = FALSE)
  }
  data <- gaw_parse_payload(resp$body)
  fetch_id <- gaw_new_fetch_id(retrieved_at)
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
  raw_path <- file.path(raw_dir, paste0(fetch_id, ".json"))
  writeBin(resp$body, raw_path)
  flows <- gaw_normalize(data)
  rec <- list(fetch_id = fetch_id, source = source, retrieved_at = retrieved_at, endpoint = endpoint,
              request_url = request_url, params = params, http_status = as.integer(resp$status),
              record_count = nrow(data), max_records = max_records,
              truncated_suspected = nrow(data) >= max_records,
              response_sha256 = digest::digest(resp$body, algo = "sha256", serialize = FALSE),
              raw_path = raw_path, app_version = GAW_VERSION, note = NA_character_)
  gaw_save(con, rec, flows)
  rec
}

# Comtrade 公式サイトからダウンロードした CSV を取り込む。取得日時は利用者が指定する。
gaw_import_csv <- function(path, con, raw_dir, retrieved_at, clock = gaw_utc_now) {
  if (!inherits(retrieved_at, "POSIXct")) stop("取得日時は POSIXct（UTC）で指定してください", call. = FALSE)
  body <- readBin(path, "raw", file.info(path)$size)
  df <- utils::read.csv(path, colClasses = "character", na.strings = character(0), check.names = FALSE,
                        fileEncoding = "UTF-8-BOM")
  flows <- gaw_normalize(df)
  fetch_id <- gaw_new_fetch_id(clock())
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
  raw_path <- file.path(raw_dir, paste0(fetch_id, ".csv"))
  writeBin(body, raw_path)
  rec <- list(fetch_id = fetch_id, source = GAW_SOURCE_CSV, retrieved_at = retrieved_at,
              endpoint = "manual_csv", request_url = NA_character_, params = list(file_name = basename(path)),
              http_status = NA_integer_, record_count = nrow(df), max_records = NA_integer_,
              truncated_suspected = NA, response_sha256 = digest::digest(body, algo = "sha256", serialize = FALSE),
              raw_path = raw_path, app_version = GAW_VERSION, note = "取得日時は利用者の申告値")
  gaw_save(con, rec, flows)
  rec
}
