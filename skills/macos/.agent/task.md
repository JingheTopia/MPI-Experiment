# 任务
实现三维矩阵错位相加（$A(i,j,k) = A(i,j,k) + B(i+1,j,k)$）的计算程序，并提供 OpenMP 和 MPI 两个版本的并行实现。

# 具体要求
- **核心逻辑**：初始化两个 $N \times N \times N$ 的三维双精度浮点数矩阵 $A$ 和 $B$。执行操作 $A(i,j,k) = A(i,j,k) + B(i+1,j,k)$。
- **MPI 版本**：
    - 按第一维（$i$ 方向）进行域分解。
    - 进程间通信：处理 $B(i+1)$ 时，边界进程需要使用 `MPI_Sendrecv` 或 `MPI_Isend/Irecv` 进行 Halo Exchange（光环区交换）。
- **OpenMP 版本**：使用 `#$omp parallel do` 对循环进行并行化。
- **性能监测**：程序需输出计算核心部分的 Wall Clock Time（不包含初始化时间）。

# 不能改变的东西
- **数值精度**：必须使用 `real(kind=8)` 或 `double precision`。
- **矩阵尺寸**：必须支持通过命令行参数或 `input.txt` 动态调整 $N$ 的大小。
- **输出格式**：最后需输出一个校验值（如所有元素的和），确保两个版本结果完全一致。

# 现状
- 基础代码框架尚未建立。
- 编译脚本需命名为 `compile_omp.sh` 和 `compile_mpi.sh`。
- 主程序入口建议为 `main_omp.f90` 和 `main_mpi.f90`。

# 怎么算完成
- `mpirun -np 4 ./main_mpi` 运行成功且无死锁。
- OpenMP 版本在 `OMP_NUM_THREADS=4` 时运行成功。
- 两个版本在相同 $N$ 规模下，校验值（Checksum）完全一致。
- 逻辑严格正确，特别是 MPI 边界处的 $i+1$ 索引处理。
- 允许改变输入的矩阵的尺寸，需要没跑一次建一个output-mpi-id和output-openmp-id

# 注意
- MPI 实现中，最后一个进程的 $B(n+1)$ 边界需要特殊处理（填 0 或根据物理意义处理），请在代码注释中说明。
- 请确保 Makefile 或脚本中正确链接了 `-fopenmp` 和 MPI 库。

---

# 新增任务：性能交叉点基准测试（可直接运行）

## 目标
在相同核数条件下，对 `OpenMP` 与 `MPI` 的性能做系统对比，找出数据规模变化时谁更优，并输出可追溯的逐点分析结果。

## 需要实现的内容
- 在 `fortran_new/` 下新增一键脚本 `run_benchmark.sh`，执行后自动完成编译、批量测试、结果汇总与分析。
- 固定资源配额：`OpenMP` 使用 `OMP_NUM_THREADS=4`，`MPI` 使用 `mpirun -np 4`。
- 对每个 `N`，`OpenMP` 与 `MPI` 都重复运行 `5` 次（第一轮作 warm-up 丢弃），统计中位数时间。
- 每个 `N` 都必须校验 `Checksum` 一致；若不一致，该点标记为 `INVALID` 并写出原因。
- 必须包含大规模压力点：`N=1000`、`N=10000`、`N=100000`。
    - 若失败（OOM/被 kill/超时），不得中断整体流程，需记录 `FAILED` 和失败原因。

## 建议测试规模
- 常规扫描：`64 96 128 160 192 224 256 320 384 448 512 640 768 896`
- 压力点：`1000 10000 100000`

## 运行方式（单命令）
在 `fortran_new/` 执行：

```bash
bash run_benchmark.sh
```

## 输出与归档（必须保存每个分析）
- 每次基准运行创建目录：`benchmark-YYYYmmdd_HHMMSS/`
- 目录内至少包含：
    - `raw/omp-N<值>-run<序号>.log`
    - `raw/mpi-N<值>-run<序号>.log`
    - `summary.csv`（列：`N,omp_median_s,mpi_median_s,speedup_omp_over_mpi,status,reason`）
    - `analysis/analysis-N<值>.md`（每个 N 一个分析文件）
    - `analysis/final_report.md`（总体结论、交叉点区间、失败点解释）

## `analysis/analysis-N<值>.md` 必须包含
- `N`、有效样本数、`OMP`/`MPI` 中位数时间
- `Checksum` 是否一致
- 快慢结论（该 `N` 下谁快、快多少）
- 若失败：失败类型（OOM/超时/进程退出码）与可能原因

## 完成标准（新增）
- 能用一条命令完成全流程并生成完整归档目录。
- `summary.csv` 与 `analysis/` 中每个 `N` 的分析文件均已生成。
- `final_report.md` 明确回答：
    - 在哪些规模 `OpenMP` 更优
    - 在哪些规模 `MPI` 更优
    - 交叉点大致落在什么区间（若无交叉也需说明）
    - 为什么在超大规模会失败（结合内存量级给出定量解释）