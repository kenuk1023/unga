# 初回セットアップ: 必要なパッケージをインストールします。
# RStudio でこのファイルを開き、右上の「Source」を押してください。
if (getRversion() < "4.3.0") {
  stop("R のバージョンが古いです（現在 ", getRversion(), "）。\n",
       "https://cran.r-project.org/bin/windows/base/ から最新版の R をインストールし、",
       "RStudio を再起動してから、もう一度この setup.R を Source してください。", call. = FALSE)
}
pkgs <- c("shiny", "DBI", "duckdb", "httr2", "jsonlite", "plotly", "DT", "digest", "testthat")
missing <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) {
  message("インストールします: ", paste(missing, collapse = ", "))
  # Windows では完成品（バイナリ）のみを使う。ソースからのコンパイル（1時間以上かかる）を避けるため。
  type <- if (.Platform$OS.type == "windows") "binary" else getOption("pkgType")
  install.packages(missing, repos = "https://cloud.r-project.org", type = type)
  still <- missing[!vapply(missing, requireNamespace, logical(1), quietly = TRUE)]
  if (length(still)) {
    stop("インストールできなかったパッケージ: ", paste(still, collapse = ", "), "\n",
         "お使いの R の版に対応する完成品が CRAN にない可能性があります。",
         "R を最新版に更新してから、もう一度 Source してください。", call. = FALSE)
  }
}
env_example <- file.path("..", ".env.example"); env_file <- file.path("..", ".env")
if (!file.exists(env_file) && file.exists(env_example)) file.copy(env_example, env_file)
message("セットアップが完了しました。app.R を開いて「Run App」を押してください。")
