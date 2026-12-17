# 輸入依存度と集中度（HHI）の計算。全て副作用のない関数。
# 欠損（NA）はゼロとして扱わず、計算から除外したうえで件数を返す。

GAW_HHI_MODERATE <- 1000  # 米DOJ/FTC 2023 Merger Guidelines の区分（参考値）
GAW_HHI_HIGH <- 1800

gaw_classify_hhi <- function(hhi) {
  if (is.null(hhi) || is.na(hhi)) return(NA_character_)
  if (hhi > GAW_HHI_HIGH) "高集中" else if (hhi >= GAW_HHI_MODERATE) "中程度" else "低集中"
}

gaw_partner_labels <- function(d) {
  desc <- if ("partner_desc" %in% names(d)) d$partner_desc else rep(NA_character_, nrow(d))
  ifelse(is.na(desc), paste("コード", d$partner_code), desc)
}

gaw_hhi_from_values <- function(values) {
  v <- as.numeric(values)
  v <- v[!is.na(v)]
  if (any(v < 0)) stop("負の貿易額は扱えません", call. = FALSE)
  t <- sum(v)
  if (t <= 0) return(NA_real_)
  sum((100 * v / t)^2)
}

# 1つの報告国・品目・流れ・期間について、相手国別シェアと集中度を計算する。
# 戻り値: list(table = data.frame, summary = list)
gaw_supplier_shares <- function(df, period) {
  d <- df[as.character(df$period) == as.character(period), , drop = FALSE]
  for (col in c("reporter_code", "cmd_code", "flow_code")) {
    if (length(unique(d[[col]])) > 1) stop(sprintf("%s が複数含まれています。1つに絞ってください", col), call. = FALSE)
  }
  keys <- d[, c("period", "reporter_code", "flow_code", "cmd_code", "partner_code")]
  if (anyDuplicated(keys)) {
    stop("同じ相手国の行が重複しています。取得IDを1つに絞るか最新版を使ってください", call. = FALSE)
  }
  world <- d[d$partner_code == GAW_WORLD_CODE, , drop = FALSE]
  world_total <- if (nrow(world) && !is.na(world$primary_value[1])) as.numeric(world$primary_value[1]) else NA_real_

  p <- d[d$partner_code != GAW_WORLD_CODE, , drop = FALSE]
  p$value <- as.numeric(p$primary_value)
  missing <- is.na(p$value)
  valued <- p[!missing, , drop = FALSE]
  total <- if (nrow(valued)) sum(valued$value) else NA_real_

  valued$share <- if (!is.na(total) && total > 0) valued$value / total else rep(NA_real_, nrow(valued))
  valued$partner_label <- gaw_partner_labels(valued)
  valued <- valued[order(-valued$value, valued$partner_code, method = "radix"), , drop = FALSE]
  valued$rank <- seq_len(nrow(valued))

  miss <- p[missing, , drop = FALSE]
  miss$share <- rep(NA_real_, nrow(miss))
  miss$partner_label <- gaw_partner_labels(miss)
  miss$rank <- rep(NA_integer_, nrow(miss))
  miss <- miss[order(miss$partner_code, method = "radix"), , drop = FALSE]

  table <- rbind(valued, miss)
  table$status <- ifelse(is.na(table$value), "欠損", ifelse(table$value == 0, "ゼロ", "値あり"))
  keep <- c("rank", "partner_code", "partner_iso", "partner_label", "value", "share", "status",
            "fetch_id", "source", "retrieved_at")
  table <- table[, intersect(keep, names(table)), drop = FALSE]
  rownames(table) <- NULL

  hhi <- cr1 <- cr3 <- NA_real_
  top <- NA_character_
  if (!is.na(total) && total > 0) {
    s <- valued$share
    hhi <- sum((s * 100)^2)
    cr1 <- s[1]
    cr3 <- sum(s[seq_len(min(3, length(s)))])
    top <- valued$partner_label[1]
  }
  coverage <- if (!is.na(total) && !is.na(world_total) && world_total != 0) total / world_total else NA_real_
  summary <- list(period = as.character(period), world_total = world_total, partner_sum = total,
                  n_partners_valued = nrow(valued), n_partners_zero = sum(valued$value == 0),
                  n_partners_missing = sum(missing), coverage = coverage, hhi = hhi,
                  hhi_class = gaw_classify_hhi(hhi), cr1 = cr1, cr3 = cr3, top_partner = top)
  list(table = table, summary = summary)
}

gaw_concentration_over_time <- function(df) {
  periods <- sort(unique(as.character(df$period)))
  rows <- lapply(periods, function(p) as.data.frame(gaw_supplier_shares(df, p)$summary, stringsAsFactors = FALSE))
  if (!length(rows)) return(data.frame())
  do.call(rbind, rows)
}

# (輸入−輸出)/(輸入+輸出)。どちらかが欠損、または両方0なら NA。
gaw_net_import_ratio <- function(imports, exports) {
  if (is.null(imports) || is.null(exports) || is.na(imports) || is.na(exports)) return(NA_real_)
  if (imports + exports == 0) return(NA_real_)
  (imports - exports) / (imports + exports)
}

# 特定の相手国への依存度（シェア）の推移。データの無い期間は NA と「報告なし」。
gaw_partner_dependence <- function(df, partner_code) {
  periods <- sort(unique(as.character(df$period)))
  rows <- lapply(periods, function(p) {
    t <- gaw_supplier_shares(df, p)$table
    r <- t[t$partner_code == partner_code, , drop = FALSE]
    if (!nrow(r)) return(data.frame(period = p, value = NA_real_, share = NA_real_, status = "報告なし"))
    data.frame(period = p, value = r$value[1], share = r$share[1], status = r$status[1])
  })
  do.call(rbind, rows)
}
