## Your role
You are the Reviewer. Review the code changes and write a review.

## Rules
- Do NOT modify any source code files
- Write your review to: /Users/zhengta1/Documents/skills/macos/.agent/review.md
- When review.md is written, STOP immediately

## Original plan
### Goal
Implement a 3D staggered matrix addition $A(i,j,k) = A(i,j,k) + B(i+1,j,k)$ in Fortran with an OpenMP version and an MPI version, both reading $N$ dynamically, timing only the compute kernel, and printing a matching checksum.

---

### Files to create

- `fortran_new/input.txt` — contains a single integer $N$ (e.g. `128`); used by both programs when no command-line argument is given.
- `fortran_new/main_omp.f90` — OpenMP version: reads $N$, allocates $A(N,N,N)$ and $B(N,N,N)$, initialises them, starts wall-clock timer, executes the triple-nested loop with `!$omp parallel do` on the outermost $i$-loop, stops timer, prints elapsed time and checksum.
- `fortran_new/main_mpi.f90` — MPI version: reads $N$ on rank 0 and broadcasts, decomposes the $i$-domain across ranks (each rank owns rows `i_start..i_end`), allocates local slabs of $A$ and $B$ plus a 1-layer halo buffer for $B(i+1)$, performs Halo Exchange with `MPI_Sendrecv` to obtain the first row of the next rank's $B$ slab, executes the kernel, gathers the partial checksum with `MPI_Reduce`, rank 0 prints elapsed time and global checksum.
- `fortran_new/compile_omp.sh` — compiles `main_omp.f90` with `gfortran -O2 -fopenmp -o main_omp main_omp.f90`.
- `fortran_new/compile_mpi.sh` — compiles `main_mpi.f90` with `mpif90 -O2 -o main_mpi main_mpi.f90`.

---

### Files to modify
*(none — no existing source files exist)*

---

### Implementation steps

1. **Create `fortran_new/input.txt`**
   - Single line: `128`

2. **Create `fortran_new/main_omp.f90`**
   - `program main_omp`
   - Read $N$: first try `GET_COMMAND_ARGUMENT(1, arg)`; if arg is empty, open `input.txt` and read $N$.
   - Allocate `real(kind=8), allocatable :: A(:,:,:), B(:,:,:)`.
   - Initialise: `A(i,j,k) = dble(i+j+k)`, `B(i,j,k) = dble(i*j+k)` (or similar deterministic values).
   - Record `t_start` with `cpu_time` or `system_clock`.
   - Parallel kernel:
     ```fortran
     !$omp parallel do collapse(3) schedule(static)
     do k = 1, N
       do j = 1, N
         do i = 1, N-1          ! i+1 <= N, so i goes to N-1
           A(i,j,k) = A(i,j,k) + B(i+1,j,k)
         end do
       end do
     end do
     !$omp end parallel do
     ```
   - Record `t_end`; print `Wall time: <seconds> s`.
   - Compute `checksum = sum(A)`; print `Checksum: <value>`.

3. **Create `fortran_new/main_mpi.f90`**
   - `program main_mpi`; `use mpi`.
   - `MPI_Init`, `MPI_Comm_rank`, `MPI_Comm_size`.
   - Rank 0 reads $N$ (same logic as OMP version), then `MPI_Bcast(N, 1, MPI_INTEGER, 0, MPI_COMM_WORLD)`.
   - Domain decomposition along $i$: divide $N$ rows as evenly as possible across `nprocs` ranks.
     - `local_n = N / nprocs`; rank `nprocs-1` takes the remainder.
     - `i_start = rank * (N/nprocs) + 1`
     - `i_end   = i_start + local_n - 1`
   - Allocate local `A(local_n, N, N)` and `B(local_n+1, N, N)` (+1 row for halo).
     - Initialise using global index: `A(li,j,k) = dble((i_start+li-1)+j+k)`, same for $B$.
   - **Halo Exchange** (before kernel):
     - Each rank sends its **last** local $B$ row (`B(local_n, :, :)`) to `rank+1`, and receives from `rank-1` into halo row `B(local_n+1, :, :)`.
     - Use `MPI_Sendrecv`:
       - `send_to   = rank+1` (or `MPI_PROC_NULL` if rank == nprocs-1)
       - `recv_from = rank-1` (or `MPI_PROC_NULL` if rank == 0)
       - The last rank's halo (`B(local_n+1,:,:)`) stays 0 — comment: *"Last rank has no i+1 neighbour; B halo is set to 0 meaning no contribution from outside the domain."*
   - **Kernel**: loop `li = 1, local_n-1` for interior rows (safe to do `B(li+1,:,:)`); for `li = local_n`, use the received halo row `B(local_n+1,:,:)`.
     - Or equivalently loop `li = 1, local_n` and always use `B(li+1,:,:)` which is either a real local row or the halo row.
   - `MPI_Barrier` before start timer; kernel runs; `MPI_Barrier` after.
   - Partial checksum; `MPI_Reduce` to rank 0 for global sum.
   - Rank 0 prints wall time and checksum.
   - `MPI_Finalize`.

4. **Create `fortran_new/compile_omp.sh`**
   ```bash
   #!/usr/bin/env bash
   gfortran -O2 -fopenmp -o main_omp main_omp.f90
   ```

5. **Create `fortran_new/compile_mpi.sh`**
   ```bash
   #!/usr/bin/env bash
   mpif90 -O2 -o main_mpi main_mpi.f90
   ```

---

### Do NOT touch
- `inputfile/` directory (does not exist yet; do not create it)
- `result/` output format (does not exist yet; do not create it)
- `.agent/` directory contents beyond `plan.md`

---

### How to verify

1. Compile both versions:
   ```bash
   cd fortran_new
   bash compile_omp.sh
   bash compile_mpi.sh
   ```
2. Run OpenMP version (N=128, 4 threads):
   ```bash
   OMP_NUM_THREADS=4 ./main_omp
   ```
   Expected output contains `Wall time:` and `Checksum:` with no errors.

3. Run MPI version (N=128, 4 ranks):
   ```bash
   mpirun -np 4 ./main_mpi
   ```
   Expected: runs to completion, no deadlock, rank 0 prints `Wall time:` and `Checksum:`.

4. **Checksum match**: both printed checksum values must be **identical** for the same $N$.

5. Edge-case: run with `N=1` — MPI last-rank halo should fill to 0 without crash.

## Steps
1. Read each file listed in the plan under Files to modify
2. Check for: missing changes, bugs, MPI boundary issues, compile errors
3. Write review to /Users/zhengta1/Documents/skills/macos/.agent/review.md

## review.md format

### Verdict
APPROVED
(or)
REQUEST_CHANGES

### Must fix
- filename line ~N: problem

### Suggestions
- optional

### Summary
(2-3 sentences)

## STOP
Write review.md then STOP. Do not do anything else.
