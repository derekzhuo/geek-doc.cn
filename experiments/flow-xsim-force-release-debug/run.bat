@echo off
setlocal
if not defined XILINX_VIVADO set XILINX_VIVADO=D:\Xilinx\Vivado\2017.4
set XVLOG=%XILINX_VIVADO%\bin\xvlog.bat
set XELAB=%XILINX_VIVADO%\bin\xelab.bat
set XSIM=%XILINX_VIVADO%\bin\xsim.bat

call "%XVLOG%" force_demo.v tb_force_demo.v tb_hdl_compare.v
if errorlevel 1 exit /b 1
call "%XELAB%" -debug typical tb_force_demo -s ef011_snap
if errorlevel 1 exit /b 1
call "%XELAB%" -debug typical tb_hdl_compare -s hdl_compare_snap
if errorlevel 1 exit /b 1

call "%XSIM%" ef011_snap -tclbatch tcl-force-unsupported.tcl > unsupported.log 2>&1
type unsupported.log
call "%XSIM%" ef011_snap -tclbatch baseline.tcl > baseline.log 2>&1
type baseline.log
call "%XSIM%" ef011_snap -tclbatch wire.tcl > wire.log 2>&1
type wire.log
call "%XSIM%" ef011_snap -tclbatch wire-release-high.tcl > wire-release-high.log 2>&1
type wire-release-high.log
call "%XSIM%" ef011_snap -tclbatch reg-old1.tcl > reg-old1.log 2>&1
type reg-old1.log
call "%XSIM%" ef011_snap -tclbatch reg.tcl > reg.log 2>&1
type reg.log
call "%XSIM%" ef011_snap -tclbatch reg-before.tcl > reg-before.log 2>&1
type reg-before.log
call "%XSIM%" hdl_compare_snap -tclbatch run-hdl-compare.tcl > hdl-compare.log 2>&1
type hdl-compare.log
exit /b 0
