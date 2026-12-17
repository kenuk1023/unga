# Comtrade の応答（JSON / 公式CSV）を内部の列名に統一する。
# 原則: 値が無いものは NA のまま残し、0 で埋めない。

GAW_FIELD_MAP <- c(
  freqcode = "freq_code", classificationcode = "classification", period = "period",
  refyear = "ref_year", refmonth = "ref_month",
  reportercode = "reporter_code", reporteriso = "reporter_iso", reporterdesc = "reporter_desc",
  partnercode = "partner_code", partneriso = "partner_iso", partnerdesc = "partner_desc",
  partner2code = "partner2_code", flowcode = "flow_code", cmdcode = "cmd_code", cmddesc = "cmd_desc",
  customscode = "customs_code", motcode = "mot_code", primaryvalue = "primary_value",
  cifvalue = "cif_value", fobvalue = "fob_value", netwgt = "net_wgt", qty = "qty",
  qtyunitcode = "qty_unit_code", isreported = "is_reported", isaggregate = "is_aggregate"
)

GAW_TRADE_COLUMNS <- c(
  "freq_code", "classification", "period", "ref_year", "ref_month",
  "reporter_code", "reporter_iso", "reporter_desc",
  "partner_code", "partner_iso", "partner_desc",
  "flow_code", "cmd_code", "cmd_desc",
  "primary_value", "cif_value", "fob_value", "net_wgt", "qty", "qty_unit_code",
  "is_reported", "is_aggregate"
)

GAW_NUMERIC <- c("primary_value", "cif_value", "fob_value", "net_wgt", "qty")
GAW_INTS <- c("reporter_code", "partner_code", "partner2_code", "mot_code", "ref_year", "ref_month", "qty_unit_code")
GAW_BOOLS <- c("is_reported", "is_aggregate")
GAW_WORLD_CODE <- 0L
GAW_MISSING_STRINGS <- c("", "NA", "N/A", "null", "None", "nan")

gaw_is_missing_chr <- function(x) is.na(x) | trimws(x) %in% GAW_MISSING_STRINGS

gaw_as_num <- function(x) {
  if (is.numeric(x)) return(as.numeric(x))
  if (is.logical(x)) return(ifelse(is.na(x), NA_real_, as.numeric(x)))
  x <- as.character(x)
  out <- suppressWarnings(as.numeric(gsub(",", "", trimws(x), fixed = TRUE)))
  out[gaw_is_missing_chr(x)] <- NA_real_
  out
}

gaw_as_int <- function(x) as.integer(gaw_as_num(x))

gaw_as_bool <- function(x) {
  if (is.logical(x)) return(x)
  if (is.numeric(x)) return(ifelse(is.na(x), NA, x != 0))
  x <- as.character(x)
  out <- tolower(trimws(x)) %in% c("true", "1", "yes")
  out[gaw_is_missing_chr(x)] <- NA
  out
}

gaw_as_str <- function(x) {
  if (is.numeric(x)) {
    out <- ifelse(is.na(x), NA_character_,
                  ifelse(x == round(x), format(x, scientific = FALSE, trim = TRUE), as.character(x)))
    return(as.character(out))
  }
  x <- trimws(as.character(x))
  x[gaw_is_missing_chr(x)] <- NA_character_
  x
}

# data.frame（JSON を jsonlite で読んだもの、または CSV を文字列で読んだもの）を正規化する
gaw_normalize <- function(raw) {
  raw <- as.data.frame(raw, stringsAsFactors = FALSE, check.names = FALSE)
  n <- nrow(raw)
  keys <- tolower(trimws(names(raw)))
  out <- list()
  for (i in seq_along(keys)) {
    col <- GAW_FIELD_MAP[keys[i]]
    if (is.na(col) || !is.null(out[[col]])) next
    v <- raw[[i]]
    out[[col]] <- if (col %in% GAW_NUMERIC) gaw_as_num(v)
      else if (col %in% GAW_INTS) gaw_as_int(v)
      else if (col %in% GAW_BOOLS) gaw_as_bool(v)
      else gaw_as_str(v)
  }
  get <- function(col, empty) if (is.null(out[[col]])) rep(empty, n) else out[[col]]
  # 二次相手国・税関手続・輸送手段の内訳行を除外し、合計行だけを残す（二重計上防止）
  p2 <- get("partner2_code", NA_integer_)
  mot <- get("mot_code", NA_integer_)
  cus <- get("customs_code", NA_character_)
  keep <- (is.na(p2) | p2 == 0L) & (is.na(mot) | mot == 0L) & (is.na(cus) | cus == "C00")

  empty_of <- function(col) {
    if (col %in% GAW_NUMERIC) NA_real_ else if (col %in% GAW_INTS) NA_integer_
    else if (col %in% GAW_BOOLS) NA else NA_character_
  }
  df <- data.frame(row.names = seq_len(sum(keep)))
  for (col in GAW_TRADE_COLUMNS) df[[col]] <- get(col, empty_of(col))[keep]
  rownames(df) <- NULL
  if (nrow(df) > 0) {
    yr <- suppressWarnings(as.integer(substr(df$period, 1, 4)))
    df$ref_year[is.na(df$ref_year)] <- yr[is.na(df$ref_year)]
    df$flow_code <- toupper(df$flow_code)
  }
  required <- c("period", "reporter_code", "partner_code", "flow_code", "cmd_code")
  bad <- Reduce(`|`, lapply(required, function(c) is.na(df[[c]])), rep(FALSE, nrow(df)))
  if (any(bad)) {
    stop(sprintf("必須項目（%s）が欠けた行が %d 行あります", paste(required, collapse = ", "), sum(bad)),
         call. = FALSE)
  }
  df
}
