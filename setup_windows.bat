@echo off
chcp 65001 > nul
cd /d %~dp0
echo [1/3] Python の確認...
where py > nul 2>&1 || (echo Python が見つかりません。https://www.python.org からインストールしてください。& pause & exit /b 1)
echo [2/3] 仮想環境の作成...
if not exist .venv py -3 -m venv .venv
echo [3/3] 必要なライブラリのインストール...
call .venv\Scripts\activate.bat
python -m pip install --upgrade pip
python -m pip install -r requirements-dev.txt
if not exist .env copy .env.example .env > nul
echo.
echo セットアップが完了しました。run_windows.bat をダブルクリックして起動してください。
pause
