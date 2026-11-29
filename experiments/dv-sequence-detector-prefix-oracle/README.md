# 1101序列检测器：独立字符串后缀参考模型

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-sequence-detector-prefix-oracle.html

这个实验比较两种验证写法：RTL testbench只驱动输入并记录可观察输出，Python参考模型只根据复位后的比特字符串是否以`1101`结尾生成期望。参考模型不读取DUT内部状态，也不实现另一份状态转移表。

## 文件

- `sequence_detector_1101.sv`：重叠检测`1101`的Mealy型四态FSM，`BUG_S11_ZERO_FALLBACK`可注入`11`后收到`0`时错误回到`S0`的故障。
- `tb_sequence_detector_1101.sv`：读取复位与输入比特，在每个上升沿更新后1 ns记录`TRACE`；不计算期望。
- `gen_stimulus.py`：17拍定向边界加80拍固定种子随机流，共97拍。
- `check_trace.py`：逐拍重放字符串历史，使用`history.endswith("1101")`生成期望并比较。
- `run.sh`：运行正常与故障实验，核验退出状态、完整汇总和固定诊断。
- `logs/`：本次运行的原始trace、参考模型输出和完整运行记录。

## 环境与运行

需要Python 3和Icarus Verilog。本次使用Python 3.15.2、Icarus Verilog 13.0 stable，在x86_64 Mac / macOS 26.5.2上运行。

```bash
cd experiments/dv-sequence-detector-prefix-oracle
make run
```

脚本自动创建`build/`和`logs/`，结束后删除编译目录。正常结果为97拍、90个有效输入、7个复位拍、9次期望命中、9次实际命中、0个差异。故障版使用完全相同的激励，9次应命中全部丢失，Python检查器返回1；外层脚本只有确认该退出状态并逐行匹配三个定向失配、完整`SUMMARY`和`RESULT FAIL`后才输出`RUN_PASS`。

单独查看故障检查器的非零退出：

```bash
mkdir -p build
python3 gen_stimulus.py build/stimulus.txt
iverilog -g2012 -Wall -DBUG_S11_ZERO_FALLBACK -s tb_sequence_detector_1101 \
  -o build/fault.vvp sequence_detector_1101.sv tb_sequence_detector_1101.sv
vvp build/fault.vvp +STIM=build/stimulus.txt > build/fault-trace.log
python3 check_trace.py build/fault-trace.log
```

最后一条命令预期返回1。前17拍覆盖复位期输入不进入历史、释放后的前导零、最短`1101`、`1101101`重叠命中、复位截断历史，以及复位后重新积累最短序列。第34、35、67拍在随机段再次清零历史。

## 本次结果

```text
SUMMARY steps=97 accepted=90 resets=7 expected_hits=9 actual_hits=9 mismatches=0
RESULT PASS steps=97 mismatches=0
SUMMARY steps=97 accepted=90 resets=7 expected_hits=9 actual_hits=0 mismatches=9
RESULT FAIL steps=97 mismatches=9
RUN_PASS normal_steps=97 seed=1101 fault_checker_status=1
```

详细逐拍记录见`logs/normal-trace.log`、`logs/normal-check.log`、`logs/fault-trace.log`和`logs/fault-check.log`，完整命令输出见`logs/run.log`。
