# FSM 规格到回归的可机检追踪

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-spec-to-regression-trace.html （上线后生效）

这个最小实验把四条控制器规格映射到四个 pytest 参数和四个 cocotb 用例，并通过 `done` 单拍脉冲的故障注入演示失败定位与恢复复测。`results/` 保存基线、故障和恢复三次运行的 pytest JUnit XML、十二份逐条 cocotb XML、原始退出码及完整 `run1.log`。

## 环境与运行

需要 Python 3.13 或 cocotb 2.1.0 支持的其他 Python 版本，以及 Icarus Verilog。依赖版本见 `requirements.txt`。

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
chmod +x run_all.sh
./run_all.sh
```

脚本依次运行正常版本、定义 `BREAK_DONE_PULSE=1` 的故障版本、撤销该定义后的恢复版本。预期退出码依次为 0、1、0；故障阶段只允许 `REQ-DONE-003` 失败。`verify_results.py` 独立解析规格、Python AST、两层 XML 和退出码文件：它逐条核对仿真器实际执行的 cocotb 函数名，检查内外层结果是否一致，拒绝跳过用例，并核对 testsuite 的 tests、skipped、failures、errors 计数。任一条件不符都会以非零状态退出。

`run_all.sh` 随后运行 `selftest_verify_results.py`。自测在临时目录中分别交换两条规格的函数映射、把一个用例改成跳过、伪造跳过计数；三个变异都必须退出 1，并分别给出 `ACTUAL_TEST_MISMATCH`、`PYTEST_SKIPPED_CASE`、`XML_SKIPPED_COUNT_MISMATCH`，否则自测本身非零退出并中止整个脚本。

只想运行正常回归时：

```bash
python3 -m pytest -q test_regression.py
```

默认构建产物写入 `.work/`；可通过 `WORK_ROOT` 指定其他位置。运行会重写 `results/` 中对应报告，需要保留本次原始结果时先复制该目录。

## 文件

- `requirements.json`：条款、接口约定和 cocotb 测试函数映射。
- `request_controller.v`：小型请求控制器及单一输出契约故障开关。
- `test_controller.py`：四个 cocotb 行为检查。
- `test_regression.py`：把每条规格变成独立 pytest 参数，并保存仿真器实际写出的 cocotb XML。
- `run_all.sh`：三阶段复现、原始退出码记录和检查器变异自测。
- `verify_results.py`：独立结果、实际执行函数与追踪完整性检查。
- `selftest_verify_results.py`：验证交换映射、跳过用例和错误计数均被拒绝。
- `results/`：三次运行的 pytest 与 cocotb 原始报告。
