# DuckDB による保存。Python 版と同じスキーマ（同じ data/gaw.duckdb を共有可能）。
# 取得履歴は削除せず保持し、最新版は v_trade_latest ビューで参照する。

GAW_SCHEMA <- c(
"CREATE TABLE IF NOT EXISTS fetch_log (
    fetch_id VARCHAR PRIMARY KEY, source VARCHAR NOT NULL, endpoint VARCHAR, request_url VARCHAR,
    params_json VARCHAR, retrieved_at TIMESTAMPTZ NOT NULL, http_status INTEGER, record_count INTEGER,
    max_records INTEGER, truncated_suspected BOOLEAN, response_sha256 VARCHAR, raw_path VARCHAR,
    app_version VARCHAR, note VARCHAR)",
"CREATE TABLE IF NOT EXISTS trade_flows (
    fetch_id VARCHAR NOT NULL, source VARCHAR NOT NULL, retrieved_at TIMESTAMPTZ NOT NULL,
    freq_code VARCHAR, classification VARCHAR, period VARCHAR NOT NULL, ref_year INTEGER, ref_month INTEGER,
    reporter_code INTEGER NOT NULL, reporter_iso VARCHAR, reporter_desc VARCHAR,
    partner_code INTEGER NOT NULL, partner_iso VARCHAR, partner_desc VARCHAR,
    flow_code VARCHAR NOT NULL, cmd_code VARCHAR NOT NULL, cmd_desc VARCHAR,
    primary_value DOUBLE, cif_value DOUBLE, fob_value DOUBLE, net_wgt DOUBLE, qty DOUBLE,
    qty_unit_code INTEGER, is_reported BOOLEAN, is_aggregate BOOLEAN)",
"CREATE OR REPLACE VIEW v_trade_latest AS
SELECT * EXCLUDE (rn) FROM (
    SELECT t.*, ROW_NUMBER() OVER (
        PARTITION BY freq_code, classification, period, reporter_code, partner_code, flow_code, cmd_code
        ORDER BY retrieved_at DESC, fetch_id DESC) AS rn
    FROM trade_flows t
) WHERE rn = 1"
)

gaw_store_open <- function(db_path = ":memory:") {
  if (db_path != ":memory:") dir.create(dirname(db_path), recursive = TRUE, showWarnings = FALSE)
  # shared_home = FALSE: 拡張機能の保存先に関する案内表示を抑止（引数のない古い版でも動くよう確認）
  drv <- if ("shared_home" %in% names(formals(duckdb::duckdb))) duckdb::duckdb(shared_home = FALSE) else duckdb::duckdb()
  con <- DBI::dbConnect(drv, dbdir = db_path)
  # R 版 duckdb は ICU 拡張を同梱しないため TimeZone 設定は行わない（TIMESTAMPTZ は UTC で保持される）
  for (s in GAW_SCHEMA) DBI::dbExecute(con, s)
  con
}

gaw_store_close <- function(con) DBI::dbDisconnect(con, shutdown = TRUE)

# rec: list(fetch_id, source, retrieved_at(POSIXct UTC), endpoint, request_url, params, http_status,
#           record_count, max_records, truncated_suspected, response_sha256, raw_path, app_version, note)
gaw_save <- function(con, rec, flows) {
  if (is.null(rec$source) || !nzchar(rec$source)) stop("source（出典）は必須です", call. = FALSE)
  if (!inherits(rec$retrieved_at, "POSIXct")) stop("retrieved_at は POSIXct（UTC）で指定してください", call. = FALSE)
  na_if_null <- function(x, na) if (is.null(x)) na else x
  df <- flows
  for (col in GAW_TRADE_COLUMNS) if (!col %in% names(df)) df[[col]] <- NA
  df <- df[, GAW_TRADE_COLUMNS, drop = FALSE]
  df <- cbind(data.frame(fetch_id = rep(rec$fetch_id, nrow(df)), source = rep(rec$source, nrow(df)),
                         stringsAsFactors = FALSE),
              retrieved_at = rep(rec$retrieved_at, nrow(df)), df)
  DBI::dbWithTransaction(con, {
    DBI::dbExecute(con, "INSERT INTO fetch_log VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)", params = list(
      rec$fetch_id, rec$source, na_if_null(rec$endpoint, NA_character_),
      na_if_null(rec$request_url, NA_character_),
      as.character(jsonlite::toJSON(na_if_null(rec$params, list()), auto_unbox = TRUE)),
      rec$retrieved_at, na_if_null(rec$http_status, NA_integer_), na_if_null(rec$record_count, NA_integer_),
      na_if_null(rec$max_records, NA_integer_), na_if_null(rec$truncated_suspected, NA),
      na_if_null(rec$response_sha256, NA_character_), na_if_null(rec$raw_path, NA_character_),
      na_if_null(rec$app_version, NA_character_), na_if_null(rec$note, NA_character_)))
    if (nrow(df) > 0) DBI::dbAppendTable(con, "trade_flows", df)
  })
  invisible(nrow(df))
}

gaw_fetch_log <- function(con) {
  DBI::dbGetQuery(con, "SELECT * FROM fetch_log ORDER BY retrieved_at DESC, fetch_id")
}

# 条件に合う明細を返す。fetch_ids を指定すると、その取得分だけで再計算できる（再現用）。
gaw_query <- function(con, reporter_code = NULL, cmd_code = NULL, flow_code = NULL, periods = NULL,
                      freq_code = NULL, partner_code = NULL, fetch_ids = NULL) {
  params <- list()
  if (length(fetch_ids)) {
    base <- sprintf("(SELECT * FROM trade_flows WHERE fetch_id IN (%s))",
                    paste(rep("?", length(fetch_ids)), collapse = ","))
    params <- c(params, as.list(as.character(fetch_ids)))
  } else {
    base <- "v_trade_latest"
  }
  where <- character(0)
  conds <- list(reporter_code = reporter_code, cmd_code = cmd_code, flow_code = flow_code,
                freq_code = freq_code, partner_code = partner_code)
  for (nm in names(conds)) {
    v <- conds[[nm]]
    if (!is.null(v)) {
      where <- c(where, sprintf("%s = ?", nm))
      params <- c(params, list(if (nm %in% c("reporter_code", "partner_code")) as.integer(v) else as.character(v)))
    }
  }
  if (length(periods)) {
    where <- c(where, sprintf("period IN (%s)", paste(rep("?", length(periods)), collapse = ",")))
    params <- c(params, as.list(as.character(periods)))
  }
  sql <- paste("SELECT * FROM", base)
  if (length(where)) sql <- paste(sql, "WHERE", paste(where, collapse = " AND "))
  sql <- paste(sql, "ORDER BY period, reporter_code, flow_code, cmd_code, partner_code, fetch_id")
  if (length(params)) DBI::dbGetQuery(con, sql, params = params) else DBI::dbGetQuery(con, sql)
}

# 画面の選択肢用
gaw_options <- function(con) {
  DBI::dbGetQuery(con, "SELECT reporter_code, MIN(reporter_desc) AS reporter_desc, cmd_code,
                          MIN(cmd_desc) AS cmd_desc, flow_code, freq_code, period, COUNT(*) AS n_rows
                        FROM v_trade_latest GROUP BY ALL
                        ORDER BY reporter_code, cmd_code, flow_code, period")
}
