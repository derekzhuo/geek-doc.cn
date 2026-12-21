@echo off
cd /d "%~dp0"
set KICAD_BIN=%LOCALAPPDATA%\Programs\KiCad\10.0\bin
if not exist results mkdir results
echo # kicad-cli sch upgrade --force xl6009.kicad_sch
"%KICAD_BIN%\kicad-cli.exe" sch upgrade --force xl6009.kicad_sch
if errorlevel 1 exit /b 2
echo # kicad-cli sch export svg --output results xl6009.kicad_sch
"%KICAD_BIN%\kicad-cli.exe" sch export svg --output results xl6009.kicad_sch
if errorlevel 1 exit /b 3
echo # kicad-cli sch erc --severity-all xl6009.kicad_sch
"%KICAD_BIN%\kicad-cli.exe" sch erc --output results\xl6009.rpt --severity-all xl6009.kicad_sch
if errorlevel 1 exit /b 4
type results\xl6009.rpt
echo KICAD_XL6009_JOB_DONE
