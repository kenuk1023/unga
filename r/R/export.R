# CSVエクスポート。出典・取得日・計算条件・結果ハッシュを先頭の # 行に記載する。
# - 欠損は "NA"、ゼロは "0" と書き分ける。
# - Windows の Excel で文字化けしないよう UTF-8（BOM付き）で出力する。
# - R での読み戻し: read.csv(path, comment.char = "#", na.strings = "NA", fileEncoding = "UTF-8-BOM")

GAW_NA_REP <- "NA"

gaw_body_csv <- function(df) {
  d <- df
  for (nm in names(d)) if (inherits(d[[nm]], "POSIXct")) d[[nm]] <- format(d[[nm]], "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  con <- textConnection("out", "w", local = TRUE)
  on.exit(close(con))
  utils::write.csv(d, con, row.names = FALSE, na = GAW_NA_REP, fileEncoding = "")
  paste0(paste(out, collapse = "\n"), "\n")
}

gaw_result_hash <- function(df) digest::digest(enc2utf8(gaw_body_csv(df)), algo = "sha256", serialize = FALSE)

gaw_provenance_of <- function(df) {
  out <- list()
  if ("source" %in% names(df)) out$sources <- sort(unique(as.character(stats::na.omit(df$source))))
  if ("fetch_id" %in% names(df)) out$fetch_ids <- sort(unique(as.character(stats::na.omit(df$fetch_id))))
  if ("retrieved_at" %in% names(df) && any(!is.na(df$retrieved_at))) {
    ts <- df$retrieved_at[!is.na(df$retrieved_at)]
    out$retrieved_at_min <- format(min(ts), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    out$retrieved_at_max <- format(max(ts), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  }
  out
}

gaw_csv_text <- function(df, meta, exported_at = gaw_utc_now()) {
  if (!length(meta$sources) && !"source" %in% names(df)) stop("出典（sources）が無いデータは出力できません", call. = FALSE)
  m <- meta
  if (is.null(m$exported_at)) m$exported_at <- format(exported_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  m$app <- paste("Geopolitical Analysis Workbench (R)", GAW_VERSION)
  m$missing_value_marker <- GAW_NA_REP
  m$result_sha256 <- gaw_result_hash(df)
  header <- paste0(vapply(names(m), function(k) {
    sprintf("# %s: %s", k, as.character(jsonlite::toJSON(m[[k]], auto_unbox = TRUE, digits = NA, na = "null")))
  }, ""), collapse = "\n")
  paste0("\ufeff", header, "\n", gaw_body_csv(df))
}

gaw_write_csv <- function(df, meta, path, ...) {
  con <- file(path, open = "wb")
  on.exit(close(con))
  writeBin(charToRaw(enc2utf8(gaw_csv_text(df, meta, ...))), con)
  invisible(path)
}
