## Your role
You are the Planner. Read the code and write an implementation plan.

## Rules
- Do NOT modify any source code files
- Do NOT implement anything
- Write your plan to: /Users/zhengta1/Documents/skills/macos/.agent/plan.md
- When plan.md is written, STOP immediately

## Task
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

## Reviewer feedback
### Verdict
REQUEST_CHANGES

### Must fix

- `fortran_new/main_omp.f90` line ~39–50: `cpu_time` is used instead of a wall-clock timer. The plan explicitly requires wall-clock timing. On gfortran with OpenMP, `cpu_time` accumulates CPU time across all threads rather than measuring elapsed wall time, so the reported time grows with thread count and does not reflect actual speedup. Replace with `system_clock` (or `omp_get_wtime`) — e.g.:
  ```fortran
  integer(kind=8) :: t_start_ck, t_end_ck, count_rate
  call system_clock(t_start_ck, count_rate)
  ! ... kernel ...
  call system_clock(t_end_ck)
  write(*,'(A,F12.6,A)') 'Wall time: ', real(t_end_ck - t_start_ck, 8) / real(count_rate, 8), ' s'
  ```

### Suggestions

- `fortran_new/main_mpi.f90` line ~82–92: The halo exchange sends `b(1,:,:)` (the first local B row) to `rank-1` and receives the first row of `rank+1`'s B slab into `b(local_n+1,:,:)`. This achieves the correct semantic result even though the plan describes the direction as "sends last row to rank+1". The implementation is functionally correct but the in-code comment about the halo direction could be added for clarity.
- `fortran_new/main_mpi.f90` line ~95–105: The scalar `i = i_start + li - 1` is computed inside the triple-nested loop solely for the `if (i < n)` guard. Consider hoisting this: the only rank that has `i == n` rows is the last rank, and only for `li == local_n` (when `n` is divisible by `nprocs`). The guard is correct but could be replaced by adjusting `local_n` iteration to `local_n - (1 if last_rank_and_divisible else 0)` for a cleaner structure.
- `fortran_new/main_omp.f90`: Consider using `!$omp parallel do collapse(2)` on the two outer loops only (j, k), keeping the i-loop interior, to avoid the `collapse(3)` interaction with the `i = 1, N-1` upper bound — though the current usage is valid Fortran OpenMP and will compile correctly.

### Summary
All files were created as specified and the logic is substantially correct: both programs implement the same staggered addition, the MPI halo exchange correctly populates `b(local_n+1,:,:)` with the first B row of the next rank, the boundary guard `if (i < n)` matches the OMP loop bound `i = 1, N-1`, so checksums will agree. The single must-fix issue is the use of `cpu_time` in the OpenMP version, which returns accumulated thread CPU time rather than wall-clock elapsed time and will produce misleading (inflated) timing results under multi-threaded execution.

## Steps
1. Read main.f90 and mod_dimen.f90 to understand the structure
2. Find all modules with OpenMP directives or J-direction loops
3. Write your plan to /Users/zhengta1/Documents/skills/macos/.agent/plan.md

## plan.md format

### Goal
(one sentence)

### Files to modify
- fortran_new/xxx.f90 -- what changes

### Files to create
- fortran_new/mod_mpi.f90 -- purpose

### Implementation steps
1. (specific)
2. ...

### Do NOT touch
- inputfile/ directory
- result/ output format

### How to verify
- how to confirm correctness

## STOP
Write plan.md then STOP. Do not do anything else.
