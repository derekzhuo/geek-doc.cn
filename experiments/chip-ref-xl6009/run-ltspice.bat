@echo off
cd /d "%~dp0"
set LTS=%LOCALAPPDATA%\Programs\ADI\LTspice\LTspice.exe
echo # command: LTspice.exe -b xl6009_ripple.cir
"%LTS%" -b xl6009_ripple.cir
if errorlevel 1 exit /b 1
echo # command: LTspice.exe -b xl6009_duty_sweep.cir
"%LTS%" -b xl6009_duty_sweep.cir
if errorlevel 1 exit /b 1
echo # command: LTspice.exe -b xl6009_load_sweep.cir
"%LTS%" -b xl6009_load_sweep.cir
if errorlevel 1 exit /b 1
echo # command: LTspice.exe -b xl6009_cout_sweep.cir
"%LTS%" -b xl6009_cout_sweep.cir
if errorlevel 1 exit /b 1
