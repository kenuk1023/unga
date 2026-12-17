# 自動テストを実行します（RStudio で開いて「Source」）。外部への通信は行いません。
testthat::test_dir("tests/testthat", reporter = "summary", stop_on_failure = TRUE)
