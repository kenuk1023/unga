# 貿易ネットワーク（輸入報告から 供給国→輸入国 の辺を作る。決定的な円形レイアウト）。

gaw_build_edges <- function(df, period, cmd_code, top_n = 60) {
  d <- df[as.character(df$period) == as.character(period) & df$cmd_code == cmd_code &
            df$flow_code == "M" & df$partner_code != GAW_WORLD_CODE & !is.na(df$primary_value), , drop = FALSE]
  d <- d[d$primary_value > 0, , drop = FALSE]
  pick <- function(a, b, c) ifelse(!is.na(a), a, ifelse(!is.na(b), b, as.character(c)))
  e <- data.frame(source_code = as.integer(d$partner_code),
                  source_label = pick(d$partner_iso, d$partner_desc, d$partner_code),
                  target_code = as.integer(d$reporter_code),
                  target_label = pick(d$reporter_iso, d$reporter_desc, d$reporter_code),
                  value = as.numeric(d$primary_value), stringsAsFactors = FALSE)
  e <- e[order(-e$value, e$source_code, e$target_code, method = "radix"), , drop = FALSE]
  e <- utils::head(e, top_n)
  rownames(e) <- NULL
  e
}

gaw_layout <- function(edges) {
  codes <- c(edges$source_code, edges$target_code)
  labels <- c(edges$source_label, edges$target_label)
  first <- !duplicated(codes)
  lab <- stats::setNames(labels[first], codes[first])
  thr <- stats::setNames(rep(0, length(lab)), names(lab))
  for (i in seq_len(nrow(edges))) {
    s <- as.character(edges$source_code[i]); t <- as.character(edges$target_code[i])
    thr[s] <- thr[s] + edges$value[i]; thr[t] <- thr[t] + edges$value[i]
  }
  codes_u <- as.integer(names(lab))
  ord <- order(-thr, codes_u, method = "radix")
  n <- max(length(ord), 1)
  a <- 2 * pi * (seq_along(ord) - 1) / n
  data.frame(code = codes_u[ord], label = unname(lab[ord]), x = cos(a), y = sin(a),
             throughput = unname(thr[ord]), stringsAsFactors = FALSE)
}

gaw_network_figure <- function(edges, title = "") {
  p <- plotly::plot_ly()
  if (!nrow(edges)) {
    return(plotly::layout(plotly::plot_ly(), title = paste0(title, "（表示できる取引がありません）")))
  }
  nodes <- gaw_layout(edges)
  pos <- function(code) nodes[nodes$code == code, ]
  vmax <- max(edges$value)
  for (i in seq_len(nrow(edges))) {
    s <- pos(edges$source_code[i]); t <- pos(edges$target_code[i])
    p <- plotly::add_trace(p, x = c(s$x, t$x), y = c(s$y, t$y), type = "scatter", mode = "lines",
                           line = list(width = 0.5 + 7.5 * edges$value[i] / vmax, color = "rgba(70,100,160,0.45)"),
                           hoverinfo = "text", showlegend = FALSE,
                           text = sprintf("%s → %s: %s USD", edges$source_label[i], edges$target_label[i],
                                          format(round(edges$value[i]), big.mark = ",", scientific = FALSE)))
  }
  p <- plotly::add_trace(p, data = nodes, x = ~x, y = ~y, type = "scatter", mode = "markers+text",
                         text = ~label, textposition = "top center", showlegend = FALSE,
                         marker = list(size = 8 + 22 * nodes$throughput / max(nodes$throughput), color = "#1f4e79"),
                         hovertext = sprintf("%s: %s USD", nodes$label,
                                             format(round(nodes$throughput), big.mark = ",", scientific = FALSE)),
                         hoverinfo = "text")
  plotly::layout(p, title = title, xaxis = list(visible = FALSE),
                 yaxis = list(visible = FALSE, scaleanchor = "x"), plot_bgcolor = "white")
}
