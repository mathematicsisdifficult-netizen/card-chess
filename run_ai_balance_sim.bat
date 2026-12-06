@echo off
setlocal
set "GODOT_CONSOLE=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT_CONSOLE%" (
  echo Godot console executable not found: %GODOT_CONSOLE%
  exit /b 1
)

"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/sim_ai_balance.gd" -- %*
endlocal
