program main_omp
  implicit none

  integer :: n
  integer :: i, j, k
  integer :: arg_len, io_status
  integer :: values(8)
  integer :: out_unit
  character(len=256) :: arg
  character(len=64) :: run_id
  character(len=256) :: out_dir, cmd
  real(kind=8), allocatable :: a(:,:,:), b(:,:,:)
  real(kind=8) :: t_start, t_end, checksum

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

  if (n < 1) stop 'N must be >= 1'

  allocate(a(n, n, n), b(n, n, n))

  do k = 1, n
    do j = 1, n
      do i = 1, n
        a(i, j, k) = dble(i + j + k)
        b(i, j, k) = dble(i * j + k)
      end do
    end do
  end do

  call cpu_time(t_start)

  !$omp parallel do collapse(3) schedule(static)
  do k = 1, n
    do j = 1, n
      do i = 1, n - 1
        a(i, j, k) = a(i, j, k) + b(i + 1, j, k)
      end do
    end do
  end do
  !$omp end parallel do

  call cpu_time(t_end)

  checksum = sum(a)

  write(*,'(A,F12.6,A)') 'Wall time: ', t_end - t_start, ' s'
  write(*,'(A,ES24.16)') 'Checksum: ', checksum

  call date_and_time(values=values)
  write(run_id, '(I4.4,I2.2,I2.2,A,I2.2,I2.2,I2.2,A,I3.3)') &
       values(1), values(2), values(3), '_', values(5), values(6), values(7), '_', values(8)
  out_dir = 'output-openmp-' // trim(run_id)
  cmd = 'mkdir -p ' // trim(out_dir)
  call execute_command_line(trim(cmd))

  open(newunit=out_unit, file=trim(out_dir)//'/result.txt', status='replace', action='write', iostat=io_status)
  if (io_status == 0) then
    write(out_unit, '(A,I0)') 'N: ', n
    write(out_unit, '(A,F12.6,A)') 'Wall time: ', t_end - t_start, ' s'
    write(out_unit, '(A,ES24.16)') 'Checksum: ', checksum
    close(out_unit)
  end if

  deallocate(a, b)

end program main_omp
