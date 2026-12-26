module dat_system
    use, intrinsic :: iso_c_binding, only: c_char, c_int, c_long, c_null_char, &
        c_size_t
    use dat_system_ffi, only: c_access, c_chmod, c_readlink
    implicit none
    private

    integer(c_int), parameter :: MAY_EXECUTE = 1_c_int
    integer(c_int), parameter :: READ_ONLY = int(o'444', c_int)

    public :: is_executable, is_link, make_read_only

contains

    logical function is_executable(path)
        character(len=*), intent(in) :: path

        is_executable = c_access(path//c_null_char, MAY_EXECUTE) == 0_c_int
    end function is_executable

    logical function is_link(path)
        character(len=*), intent(in) :: path
        character(kind=c_char) :: buffer(1)

        buffer = c_null_char
        is_link = c_readlink(path//c_null_char, buffer, 1_c_size_t) >= 0_c_long
    end function is_link

    subroutine make_read_only(path, ok)
        character(len=*), intent(in) :: path
        logical, intent(out) :: ok

        ok = c_chmod(path//c_null_char, READ_ONLY) == 0_c_int
    end subroutine make_read_only

end module dat_system
