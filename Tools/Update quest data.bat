@echo off
title Holy Priest Planner - update quest data
cd /d "%~dp0"
python -I update_quest_data.py %*
echo.
pause
