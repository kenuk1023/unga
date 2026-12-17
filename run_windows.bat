@echo off
chcp 65001 > nul
cd /d %~dp0
if not exist .venv (echo 先に setup_windows.bat を実行してください。& pause & exit /b 1)
call .venv\Scripts\activate.bat
streamlit run app\streamlit_app.py
pause
