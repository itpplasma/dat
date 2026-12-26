module dat_system_ffi
    use, intrinsic :: iso_c_binding, only: c_char, c_int, c_long, c_size_t
    implicit none
    private

    interface
        !$fo unsafe(ffi): the execute permission has no Fortran inquiry
        integer(c_int) function c_access(path, mode) bind(C, name='access')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: path(*)
            integer(c_int), value :: mode
        end function c_access

        !$fo unsafe(ffi): file permissions have no Fortran statement
        integer(c_int) function c_chmod(path, mode) bind(C, name='chmod')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: path(*)
            integer(c_int), value :: mode
        end function c_chmod

        !$fo unsafe(ffi): symbolic links have no Fortran inquiry
        integer(c_long) function c_readlink(path, buffer, length) &
                bind(C, name='readlink')
            import :: c_char, c_long, c_size_t
            character(kind=c_char), intent(in) :: path(*)
            character(kind=c_char), intent(out) :: buffer(*)
            integer(c_size_t), value :: length
        end function c_readlink
    end interface

    public :: c_access, c_chmod, c_readlink

end module dat_system_ffi
