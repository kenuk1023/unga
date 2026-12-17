# 初回セットアップ: 必要なパッケージをインストールします。
# RStudio でこのファイルを開き、右上の「Source」を押してください。
pkgs <- c("shiny", "DBI", "duckdb", "httr2", "jsonlite", "plotly", "DT", "digest", "testthat")
missing <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) {
  message("インストールします: ", paste(missing, collapse = ", "))
  install.packages(missing, repos = "https://cloud.r-project.org")
}
env_example <- file.path("..", ".env.example"); env_file <- file.path("..", ".env")
if (!file.exists(env_file) && file.exists(env_example)) file.copy(env_example, env_file)
message("セットアップが完了しました。app.R を開いて「Run App」を押してください。")
