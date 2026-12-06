@echo off
setlocal
set "GODOT_CONSOLE=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT_CONSOLE%" (
  echo Godot console executable not found: %GODOT_CONSOLE%
  exit /b 1
)

echo === [1/3] Core Rules Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_ad_rules.gd"
if errorlevel 1 exit /b 1

echo.
echo === [2/3] Phase 1 Architecture Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_phase1_architecture.gd"
if errorlevel 1 exit /b 1

echo.
echo === [3/3] Phase 2 AIPlayer Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_ai_player.gd"
if errorlevel 1 exit /b 1

echo.
echo ALL GODOT HEADLESS TESTS PASSED.
endlocal
