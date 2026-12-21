@echo off
setlocal
cd /d "%~dp0ltspice"
if not defined LTSPICE_EXE set "LTSPICE_EXE=%LOCALAPPDATA%\Programs\ADI\LTspice\LTspice.exe"
for %%F in (ht7333_iq_sweep.cir ht7333_iq_voltage.cir ht7333_dropout_sweep.cir) do (
  "%LTSPICE_EXE%" -b %%F
  if errorlevel 1 exit /b 1
)
echo HT7333 LTspice simulations finished. Logs are beside the .cir files.
