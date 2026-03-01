program main_mpi
  use mpi
  implicit none

  integer :: ierr, rank, nprocs
  integer :: n
  integer :: i, j, k, li
  integer :: arg_len, io_status
  integer :: values(8)
  integer :: out_unit
  character(len=256) :: arg
  character(len=64) :: run_id
  character(len=256) :: out_dir, cmd
  integer :: base_n, local_n, i_start, i_end
  integer :: send_to, recv_from
  real(kind=8), allocatable :: a(:,:,:), b(:,:,:)
  real(kind=8), allocatable :: send_plane(:,:), recv_plane(:,:)
  real(kind=8) :: t_start, t_end
  real(kind=8) :: partial_checksum, global_checksum

  call mpi_init(ierr)
  call mpi_comm_rank(mpi_comm_world, rank, ierr)
  call mpi_comm_size(mpi_comm_world, nprocs, ierr)

  n = 0
  if (rank == 0) then
    arg = ''
    call get_command_argument(1, arg, length=arg_len)

    if (arg_len > 0) then
      read(arg(1:arg_len), *, iostat=io_status) n
      if (io_status /= 0) stop 'Failed to parse command-line N'
    else
      open(unit=10, file='input.txt', status='old', action='read', iostat=io_status)
      if (io_status /= 0) stop 'Failed to open input.txt'
      read(10, *, iostat=io_status) n
      close(10)
      if (io_status /= 0) stop 'Failed to read N from input.txt'
    end if
  end if

  call mpi_bcast(n, 1, mpi_integer, 0, mpi_comm_world, ierr)

  if (n < 1) then
    if (rank == 0) then
      write(*,*) 'N must be >= 1'
    end if
    call mpi_finalize(ierr)
    stop
  end if

  base_n = n / nprocs
  if (rank == nprocs - 1) then
    local_n = n - base_n * (nprocs - 1)
  else
    local_n = base_n
  end if

  i_start = rank * base_n + 1
  i_end = i_start + local_n - 1

  allocate(a(local_n, n, n), b(local_n + 1, n, n))
  allocate(send_plane(n, n), recv_plane(n, n))

  do k = 1, n
    do j = 1, n
      do li = 1, local_n
        i = i_start + li - 1
        a(li, j, k) = dble(i + j + k)
        b(li, j, k) = dble(i * j + k)
      end do
      b(local_n + 1, j, k) = 0.0d0
    end do
  end do

  send_to = rank - 1
  recv_from = rank + 1
  if (send_to < 0) send_to = mpi_proc_null
  if (recv_from > nprocs - 1) recv_from = mpi_proc_null

  send_plane = 0.0d0
  recv_plane = 0.0d0
  if (local_n > 0) send_plane(:, :) = b(1, :, :)

  call mpi_sendrecv(send_plane(1,1), n * n, mpi_double_precision, send_to, 100, &
                    recv_plane(1,1), n * n, mpi_double_precision, recv_from, 100, &
                    mpi_comm_world, mpi_status_ignore, ierr)

  b(local_n + 1, :, :) = recv_plane(:, :)

  ! Last rank has no i+1 neighbour; B halo is set to 0 meaning no contribution from outside the domain.

  call mpi_barrier(mpi_comm_world, ierr)
  t_start = mpi_wtime()

  do k = 1, n
    do j = 1, n
      do li = 1, local_n
        i = i_start + li - 1
        if (i < n) then
          a(li, j, k) = a(li, j, k) + b(li + 1, j, k)
        end if
      end do
    end do
  end do

  call mpi_barrier(mpi_comm_world, ierr)
  t_end = mpi_wtime()

  partial_checksum = sum(a)

  call mpi_reduce(partial_checksum, global_checksum, 1, mpi_double_precision, mpi_sum, 0, mpi_comm_world, ierr)

  if (rank == 0) then
    write(*,'(A,F12.6,A)') 'Wall time: ', t_end - t_start, ' s'
    write(*,'(A,ES24.16)') 'Checksum: ', global_checksum

    call date_and_time(values=values)
    write(run_id, '(I4.4,I2.2,I2.2,A,I2.2,I2.2,I2.2,A,I3.3)') &
         values(1), values(2), values(3), '_', values(5), values(6), values(7), '_', values(8)
    out_dir = 'output-mpi-' // trim(run_id)
    cmd = 'mkdir -p ' // trim(out_dir)
    call execute_command_line(trim(cmd))

    open(newunit=out_unit, file=trim(out_dir)//'/result.txt', status='replace', action='write', iostat=io_status)
    if (io_status == 0) then
      write(out_unit, '(A,I0)') 'N: ', n
      write(out_unit, '(A,F12.6,A)') 'Wall time: ', t_end - t_start, ' s'
      write(out_unit, '(A,ES24.16)') 'Checksum: ', global_checksum
      close(out_unit)
    end if
  end if

  deallocate(a, b, send_plane, recv_plane)

  call mpi_finalize(ierr)

end program main_mpi
