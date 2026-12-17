# Geopolitical Analysis Workbench（R / Shiny 版）
# RStudio でこのファイルを開き、右上の「Run App」を押すと起動します。
# （Shiny はこのファイルのあるフォルダを作業フォルダにして起動します）
local({
  pkgs <- c("shiny", "DBI", "duckdb", "httr2", "jsonlite", "plotly", "DT", "digest")
  missing <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
  if (length(missing)) {
    stop("必要なパッケージがありません: ", paste(missing, collapse = ", "),
         "\n先に setup.R を開いて「Source」を押してください。", call. = FALSE)
  }
})
for (f in sort(list.files("R", pattern = "\\.R$", full.names = TRUE))) source(f, encoding = "UTF-8")
settings <- gaw_settings(root = normalizePath("..", mustWork = FALSE))
shiny::shinyApp(ui = gaw_ui(), server = gaw_server_factory(settings))
