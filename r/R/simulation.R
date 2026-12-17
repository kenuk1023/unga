# 供給途絶シミュレーション（仮定に基づく機械的な試算であり、予測ではない）。

# shares: gaw_supplier_shares()$table
# disrupted: 途絶する相手国コード
# disruption_rate: 途絶率 0〜1
# redirect_ratio: 代替国が（対象国以外への）輸出のうち振り向けられる割合 0〜1（仮定）
# exporter_world_exports: 名前付き数値ベクトル（名前=相手国コード、値=当該品目の世界向け輸出額。NA=不明）
gaw_simulate_disruption <- function(shares, disrupted, disruption_rate, redirect_ratio,
                                    exporter_world_exports = numeric(0)) {
  if (disruption_rate < 0 || disruption_rate > 1 || redirect_ratio < 0 || redirect_ratio > 1) {
    stop("途絶率・振替率は0〜1で指定してください", call. = FALSE)
  }
  if (!length(disrupted)) stop("途絶する国を1つ以上選んでください", call. = FALSE)
  t <- shares[!is.na(shares$value), , drop = FALSE]
  baseline <- sum(t$value)
  if (!nrow(t) || baseline <= 0) stop("途絶前の輸入額が0またはデータがないため試算できません", call. = FALSE)
  t$disrupted <- t$partner_code %in% as.integer(disrupted)
  t$lost <- ifelse(t$disrupted, t$value * disruption_rate, 0)
  shortfall <- sum(t$lost)

  alt <- !t$disrupted
  x <- exporter_world_exports[as.character(t$partner_code)]
  names(x) <- NULL
  capacity <- ifelse(alt & !is.na(x), redirect_ratio * pmax(x - t$value, 0), NA_real_)
  t$capacity <- ifelse(alt, capacity, NA_real_)
  unknown <- sum(alt & is.na(x))
  substitutable <- sum(t$capacity, na.rm = TRUE)
  covered <- min(shortfall, substitutable)
  # 代替分は能力に比例して配分（決定的）
  t$added <- ifelse(alt, ifelse(!is.na(t$capacity) & substitutable > 0, t$capacity / substitutable * covered, 0),
                    NA_real_)
  t$value_after <- t$value - t$lost + ifelse(is.na(t$added), 0, t$added)

  detail <- t[order(-t$value, t$partner_code, method = "radix"),
              c("partner_code", "partner_label", "value", "disrupted", "lost", "capacity", "added", "value_after")]
  rownames(detail) <- NULL
  gap <- shortfall - covered
  result <- list(baseline_total = baseline, shortfall = shortfall, shortfall_share = shortfall / baseline,
                 substitutable = substitutable, covered = covered, residual_gap = gap,
                 residual_gap_share = gap / baseline, n_alternatives = sum(alt),
                 n_alternatives_unknown = unknown, hhi_before = gaw_hhi_from_values(t$value),
                 hhi_after = gaw_hhi_from_values(t$value_after),
                 disruption_rate = disruption_rate, redirect_ratio = redirect_ratio)
  list(result = result, detail = detail)
}
