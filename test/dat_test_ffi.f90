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

        !$fo unsafe(ffi): Fortran cannot create links
        integer(c_int) function c_symlink(target_path, link) &
                bind(C, name='symlink')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: target_path(*), link(*)
        end function c_symlink

        !$fo unsafe(ffi): file permissions have no Fortran statement
        integer(c_int) function c_chmod(path, mode) bind(C, name='chmod')
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: path(*)
            integer(c_int), value :: mode
        end function c_chmod
    end interface

    public :: c_chdir, c_setenv, c_symlink, c_chmod

end module dat_test_ffi
