@echo off
REM ==========================================================================
REM  Starts the IT Service Desk Streamlit app. Double-click it or run run_ui.bat
REM
REM  First run:  creates .venv and installs requirements.txt
REM  No ui_config.json yet:  creates it with fetch_ui_config.py
REM                          (needs your AWS login: aws configure / aws sso login)
REM  Then opens http://localhost:8501
REM ==========================================================================
setlocal
cd /d "%~dp0"

REM --- 1. Python virtual environment (only the first time) -------------------
if not exist ".venv\Scripts\python.exe" (
    echo Creating virtual environment .venv ...
    python -m venv .venv || goto :error
    echo Installing requirements ...
    ".venv\Scripts\python.exe" -m pip install --upgrade pip --quiet
    ".venv\Scripts\python.exe" -m pip install -r requirements.txt || goto :error
)

REM --- 2. App settings (only if missing) --------------------------------------
if not exist "ui_config.json" (
    echo ui_config.json not found - reading the deployed settings from AWS ...
    ".venv\Scripts\python.exe" fetch_ui_config.py || goto :error
)

REM --- 3. Start the app -------------------------------------------------------
echo Starting the app at http://localhost:8501  (press Ctrl+C to stop)
".venv\Scripts\python.exe" -m streamlit run streamlit_ui.py
goto :eof

:error
echo.
echo Something went wrong - see the message above.
echo  - "python" not found: install Python 3.13 and tick "Add python.exe to PATH".
echo  - ui_config.json: deploy first (GitHub Actions, action apply) and log in to AWS.
pause
exit /b 1
