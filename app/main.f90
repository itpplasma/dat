program main
    use dat_commands, only: dat_run
    use fortstd_string, only: string_t
    implicit none
    type(string_t), allocatable :: args(:)
    integer :: code, i, length

    allocate (args(command_argument_count()))
    do i = 1, size(args)
        call get_command_argument(i, length=length)
        allocate (character(len=length) :: args(i)%s)
        if (length > 0) call get_command_argument(i, args(i)%s)
    end do
    call dat_run(args, code)
    if (code /= 0) stop code, quiet=.true.
end program main
