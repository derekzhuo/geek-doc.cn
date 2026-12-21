@echo off
setlocal
cd /d "%~dp0kicad"
if not defined KICAD_BIN set "KICAD_BIN=%LOCALAPPDATA%\Programs\KiCad\10.0\bin"
if not defined KICAD_SYMBOL_DIR set "KICAD_SYMBOL_DIR=%KICAD_BIN%\..\share\kicad\symbols"
set "CIRCUIT_FILE=circuits\ht7333.json"
set "OUTPUT_FILE=ht7333.kicad_sch"

node generate.mjs
if errorlevel 1 exit /b 1
"%KICAD_BIN%\kicad-cli.exe" sch upgrade --force ht7333.kicad_sch
if errorlevel 1 exit /b 2
if not exist svg mkdir svg
"%KICAD_BIN%\kicad-cli.exe" sch export svg --output svg ht7333.kicad_sch
if errorlevel 1 exit /b 3
"%KICAD_BIN%\kicad-cli.exe" sch erc --output "..\results\kicad-erc.rpt" --severity-all ht7333.kicad_sch
if errorlevel 1 exit /b 4
type "..\results\kicad-erc.rpt"
