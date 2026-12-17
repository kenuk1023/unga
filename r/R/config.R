GAW_VERSION <- "0.1.0-r"

# データ保存先: 環境変数 GAW_DATA_DIR、無ければ <プロジェクト>/data（Python版と共通）
gaw_settings <- function(root) {
  env_file <- file.path(root, ".env")
  if (file.exists(env_file)) readRenviron(env_file)
  data_dir <- trimws(Sys.getenv("GAW_DATA_DIR", ""))
  if (!nzchar(data_dir)) data_dir <- file.path(root, "data")
  key <- trimws(Sys.getenv("COMTRADE_API_KEY", ""))
  list(data_dir = data_dir, db_path = file.path(data_dir, "gaw.duckdb"),
       raw_dir = file.path(data_dir, "raw"), ref_dir = file.path(data_dir, "reference"),
       api_key = if (nzchar(key)) key else NULL)
}
