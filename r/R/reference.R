# Comtrade 公式の参照リスト（国・地域コード等）の取得とキャッシュ。

GAW_REF_BASE <- "https://comtradeapi.un.org/files/v1/app/reference/"
GAW_REFERENCES <- c(reporters = "Reporters.json", partners = "partnerAreas.json", hs = "HS.json")

gaw_parse_reference <- function(text) {
  payload <- jsonlite::fromJSON(text, simplifyVector = TRUE)
  items <- payload$results
  if (is.null(items) || !is.data.frame(items) || !all(c("id", "text") %in% names(items))) {
    stop("参照リストの形式が想定と異なります（results がありません）", call. = FALSE)
  }
  items <- items[!is.na(items$id) & !is.na(items$text), , drop = FALSE]
  data.frame(code = trimws(as.character(items$id)), label = trimws(as.character(items$text)),
             stringsAsFactors = FALSE)
}

gaw_fetch_reference <- function(kind, cache_dir, http_get = gaw_http_get) {
  name <- GAW_REFERENCES[[kind]]
  resp <- http_get(paste0(GAW_REF_BASE, name))
  if (resp$status != 200) stop(sprintf("参照リストを取得できませんでした（HTTP %d）", resp$status), call. = FALSE)
  df <- gaw_parse_reference(gaw_raw_to_text(resp$body))
  dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
  writeBin(resp$body, file.path(cache_dir, name))
  meta <- list(source = paste0(GAW_REF_BASE, name),
               retrieved_at = format(gaw_utc_now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  writeLines(as.character(jsonlite::toJSON(meta, auto_unbox = TRUE)), file.path(cache_dir, paste0(name, ".meta.json")),
             useBytes = TRUE)
  df
}

gaw_load_cached_reference <- function(kind, cache_dir) {
  name <- GAW_REFERENCES[[kind]]
  p <- file.path(cache_dir, name)
  if (!file.exists(p)) return(NULL)
  df <- gaw_parse_reference(gaw_raw_to_text(readBin(p, "raw", file.info(p)$size)))
  mp <- file.path(cache_dir, paste0(name, ".meta.json"))
  meta <- if (file.exists(mp)) jsonlite::fromJSON(mp) else NULL
  list(data = df, meta = meta)
}
