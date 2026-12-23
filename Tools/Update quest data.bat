@echo off
title Holy Priest Planner - update quest data
cd /d "%~dp0"
python -I download_update.py
echo.
pause
