# Geopolitical Analysis Workbench（R / Shiny 版）
# RStudio でこのファイルを開き、右上の「Run App」を押すと起動します。
# （Shiny はこのファイルのあるフォルダを作業フォルダにして起動します）
for (f in sort(list.files("R", pattern = "\\.R$", full.names = TRUE))) source(f, encoding = "UTF-8")
settings <- gaw_settings(root = normalizePath("..", mustWork = FALSE))
shiny::shinyApp(ui = gaw_ui(), server = gaw_server_factory(settings))
