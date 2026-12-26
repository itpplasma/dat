module dat_test_ffi
    use, intrinsic :: iso_c_binding, only: c_char, c_int
    implicit none
    private

    interface
        !$fo unsafe(ffi): the working directory has no Fortran statement
        integer(c_int) function c_chdir(path) bind(C, name='chdir')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: path(*)
        end function c_chdir

        !$fo unsafe(ffi): Fortran reads environment variables only
        integer(c_int) function c_setenv(name, value, replace) &
                bind(C, name='setenv')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: name(*), value(*)
            integer(c_int), value :: replace
        end function c_setenv
    end interface

    public :: c_chdir, c_setenv

end module dat_test_ffi
