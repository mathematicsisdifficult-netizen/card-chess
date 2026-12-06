@echo off
setlocal
set "GODOT_CONSOLE=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT_CONSOLE%" (
  echo Godot console executable not found: %GODOT_CONSOLE%
  exit /b 1
)

echo === [1/4] Core Rules Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_ad_rules.gd"
if errorlevel 1 exit /b 1

echo.
echo === [2/4] Phase 1 Architecture Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_phase1_architecture.gd"
if errorlevel 1 exit /b 1

echo.
echo === [3/4] Phase 2 AIPlayer Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_ai_player.gd"
if errorlevel 1 exit /b 1

echo.
echo === [4/4] Phase 3 UX/Modes/Tutorial Tests ===
"%GODOT_CONSOLE%" --headless --path "%~dp0godot" --script "res://scripts/tests/test_phase3_ux.gd"
if errorlevel 1 exit /b 1

echo.
echo ALL GODOT HEADLESS TESTS PASSED.
endlocal
