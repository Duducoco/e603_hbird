# E603 VCS 覆盖率点表与位图投影

`vsim/vcs_coverage/index.py` 基于工作区共享编码器 `../openc910/smart_run/vcs_coverage/` 为蜂鸟 E603 提供 VCS 原生覆盖率点表构建与压缩位图导出。统一的编译、仿真与覆盖率采集由工作区 `../dv/vcs/e603/run.sh` 驱动。

## 投影与对齐规则

- 统计口径涵盖 VCS 原生二值（`count=0`）`line`、`branch`、`condition`、`toggle` 和 `fsm` 五类指标。
- E603 的部分原生 Line 向量含无源码描述的索引空槽，Toggle 原生向量含 VCS 标记 `excluded=1` 的节点。`index.py` 在 `points.xz` 的 `raw_slots` 中记录有效切片，并在 `capture` 阶段按序投影为紧凑位图，同时校验运行时向量长度、校验和及实例集合与点表严格一致。
- 输出路径受 `require_output_path` 保护，禁止写入 `e603_hbird` 受控源码目录（仅允许写入 `vsim/run/` 下或子模块目录之外，如 `dv/out/`）。

## 常用命令

```sh
# 由首个通过用例绑定静态形状并生成共享点表 points.xz
python3 vsim/vcs_coverage/index.py index "$build/coverage.vdb" "$build/points.xz" \
  --simv "$build/simv" --test "$bootstrap_test"

# 导出单次测试的压缩位图 hits.bin（可通过 --cache 复用已校验点表索引）
python3 vsim/vcs_coverage/index.py capture "$build/points.xz" "$build/coverage.vdb" \
  "$test_name" "$out/hits.bin" --cache "$build/.capture-index.json"

# 逐位核对 hits.bin 与原始 VDB 记录
python3 vsim/vcs_coverage/index.py verify "$build/points.xz" "$out/hits.bin" \
  "$build/coverage.vdb" "$test_name"
```
