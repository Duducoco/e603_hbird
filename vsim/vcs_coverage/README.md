# E630 VCS 覆盖率

从 E630 根目录运行。脚本使用 E630（RTL 中命名为 E603）现有的设计、testbench 和 Nuclei 工具链。环境需要 VCS、Python 3.9+ 和 Bash。为 `build` 和 `run` 显式指定同一个构建目录，可以放在 `vsim/run/` 下或 checkout 外。

```sh
build=vsim/run/vcs_coverage
vsim/vcs_coverage/run.sh build "$build"
vsim/vcs_coverage/run.sh run "$build" smoke --keep-vdb
vsim/vcs_coverage/run.sh run "$build" my_asm --asm /path/to/test.S
```

省略 `--asm` 时使用 E630 已有的 `vsim/coverage_smoke.S`。自定义激励用 `--asm FILE.S` 指定，入口为 `_start`，默认链接地址为 `0x60000200`。可以用 `CROSS_COMPILE`、`RISCV_ARCH` 和 `RISCV_ABI` 指定其他工具链前缀及目标选项。每次仿真使用 Nuclei GCC 编译出的 `program.elf`，`TIMEOUT` 以 testbench 的 ns 为单位。通过 UART 正常结束或打印 `TEST_PASS` 才会生成位图。

## 自定义构建和用例目录

```sh
out=vsim/run/out
runner=vsim/vcs_coverage/run.sh
"$runner" build "$out/build"
"$runner" run "$out/build" case0 --asm /path/to/case0.S \
  --out-dir "$out/simulations/case0" --keep-vdb
```

同一次构建复用 `build/` 下的 `simv`、`coverage.vdb` 和 `points.xz`。首个通过的用例用 VCS 的运行时向量绑定实例和静态覆盖点，后续用例按同一顺序导出 `hits.bin`。省略 `--out-dir` 时使用 `<build>/runs/<case>/`。仿真通过且位图导出后才发布用例目录，里面包含编译实际使用的 `program.S`、`program.elf`、`hits.bin` 和日志。若汇编引用其他文件，归档保存主汇编源文件。每次运行使用新的用例名和输出路径，用例名可以包含字母、数字和下划线。失败日志保留在相邻的 `<case>.pending.*` 目录。

默认关闭详细覆盖日志，在位图生成后清理该用例的 VDB 测试数据。`--keep-vdb` 将原生记录保留在构建目录下，供 URG 和逐位校验使用。

## 查看覆盖点和统计

```sh
build=vsim/run/vcs_coverage
hits=$build/runs/smoke/hits.bin
instance=tb_top.u_soc_top.u_subsys_top.u_subsys_main.u_core_rams.u_core.u_dbg_top
python3 vsim/vcs_coverage/index.py subtree-summary "$build/points.xz" "$hits" --instance "$instance"
python3 vsim/vcs_coverage/index.py query "$build/points.xz" "$hits" \
  --instance "$instance" --include-descendants --metric line
python3 vsim/vcs_coverage/index.py vectors "$build/points.xz" "$hits" --module e603_dbg_top --module-union
python3 vsim/vcs_coverage/index.py verify "$build/points.xz" "$hits" "$build/coverage.vdb" smoke
```

统计使用 VCS 的 Line、Branch、Condition、Toggle、FSM 原生二值计数口径。位图格式、模块并集、合并和 CSV 查询复用 `openc910/smart_run/vcs_coverage/`。`query --include-descendants` 纳入根实例及其后代各自的点，保留实例路径、点 ID、命中位、源码位置和描述。Line 描述包含覆盖块内的语句位置。`vectors --module-union` 对同模块、同覆盖形状的实例位图取并集。

E630 的部分 Line 向量含无源码描述的索引空槽，Toggle 原始向量含 VCS 标记排除的节点。位图按原始顺序保留有描述的 Line 块和未排除的 Toggle 节点。查询 CSV 中的 `native_index` 是组内投影后的索引。无法唯一确定实例覆盖形状，或某次运行的向量集合与点表不符时，导出会报错。子树没有某类覆盖点时，该指标的百分比留空。

## 导出 PreCov 运行凭据

```sh
python3 -B vsim/vcs_coverage/export.py "$build/runs/smoke" /path/to/new-export \
  --instance "$instance" --stimulus vsim/coverage_smoke.S \
  --asm-graph /path/to/asm-graph.json --rtl-config /path/to/rtl-config.json
```

使用自定义用例目录时显式传入点表。新版汇编用例默认用目录内归档的汇编，因此可以省略 `--stimulus`。

```sh
python3 -B vsim/vcs_coverage/export.py "$out/simulations/case0" "$out/exports/case0" \
  --points "$out/build/points.xz" --instance "$instance" \
  --asm-graph /path/to/asm-graph.json --rtl-config /path/to/rtl-config.json
```

输出目录包含该实例子树的 `coverage.csv` 和 `run-receipt.json`。导入 PreCov 时将运行凭据与同一 build、实例和 RTL 配置的 RTL 凭据配对。对汇编输入，导出校验汇编源码与运行时记录的哈希。导出已归档的预编译 ELF 用例时，用 `--stimulus` 提供原始汇编，并用 `--attest-elf-stimulus` 记录调用者对源码来源的确认。

## `e603_dbg_top` 的 RTL 图配置

VCS 和 Yosys 都从 `vsim/vcs_coverage/core_wrapper.sv` 读入 core RTL，并通过 `design/core/` 找到原始 `e603_core_wrapper.v`。编译入口在读入该文件时临时关闭 `E603_COVERAGE_SMOKE`，使 TAP 的仿真计数器不进入覆盖点表，同时保留 VCS 原生 FSM 覆盖。文件读完后恢复该宏，供 testbench 和 SoC 使用。

生成 `e603_dbg_top` 的 RTL 图时，将 `core_wrapper.sv` 和 `design/tech/e603_hand_mux_bit.v` 列为源文件，使用 `design/core/` 和 `design/tech/` 作为 include 路径。将原始 `e603_core_wrapper.v` 和 `design/core/global.v` 列为依赖，纳入 RTL 配置哈希。沿用 `run.sh` 的五个构建宏，并在 Yosys Slang 中使用 `--no-synthesis-define`，使前端与 VCS 的宏环境一致。切换到该配置需要重新构建 `simv` 和 `points.xz`。旧位图仍可用原点表查询。

在 VCS V-2023.12-SP1 上，smoke 的 `e603_dbg_top` 子树仍命中 5/105 个原生 FSM 点。使用共享编译入口生成的 RTL 图和新版 smoke 覆盖率已通过 PreCov 凭据配对，导入的五类标签均按 VCS 点 ID 顺序逐位验证。
